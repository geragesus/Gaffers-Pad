/// Ядро ИИ-агента (Фаза 6.1/6.2, PROMPT_AI_AGENT): OpenAI-совместимый чат
/// поверх dart:io HttpClient (без новых зависимостей), настройки — только
/// из переменных окружения GP_LLM_* (никуда не сохраняются), локальный
/// пресет Strata http://127.0.0.1:47831/v1 по умолчанию. Мутирующие
/// инструменты — с двухфазным подтверждением (dry-run превью → apply),
/// все изменения идут через существующие контроллеры и общий undo.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/project/shot.dart';
import 'animatic_service.dart'
    show AnimaticScope, selectAnimaticShots, buildAnimaticFramePlan;
import 'prompt_generator_service.dart';
import 'project_serializer.dart';
import 'scene_controller.dart';
import 'script_assembly_service.dart';
import 'shot_controller.dart';

/// Транспорт HTTP (инжектится в тесты): возвращает тело ответа.
typedef AiTransport = Future<String> Function({
  required String method,
  required String url,
  required Map<String, String> headers,
  String? body,
});

Future<String> _httpTransport({
  required String method,
  required String url,
  required Map<String, String> headers,
  String? body,
}) async {
  final client = HttpClient();
  try {
    final uri = Uri.parse(url);
    final req = method == 'GET'
        ? await client.getUrl(uri)
        : await client.postUrl(uri);
    headers.forEach(req.headers.set);
    if (body != null) {
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      // Байты, а не write(String): кодировка sink неизменяема после создания
      // запроса, а write по умолчанию пишет в latin1 и падает на кириллице.
      req.add(utf8.encode(body));
    }
    final resp = await req.close();
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) {
      final excerpt = text.length > 300 ? text.substring(0, 300) : text;
      throw AiException('HTTP ${resp.statusCode}: $excerpt');
    }
    return text;
  } finally {
    client.close(force: true);
  }
}

class AiException implements Exception {
  final String message;
  const AiException(this.message);
  @override
  String toString() => message;
}

/// Настройки провайдера из окружения. Ключ никуда не пишется.
class AiSettings {
  final String baseUrl;
  final String? apiKey;
  final String? model;

  const AiSettings({required this.baseUrl, this.apiKey, this.model});

  /// Модель по умолчанию для OpenRouter-пресета (проверено вживую 2026-12-15:
  /// tool-вызовы работают, finish_reason=tool_calls).
  static const String openRouterDefaultModel = 'meta/muse-ember-1.1:free';

  /// GP_LLM_BASE_URL / GP_LLM_API_KEY / GP_LLM_MODEL; без BASE_URL —
  /// локальный Strata (127.0.0.1:47831/v1, см. AI_LOG.md).
  /// Если задан только OPENROUTER_API_KEY — пресет OpenRouter с Muse Spark 1.1.
  static AiSettings fromEnvironment() =>
      resolve(Platform.environment);

  /// Чистое разрешение настроек из карты окружения (тестируемо).
  static AiSettings resolve(Map<String, String> env) {
    String? pick(String key) {
      final v = env[key]?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    final gpBase = pick('GP_LLM_BASE_URL');
    final gpKey = pick('GP_LLM_API_KEY');
    final gpModel = pick('GP_LLM_MODEL');
    final orKey = pick('OPENROUTER_API_KEY');
    if (gpBase == null && gpKey == null && gpModel == null && orKey != null) {
      return AiSettings(
        baseUrl: 'https://openrouter.ai/api/v1',
        apiKey: orKey,
        model: gpModel ?? openRouterDefaultModel,
      );
    }
    return AiSettings(
      baseUrl: (gpBase ?? 'http://127.0.0.1:47831/v1')
          .replaceFirst(RegExp(r'/$'), ''),
      apiKey: gpKey ?? orKey,
      model: gpModel,
    );
  }

  /// Конфигурация готова к чату: модель либо задана, либо разрешима через /models
  /// (локальный сервер), либо есть ключ для внешнего провайдера.
  bool get looksConfigured =>
      (model != null && model!.isNotEmpty) ||
      baseUrl.contains('127.0.0.1') ||
      (apiKey != null && apiKey!.isNotEmpty);
}

/// Сообщение чата в OpenAI-формате.
class AiChatMessage {
  final String role; // system | user | assistant | tool
  final String content;
  final String? toolCallId;
  final String? name;

  /// Сырые tool_calls сырого ответа модели (для assistant-сообщений с вызовами):
  /// без них провайдер не находит call_id у последующих tool-сообщений.
  final List<dynamic>? toolCalls;

  const AiChatMessage(this.role, this.content,
      {this.toolCallId, this.name, this.toolCalls});
  const AiChatMessage.user(String text) : this('user', text);
  const AiChatMessage.assistant(String text) : this('assistant', text);

  Map<String, dynamic> toJson() => {
        'role': role,
        'content': content,
        if (toolCallId != null) 'tool_call_id': toolCallId,
        if (name != null) 'name': name,
        if (toolCalls != null) 'tool_calls': toolCalls,
      };
}

/// Описание инструмента для модели.
class AiToolDef {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;
  final bool mutating;

  const AiToolDef({
    required this.name,
    required this.description,
    required this.parameters,
    this.mutating = false,
  });

  Map<String, dynamic> toOpenAi() => {
        'type': 'function',
        'function': {
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };
}

/// Запрос подтверждения мутирующего инструмента (UI показывает превью).
class AiPendingTool {
  final String callId;
  final String name;
  final Map<String, dynamic> args;
  final String previewText;

  const AiPendingTool({
    required this.callId,
    required this.name,
    required this.args,
    required this.previewText,
  });
}

/// Итог выполнения инструмента.
class AiToolResult {
  final String text;
  final bool applied;

  const AiToolResult(this.text, {this.applied = false});
}

const _emptyObjectSchema = {
  'type': 'object',
  'properties': <String, dynamic>{},
};

/// Агент: цикл чата с инструментами поверх провайдеров приложения.
class AiAgentService {
  final ProviderContainer _ref;
  final AiTransport _transport;
  final AiSettings _settings;
  String? _resolvedModel;

  AiAgentService(
    this._ref, {
    AiTransport? transport,
    AiSettings? settings,
  })  : _transport = transport ?? _httpTransport,
        _settings = settings ?? AiSettings.fromEnvironment();

  AiSettings get settings => _settings;

  List<AiToolDef> get tools => const [
        AiToolDef(
          name: 'get_project_summary',
          description:
              'Сводка проекта: сцены, кадры, приборы, актёры, текущий кадр. '
              'Только чтение.',
          parameters: _emptyObjectSchema,
        ),
        AiToolDef(
          name: 'build_shot_prompt',
          description:
              'Собрать шаблонный промпт кадра для видеонейросети (Seedance). '
              'Только чтение, изменений не вносит.',
          parameters: {
            'type': 'object',
            'properties': {
              'shotId': {
                'type': 'string',
                'description': 'Id кадра; пусто — текущий кадр',
              },
            },
          },
        ),
        AiToolDef(
          name: 'create_character_card_from_record',
          description:
              'Создать карточку персонажа для нейросети из записи персонажа '
              'сцены (characterRecordId). Мутация: нужен characterRecordId.',
          parameters: {
            'type': 'object',
            'properties': {
              'characterRecordId': {'type': 'string'},
            },
            'required': ['characterRecordId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'assemble_scene_from_script',
          description:
              'Собрать сцену из сценария: актёры по персонажам, реплики на '
              'таймлайн, действия в кадры, карточки-черновики. Мутация, '
              'один шаг undo. scriptSceneId пуст — текущая сцена.',
          parameters: {
            'type': 'object',
            'properties': {
              'scriptSceneId': {'type': 'string'},
            },
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'plan_animatic',
          description:
              'Рассчитать план аниматика (число кадров и длительность) для '
              'области shot|scene|project. Только чтение; сам экспорт — '
              'кнопкой «Аниматик» в приложении.',
          parameters: {
            'type': 'object',
            'properties': {
              'scope': {
                'type': 'string',
                'enum': ['shot', 'scene', 'project'],
              },
            },
          },
        ),
      ];

  Map<String, String> _headers() => {
        if (_settings.apiKey != null && _settings.apiKey!.isNotEmpty)
          'Authorization': 'Bearer ${_settings.apiKey}',
      };

  Future<String> _resolveModel() async {
    if (_resolvedModel != null) return _resolvedModel!;
    final configured = _settings.model;
    if (configured != null && configured.isNotEmpty) {
      _resolvedModel = configured;
      return configured;
    }
    final raw = await _transport(
      method: 'GET',
      url: '${_settings.baseUrl}/models',
      headers: _headers(),
    );
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final data = decoded['data'] as List?;
    final first = data?.firstOrNull as Map?;
    final id = first?['id']?.toString();
    if (id == null || id.isEmpty) {
      throw const AiException(
          'Не удалось определить модель: задайте GP_LLM_MODEL или проверьте доступность сервера.');
    }
    _resolvedModel = id;
    return id;
  }

  /// Выполнить инструмент. Мутирующие при [apply]=false ничего не меняют
  /// и возвращают превью текстом.
  AiToolResult executeTool(String name,
      {Map<String, dynamic> args = const {}, required bool apply}) {
    final structure = _ref.read(shotControllerProvider);
    final scene = _ref.read(sceneControllerProvider);
    switch (name) {
      case 'get_project_summary':
        return AiToolResult(
          'Сцен: ${structure.scenes.length}, кадров всего: '
          '${structure.scenes.fold<int>(0, (s, e) => s + e.shots.length)}. '
          'Текущая сцена: ${structure.currentScene?.name ?? '—'}, '
          'текущий кадр: ${structure.currentShot?.number ?? '—'}. '
          'Приборов: ${scene.fixtures.length}, актёров: ${scene.actors.length}, '
          'реплик: ${scene.replicas.length}. '
          'Карточек: персонажей ${structure.characterCards.length}, '
          'локаций ${structure.locationCards.length}, реквизита ${structure.propCards.length}.',
        );
      case 'build_shot_prompt':
        final shotId = args['shotId']?.toString();
        Shot? shot;
        for (final s in structure.scenes) {
          for (final sh in s.shots) {
            if (sh.id == shotId) shot = sh;
          }
        }
        shot ??= structure.currentShot;
        // Фолбэки агента: первый кадр текущей сцены, затем первый в проекте.
        shot ??= structure.currentScene?.shots.firstOrNull;
        shot ??= structure.scenes
            .where((s) => s.shots.isNotEmpty)
            .firstOrNull
            ?.shots
            .firstOrNull;
        if (shot == null) {
          throw const AiException('Кадр не найден: в проекте нет кадров.');
        }
        final projectPath =
            _ref.read(projectServiceProvider).currentFilePath;
        final projectDir = projectPath == null
            ? null
            : projectPath
                .split(RegExp(r'[\\/]'))
                .sublist(0, projectPath.split(RegExp(r'[\\/]')).length - 1)
                .join('/');
        final built = buildShotPrompt(
          structure: structure,
          shot: shot,
          profile: promptProfiles.first,
          projectDir: projectDir?.isEmpty ?? true ? null : projectDir,
        );
        final text = built.textEn.length > 4000
            ? built.textEn.substring(0, 4000)
            : built.textEn;
        return AiToolResult(
            'Промпт кадра ${shot.number} (EN):\n$text'
            '${built.warnings.isEmpty ? '' : '\nПредупреждения: ${built.warnings.join('; ')}'}');
      case 'create_character_card_from_record':
        final recordId = args['characterRecordId']?.toString() ?? '';
        final record = scene.characters
            .where((c) => c.id == recordId)
            .firstOrNull;
        if (record == null) {
          throw AiException('Запись персонажа не найдена: $recordId');
        }
        final existing = structure.characterCards
            .where((c) => c.characterRecordId == recordId)
            .firstOrNull;
        if (existing != null) {
          return AiToolResult(
              'Карточка персонажа «${record.name}» уже существует (${existing.id}).');
        }
        if (!apply) {
          return AiToolResult(
              'Будет создана карточка персонажа из записи «${record.name}» '
              '(пол, телосложение, возраст — из записи сцены).');
        }
        final id = _ref
            .read(shotControllerProvider.notifier)
            .createCharacterCardFromRecord(recordId);
        return AiToolResult('Карточка создана: $id', applied: true);
      case 'assemble_scene_from_script':
        final scriptId = args['scriptSceneId']?.toString();
        final script = (scriptId == null || scriptId.isEmpty)
            ? structure.currentScriptScene
            : structure.scriptSceneById(scriptId);
        if (script == null) {
          throw const AiException(
              'Сцена сценария не найдена. Откройте вкладку «Сценарий».');
        }
        final paired = structure.scenes
            .where((s) => s.id == script.id)
            .firstOrNull;
        if (paired == null) {
          throw const AiException('Парная сцена проекта не найдена.');
        }
        final plan = planScriptAssembly(
            script: script, scene: scene, pairedScene: paired);
        if (plan.isEmpty) {
          return AiToolResult(
              'Сборка сцены «${script.heading}» не нужна: всё уже собрано '
              '(пропущено дублей: ${plan.skippedDuplicates}).');
        }
        final preview =
            'Будет собрана сцена «${script.heading}»: персонажей +${plan.newCharacters.length}, '
            'актёров +${plan.newActors.length}, реплик +${plan.newReplicas.length}, '
            'маркеров +${plan.newMarkers.length}, кадров +${plan.newShots.length}'
            '${plan.skippedDuplicates > 0 ? ', пропущено дублей: ${plan.skippedDuplicates}' : ''}. '
            'Действие — одним шагом undo.';
        if (!apply) return AiToolResult(preview);
        _ref
            .read(shotControllerProvider.notifier)
            .applyScriptAssembly(script.id, plan);
        return AiToolResult('$preview\nГотово.', applied: true);
      case 'plan_animatic':
        final scopeName = args['scope']?.toString() ?? 'project';
        final scope = AnimaticScope.values.firstWhere(
          (s) => s.name == scopeName,
          orElse: () => AnimaticScope.project,
        );
        final shots = selectAnimaticShots(structure, scope,
            shotId: structure.currentShot?.id,
            sceneId: structure.currentSceneId);
        final frames = buildAnimaticFramePlan(shots,
            fps: 24, pauseBetweenShots: 0);
        return AiToolResult(
            'Аниматик ($scopeName): кадров видео ${frames.length}, '
            'длительность ${(frames.length / 24).toStringAsFixed(1)} с. '
            'Сам экспорт — кнопкой «Аниматик» в раскадровке или на вкладке «Экспорт».');
      default:
        throw AiException('Неизвестный инструмент: $name');
    }
  }

  /// Цикл чата: ответ модели или подтверждение инструмента через [confirm].
  /// История [history] дополняется на месте (assistant/tool-сообщения).
  Future<String> sendUserMessage(
    List<AiChatMessage> history, {
    required Future<bool> Function(AiPendingTool pending) confirm,
  }) async {
    final model = await _resolveModel();
    final defs = {for (final t in tools) t.name: t};
    for (var round = 0; round < 5; round++) {
      final body = jsonEncode({
        'model': model,
        'messages': [
          const {
            'role': 'system',
            'content':
                'Ты — ИИ-агент редактора схем освещения Gaffer\'s Spark. '
                'Отвечай по-русски, кратко и по делу. Характеристики оборудования '
                'не выдумывай: если данных нет в проекте или каталоге, так и скажи. '
                'Изменения в проект вносятся только инструментами; мутирующие '
                'инструменты пользователь подтверждает отдельно.',
          },
          for (final m in history) m.toJson(),
        ],
        'tools': [for (final t in tools) t.toOpenAi()],
        'tool_choice': 'auto',
      });
      final raw = await _transport(
        method: 'POST',
        url: '${_settings.baseUrl}/chat/completions',
        headers: _headers(),
        body: body,
      );
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final choices = decoded['choices'] as List?;
      final message = (choices?.firstOrNull as Map?)
          ?.cast<String, dynamic>()['message'] as Map?;
      if (message == null) {
        throw const AiException('Пустой ответ модели.');
      }
      final msg = message.cast<String, dynamic>();
      final toolCalls = msg['tool_calls'] as List?;
      if (toolCalls == null || toolCalls.isEmpty) {
        final content = msg['content']?.toString() ?? '';
        history.add(AiChatMessage.assistant(content));
        return content;
      }
      history.add(AiChatMessage(
        'assistant',
        msg['content']?.toString() ?? '',
        toolCalls: toolCalls,
      ));
      for (final callRaw in toolCalls) {
        final call = (callRaw as Map).cast<String, dynamic>();
        final callId = call['id']?.toString() ?? '';
        final fn = (call['function'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{};
        final name = fn['name']?.toString() ?? '';
        Map<String, dynamic> callArgs = {};
        try {
          callArgs = jsonDecode(fn['arguments']?.toString() ?? '{}')
              as Map<String, dynamic>;
        } catch (_) {
          callArgs = {};
        }
        final def = defs[name];
        if (def == null) {
          history.add(AiChatMessage('tool', 'Неизвестный инструмент: $name',
              toolCallId: callId, name: name));
          continue;
        }
        if (def.mutating) {
          final preview = executeTool(name, args: callArgs, apply: false);
          final allowed = await confirm(AiPendingTool(
            callId: callId,
            name: name,
            args: callArgs,
            previewText: preview.text,
          ));
          if (!allowed) {
            history.add(AiChatMessage(
                'tool', 'Пользователь отклонил инструмент $name.',
                toolCallId: callId, name: name));
            continue;
          }
          final applied = executeTool(name, args: callArgs, apply: true);
          history.add(AiChatMessage('tool', applied.text,
              toolCallId: callId, name: name));
        } else {
          final result = executeTool(name, args: callArgs, apply: false);
          history.add(AiChatMessage('tool', result.text,
              toolCallId: callId, name: name));
        }
      }
    }
    throw const AiException(
        'Превышен лимит раундов диалога (5). Продолжите новым сообщением.');
  }
}
