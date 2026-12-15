/// Ядро ИИ-агента (Фаза 6.1/6.2, PROMPT_AI_AGENT): OpenAI-совместимый чат
/// поверх dart:io HttpClient (без новых зависимостей), настройки — только
/// из переменных окружения GP_LLM_* (никуда не сохраняются), локальный
/// пресет Strata http://127.0.0.1:47831/v1 по умолчанию. Мутирующие
/// инструменты — с двухфазным подтверждением (dry-run превью → apply),
/// все изменения идут через существующие контроллеры и общий undo.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/point.dart';
import '../models/project/camera_point.dart';
import '../models/project/light_key.dart';
import '../models/project/shot.dart';
import '../models/scene_objects/actor_path.dart';
import '../models/scene_objects/actor_pose.dart';
import '../models/scene_objects/body_block.dart';
import '../models/scene_objects/replica.dart';
import 'actor_animation.dart';
import 'animatic_service.dart'
    show
        AnimaticScope,
        AnimaticSettings,
        animaticCaptureFnProvider,
        exportAnimatic,
        selectAnimaticShots,
        buildAnimaticFramePlan;
import 'catalog_service.dart';
import 'mise_playback.dart';
import 'prompt_generator_service.dart';
import 'script_import_service.dart';
import 'setup_templates.dart' show buildTruss;
import 'project_serializer.dart';
import 'scene_controller.dart';
import 'script_assembly_service.dart';
import 'shot_controller.dart';
import 'undo_manager.dart';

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

  /// Пресет OpenRouter (Muse Spark 1.1 по умолчанию).
  factory AiSettings.openRouterPreset(String? key, [String? model]) =>
      AiSettings(
        baseUrl: 'https://openrouter.ai/api/v1',
        apiKey: key,
        model: model ?? openRouterDefaultModel,
      );

  /// Пресет локального Strata.
  factory AiSettings.strataPreset([String? key]) => AiSettings(
        baseUrl: 'http://127.0.0.1:47831/v1',
        apiKey: key,
      );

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

  factory AiChatMessage.fromJson(Map<String, dynamic> json) =>
      AiChatMessage(
        json['role']?.toString() ?? 'user',
        json['content']?.toString() ?? '',
        toolCallId: json['tool_call_id']?.toString(),
        name: json['name']?.toString(),
        toolCalls: json['tool_calls'] as List<dynamic>?,
      );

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
        AiToolDef(
          name: 'list_catalog',
          description:
              'Найти модели каталога пака (stem, название, характеристики). '
              'Только чтение. category: fixtures|stands|truss|modifiers|'
              'cameras|actors|wardrobe|fabrics|furniture|city|decor.',
          parameters: {
            'type': 'object',
            'properties': {
              'category': {'type': 'string'},
              'query': {'type': 'string'},
            },
          },
        ),
        AiToolDef(
          name: 'place_catalog_item',
          description:
              'Поставить модель каталога на сцену (stem из list_catalog; '
              'стойки — стойкой, приборы — прибором с фотометрией, фермы и '
              'мебель — объектом, актёры — актёром, камеры — камерой). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'stem': {'type': 'string'},
              'x': {'type': 'number'},
              'y': {'type': 'number'},
            },
            'required': ['stem'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'set_actor_pose',
          description:
              'Поставить позу актёра: preset (sit|lie|point|hold) или поля '
              'shoulderL/R, elbowL/R, wristL/R, hipL/R, kneeL/R, headPitch, '
              'headYaw, torsoPitch (градусы). Блоки тела на [start, start+duration]. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'actorId': {'type': 'string'},
              'preset': {'type': 'string', 'enum': ['sit', 'lie', 'point', 'hold']},
              'start': {'type': 'number'},
              'duration': {'type': 'number'},
              'shoulderL': {'type': 'number'},
              'shoulderR': {'type': 'number'},
              'elbowL': {'type': 'number'},
              'elbowR': {'type': 'number'},
              'wristL': {'type': 'number'},
              'wristR': {'type': 'number'},
              'hipL': {'type': 'number'},
              'hipR': {'type': 'number'},
              'kneeL': {'type': 'number'},
              'kneeR': {'type': 'number'},
              'headPitch': {'type': 'number'},
              'headYaw': {'type': 'number'},
              'torsoPitch': {'type': 'number'},
            },
            'required': ['actorId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'get_actor_pose',
          description:
              'Эффективная поза актёра на момент time (или текущее время): '
              'значения суставов для справки. Только чтение.',
          parameters: {
            'type': 'object',
            'properties': {
              'actorId': {'type': 'string'},
              'time': {'type': 'number'},
            },
            'required': ['actorId'],
          },
        ),
        AiToolDef(
          name: 'set_camera_key',
          description:
              'Поставить/обновить ключ камеры кадра на время time: '
              'x, y, height, yaw, tilt, focal (мм). Мутация, один undo.',
          parameters: {
            'type': 'object',
            'properties': {
              'shotId': {'type': 'string'},
              'time': {'type': 'number'},
              'x': {'type': 'number'},
              'y': {'type': 'number'},
              'height': {'type': 'number'},
              'yaw': {'type': 'number'},
              'tilt': {'type': 'number'},
              'focal': {'type': 'number'},
            },
            'required': ['time'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'set_light_key',
          description:
              'Ключ диммера/CCT прибора в кадре: fixtureId, time, power (0..1), '
              'cct (K). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'shotId': {'type': 'string'},
              'fixtureId': {'type': 'string'},
              'time': {'type': 'number'},
              'power': {'type': 'number'},
              'cct': {'type': 'number'},
            },
            'required': ['fixtureId', 'time'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'set_fixture_params',
          description:
              'Параметры прибора сцены: power (0..1), colorTemperature (K), '
              'pan, tilt (градусы). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'fixtureId': {'type': 'string'},
              'power': {'type': 'number'},
              'colorTemperature': {'type': 'number'},
              'pan': {'type': 'number'},
              'tilt': {'type': 'number'},
            },
            'required': ['fixtureId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'add_replica',
          description:
              'Добавить реплику на таймлайн сцены (персонаж, текст, старт; '
              'длительность по скорости речи сцены). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'characterName': {'type': 'string'},
              'text': {'type': 'string'},
              'start': {'type': 'number'},
            },
            'required': ['characterName', 'text'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'move_actor',
          description:
              'Переместить актёра в точку (x, y) плана: позиция актёра и '
              'первая точка маршрута, если есть. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'actorId': {'type': 'string'},
              'x': {'type': 'number'},
              'y': {'type': 'number'},
            },
            'required': ['actorId', 'x', 'y'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'suggest_lighting',
          description:
              'Предложить схему света по текущей сцене: геометрия камеры, '
              'актёров и готовых приборов, координаты ключевого/заполняющего/'
              'контрового света. Только чтение.',
          parameters: {
            'type': 'object',
            'properties': {
              'goal': {'type': 'string'},
            },
          },
        ),
        AiToolDef(
          name: 'list_catalog',
          description:
              'Найти модели каталога пака (stem, название, характеристики). '
              'Только чтение. category: fixtures|stands|truss|modifiers|'
              'cameras|actors|wardrobe|fabrics|furniture|city|decor.',
          parameters: {
            'type': 'object',
            'properties': {
              'category': {'type': 'string'},
              'query': {'type': 'string'},
            },
          },
        ),
        AiToolDef(
          name: 'list_scene_objects',
          description:
              'Список объектов сцены с id и позициями: kind=actors|fixtures|'
              'stands|cameras (пусто — все). Только чтение; id нужны '
              'остальным инструментам.',
          parameters: {
            'type': 'object',
            'properties': {
              'kind': {'type': 'string'},
            },
          },
        ),
        AiToolDef(
          name: 'place_catalog_item',
          description:
              'Поставить модель каталога (stem из list_catalog) на сцену: '
              'приборы маунтятся на ближайшую стойку. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'stem': {'type': 'string'},
              'x': {'type': 'number'},
              'y': {'type': 'number'},
            },
            'required': ['stem'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'set_actor_path_key',
          description:
              'Поставить/обновить ключ маршрута актёра на время time '
              '(x, y, rotation опционально). Ключи сортируются. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'actorId': {'type': 'string'},
              'time': {'type': 'number'},
              'x': {'type': 'number'},
              'y': {'type': 'number'},
              'rotation': {'type': 'number'},
            },
            'required': ['actorId', 'time', 'x', 'y'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'set_stand_params',
          description:
              'Параметры стойки: height (м), rig — карта параметров рига '
              '(height_mm, legs_deg). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'standId': {'type': 'string'},
              'height': {'type': 'number'},
              'rig': {'type': 'object'},
            },
            'required': ['standId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'build_truss',
          description:
              'Построить ферму на каталожных секциях: x, y — центр основания, '
              'height (м), length (м, сегменты 3+2+1). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'x': {'type': 'number'},
              'y': {'type': 'number'},
              'height': {'type': 'number'},
              'length': {'type': 'number'},
            },
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'delete_key',
          description:
              'Удалить ключ: kind=actor (id точки маршрута), camera (id точки '
              'камеры, shotId), light (fixtureId+time+shotId). Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'kind': {'type': 'string', 'enum': ['actor', 'camera', 'light']},
              'id': {'type': 'string'},
              'shotId': {'type': 'string'},
              'time': {'type': 'number'},
            },
            'required': ['kind', 'id'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'update_character_card',
          description:
              'Изменить карточку персонажа: name, nnDescription (описание для '
              'нейросети), speechManner, characterNotes, notes. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'cardId': {'type': 'string'},
              'name': {'type': 'string'},
              'nnDescription': {'type': 'string'},
              'speechManner': {'type': 'string'},
              'characterNotes': {'type': 'string'},
              'notes': {'type': 'string'},
            },
            'required': ['cardId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'create_location_card',
          description:
              'Создать карточку локации (name необязателен). Мутация, возвращает id.',
          parameters: {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
            },
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'update_location_card',
          description:
              'Изменить карточку локации: name, description, lightingMood, '
              'interiorExterior, timeOfDay, weather, stylePalette. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'cardId': {'type': 'string'},
              'name': {'type': 'string'},
              'description': {'type': 'string'},
              'lightingMood': {'type': 'string'},
              'interiorExterior': {'type': 'string'},
              'timeOfDay': {'type': 'string'},
              'weather': {'type': 'string'},
              'stylePalette': {'type': 'string'},
            },
            'required': ['cardId'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'export_generation_pack',
          description:
              'Записать пакет генерации кадра (prompt.txt/prompt_ru.txt/'
              'manifest.json + references) в folderPath. Мутация (файлы).',
          parameters: {
            'type': 'object',
            'properties': {
              'shotId': {'type': 'string'},
              'folderPath': {'type': 'string'},
            },
            'required': ['folderPath'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'export_animatic',
          description:
              'Экспортировать аниматик из камеры (MP4; без ffmpeg — PNG-'
              'последовательность рядом). scope: shot|scene|project; нужен '
              'открытый 3D-вид. Мутация (файл на диске).',
          parameters: {
            'type': 'object',
            'properties': {
              'scope': {
                'type': 'string',
                'enum': ['shot', 'scene', 'project'],
              },
              'path': {'type': 'string'},
              'shotId': {'type': 'string'},
              'sceneId': {'type': 'string'},
            },
            'required': ['path'],
          },
          mutating: true,
        ),
        AiToolDef(
          name: 'import_script',
          description:
              'Импортировать сценарий из файла (txt/fdx/docx/kitsp) в проект: '
              'сцены добавляются в конец, одним шагом undo. Мутация.',
          parameters: {
            'type': 'object',
            'properties': {
              'path': {'type': 'string'},
            },
            'required': ['path'],
          },
          mutating: true,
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
  /// и возвращают превью текстом. Асинхронна из-за каталога (ассеты).
  Future<AiToolResult> executeTool(String name,
      {Map<String, dynamic> args = const {}, required bool apply}) async {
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
      case 'list_catalog':
        final entries =
            await _ref.read(catalogEntriesProvider.future);
        final category = args['category']?.toString();
        final query = (args['query']?.toString() ?? '').toLowerCase();
        final found = [
          for (final e in entries)
            if ((category == null || category.isEmpty || e.category == category) &&
                (query.isEmpty ||
                    e.stem.toLowerCase().contains(query) ||
                    e.displayName.toLowerCase().contains(query)))
              e,
        ];
        if (found.isEmpty) {
          return const AiToolResult('В каталоге ничего не найдено.');
        }
        return AiToolResult([
          for (final e in found.take(30))
            '${e.stem} — ${e.displayName} [${e.category}]'
                '${e.powerW != null ? ' ${e.powerW!.toStringAsFixed(0)} Вт' : ''}'
                '${e.lumens != null ? ' ${e.lumens!.toStringAsFixed(0)} лм' : ''}',
          if (found.length > 30) '…и ещё ${found.length - 30} (уточните запрос)',
        ].join('\n'));
      case 'place_catalog_item':
        final stem = args['stem']?.toString() ?? '';
        final entries =
            await _ref.read(catalogEntriesProvider.future);
        final entry = entries.where((e) => e.stem == stem).firstOrNull;
        if (entry == null) {
          throw AiException('Модель каталога не найдена: $stem');
        }
        final at = (args['x'] is num && args['y'] is num)
            ? Point((args['x'] as num).toDouble(), (args['y'] as num).toDouble())
            : null;
        if (!apply) {
          return AiToolResult(
              'Будет поставлено: ${entry.displayName} ($stem)'
              '${at != null ? ' в точку (${at.x}, ${at.y})' : ' на свободное место'} — '
              'один шаг undo.');
        }
        final placedId = placeCatalogEntry(_ref, entry, at: at);
        return AiToolResult(
            'Поставлено: ${entry.displayName} (id $placedId).',
            applied: true);
      case 'set_actor_pose':
        final actorId = args['actorId']?.toString() ?? '';
        final actor = scene.actors.where((a) => a.id == actorId).firstOrNull;
        if (actor == null) {
          throw AiException('Актёр не найден: $actorId');
        }
        double field(String k) => (args[k] as num?)?.toDouble() ?? 0;
        final presetName = args['preset']?.toString();
        final pose = (presetName != null && presetName.isNotEmpty
                ? ActorPose.preset(presetName)
                : ActorPose(
                    shoulderL: field('shoulderL'),
                    shoulderR: field('shoulderR'),
                    elbowL: field('elbowL'),
                    elbowR: field('elbowR'),
                    wristL: field('wristL'),
                    wristR: field('wristR'),
                    hipL: field('hipL'),
                    hipR: field('hipR'),
                    kneeL: field('kneeL'),
                    kneeR: field('kneeR'),
                    headPitch: field('headPitch'),
                    headYaw: field('headYaw'),
                    torsoPitch: field('torsoPitch'),
                  ))
            .clamped();
        final start = (args['start'] as num?)?.toDouble() ?? 0;
        var sceneEnd = structure.currentScene?.durationSeconds ?? 20.0;
        for (final p in scene.actorPaths) {
          if (p.duration > sceneEnd) sceneEnd = p.duration;
        }
        final duration =
            ((args['duration'] as num?)?.toDouble() ?? (sceneEnd - start))
                .clamp(0.5, 3600)
                .toDouble();
        final groups = [
          for (final g in const ['arms', 'legs', 'head'])
            if (!pose.onlyGroup(g).isNeutral) g,
        ];
        if (groups.isEmpty) {
          return const AiToolResult('Поза нейтральна — блоки не нужны.');
        }
        if (!apply) {
          return AiToolResult(
              'Будет поставлена поза «${actor.name}» (группы: ${groups.join(', ')}) '
              'на [$start, +${duration.toStringAsFixed(1)} с].');
        }
        final before = scene;
        _ref.read(undoManagerProvider.notifier).recordAction(before);
        var next = scene;
        for (final g in groups) {
          final existing = next.bodyBlocks.where((b) =>
              b.actorId == actorId && b.group == g && (b.start - start).abs() < 0.01).firstOrNull;
          final block = BodyBlock(
            id: existing?.id ?? const Uuid().v4(),
            actorId: actorId,
            group: g,
            start: start,
            duration: duration,
            fadeSeconds: 0.3,
            keys: [BodyPoseKey(time: 0, pose: pose.onlyGroup(g))],
          );
          next = next.upsertBodyBlock(block);
        }
        _ref.read(sceneControllerProvider.notifier).setState(next);
        return AiToolResult(
            'Поза актёра «${actor.name}» поставлена (${groups.join(', ')}).',
            applied: true);
      case 'get_actor_pose':
        final actorId = args['actorId']?.toString() ?? '';
        final t = (args['time'] as num?)?.toDouble() ??
            _ref.read(misePlaybackProvider).time;
        final pose = effectiveActorPose(scene, actorId, t);
        final parts = <String>[
          if (pose.shoulderL != 0) 'shoulderL=${pose.shoulderL.round()}°',
          if (pose.shoulderR != 0) 'shoulderR=${pose.shoulderR.round()}°',
          if (pose.elbowL != 0) 'elbowL=${pose.elbowL.round()}°',
          if (pose.elbowR != 0) 'elbowR=${pose.elbowR.round()}°',
          if (pose.hipL != 0) 'hipL=${pose.hipL.round()}°',
          if (pose.hipR != 0) 'hipR=${pose.hipR.round()}°',
          if (pose.kneeL != 0) 'kneeL=${pose.kneeL.round()}°',
          if (pose.kneeR != 0) 'kneeR=${pose.kneeR.round()}°',
          if (pose.headPitch != 0) 'headPitch=${pose.headPitch.round()}°',
          if (pose.headYaw != 0) 'headYaw=${pose.headYaw.round()}°',
          if (pose.torsoPitch != 0) 'torsoPitch=${pose.torsoPitch.round()}°',
        ];
        return AiToolResult(parts.isEmpty
            ? 'Поза нейтральна на t=$t.'
            : 'Поза на t=$t: ${parts.join(', ')}.');
      case 'set_camera_key':
        final shotIdArg = args['shotId']?.toString();
        Shot? targetShot;
        for (final s in structure.scenes) {
          for (final sh in s.shots) {
            if (sh.id == shotIdArg) targetShot = sh;
          }
        }
        targetShot ??= structure.currentShot;
        if (targetShot == null) {
          throw const AiException('Кадр не найден: в проекте нет кадров.');
        }
        final time = (args['time'] as num).toDouble();
        double? af(String k) => (args[k] as num?)?.toDouble();
        final existing = targetShot.cameraPoints
            .where((p) => (p.time - time).abs() < 0.01)
            .firstOrNull;
        final base = existing ??
            targetShot.cameraPoints.firstOrNull ??
            CameraPoint(
              id: 'base',
              time: time,
              x: targetShot.sceneState.cameras.firstOrNull?.position.x ?? 0,
              y: targetShot.sceneState.cameras.firstOrNull?.position.y ?? 0,
              height:
                  targetShot.sceneState.cameras.firstOrNull?.position.z ?? 1.55,
              yaw: targetShot.sceneState.cameras.firstOrNull?.rotation ?? 0,
              tilt: targetShot.sceneState.cameras.firstOrNull?.tilt ?? 0,
              focalLength:
                  targetShot.sceneState.cameras.firstOrNull?.effectiveFocalLength ??
                      35,
            );
        final point = CameraPoint(
          id: existing?.id ?? const Uuid().v4(),
          time: time,
          x: af('x') ?? base.x,
          y: af('y') ?? base.y,
          height: af('height') ?? base.height,
          yaw: af('yaw') ?? base.yaw,
          tilt: af('tilt') ?? base.tilt,
          focalLength: af('focal') ?? base.focalLength,
        );
        if (!apply) {
          return AiToolResult(
              'Будет ${existing == null ? 'добавлен' : 'обновлён'} ключ камеры '
              'кадра ${targetShot.number} на t=$time: '
              '(${point.x.toStringAsFixed(1)}, ${point.y.toStringAsFixed(1)}, '
              'h=${point.height.toStringAsFixed(1)}), yaw=${point.yaw.round()}°, '
              'focal=${point.focalLength.round()}мм.');
        }
        _ref.read(shotControllerProvider.notifier).updateShot(
              targetShot.id,
              (s) => s.copyWith(cameraPoints: [
                for (final p in s.cameraPoints)
                  if (p.id != point.id) p,
                point,
              ]..sort((a, b) => a.time.compareTo(b.time))),
            );
        return AiToolResult('Ключ камеры поставлен.', applied: true);
      case 'set_light_key':
        final shotIdArg = args['shotId']?.toString();
        Shot? targetShot;
        for (final s in structure.scenes) {
          for (final sh in s.shots) {
            if (sh.id == shotIdArg) targetShot = sh;
          }
        }
        targetShot ??= structure.currentShot;
        if (targetShot == null) {
          throw const AiException('Кадр не найден: в проекте нет кадров.');
        }
        final fixtureId = args['fixtureId']?.toString() ?? '';
        final fixture =
            scene.fixtures.where((f) => f.id == fixtureId).firstOrNull;
        if (fixture == null) {
          throw AiException('Прибор не найден: $fixtureId');
        }
        final time = (args['time'] as num).toDouble();
        final power = (args['power'] as num?)?.toDouble() ?? fixture.power;
        final cct = (args['cct'] as num?)?.toInt() ??
            (args['colorTemperature'] as num?)?.toInt() ??
            fixture.photometricData.colorTemperature;
        final key = LightKey(
            fixtureId: fixtureId,
            time: time,
            power: power.clamp(0, 1),
            colorTemperature: cct);
        if (!apply) {
          return AiToolResult(
              'Будет ключ света кадра ${targetShot.number}: ${fixture.model} '
              'на t=$time — ${(power * 100).round()}%, ${cct}K.');
        }
        _ref.read(shotControllerProvider.notifier).updateShot(
              targetShot.id,
              (s) {
                final replaced = [
                  for (final k in s.lightKeys)
                    if (!(k.fixtureId == fixtureId &&
                        (k.time - time).abs() < 0.01))
                      k,
                  key,
                ]..sort((a, b) => a.time.compareTo(b.time));
                return s.copyWith(lightKeys: replaced);
              },
            );
        return AiToolResult('Ключ света поставлен.', applied: true);
      case 'set_fixture_params':
        final fixtureId = args['fixtureId']?.toString() ?? '';
        final idx = scene.fixtures.indexWhere((f) => f.id == fixtureId);
        if (idx < 0) throw AiException('Прибор не найден: $fixtureId');
        final f = scene.fixtures[idx];
        final power = (args['power'] as num?)?.toDouble();
        final cct = (args['colorTemperature'] as num?)?.toInt() ??
            (args['cct'] as num?)?.toInt();
        final pan = (args['pan'] as num?)?.toDouble();
        final tilt = (args['tilt'] as num?)?.toDouble();
        if (!apply) {
          return AiToolResult(
              'Будут изменены параметры прибора ${f.model}: '
              '${[if (power != null) 'мощность ${(power * 100).round()}%', if (cct != null) '${cct}K', if (pan != null) 'pan ${pan.round()}°', if (tilt != null) 'tilt ${tilt.round()}°'].join(', ')}.');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        _ref.read(sceneControllerProvider.notifier).update(
              (s) => s.updateFixtureAt(
                idx,
                f.copyWith(
                  power: power,
                  pan: pan,
                  tilt: tilt,
                  photometricData: cct == null
                      ? f.photometricData
                      : f.photometricData.copyWith(colorTemperature: cct),
                ),
              ),
            );
        return AiToolResult('Параметры прибора обновлены.', applied: true);
      case 'add_replica':
        final characterName = args['characterName']?.toString() ?? '';
        final text = args['text']?.toString() ?? '';
        if (text.isEmpty) throw const AiException('Пустой текст реплики.');
        var start = (args['start'] as num?)?.toDouble();
        start ??= scene.replicas.fold<double>(
            0.0, (m, r) => r.end > m ? r.end : m);
        final duration = estimateReplicaDuration(text,
            wordsPerSecond: scene.replicaWordsPerSecond);
        if (!apply) {
          return AiToolResult(
              'Будет реплика «$characterName: $text» на [$start, +${duration.toStringAsFixed(1)} с].');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        _ref.read(sceneControllerProvider.notifier).update(
              (s) => s.upsertReplica(Replica(
                id: const Uuid().v4(),
                text: text,
                characterName: characterName,
                start: start!,
                duration: duration,
              )),
            );
        return AiToolResult('Реплика добавлена.', applied: true);
      case 'move_actor':
        final actorId = args['actorId']?.toString() ?? '';
        final ai = scene.actors.indexWhere((a) => a.id == actorId);
        if (ai < 0) throw AiException('Актёр не найден: $actorId');
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        if (!apply) {
          return AiToolResult(
              'Актёр «${scene.actors[ai].name}» переместится в ($x, $y).');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        _ref.read(sceneControllerProvider.notifier).update((s) {
          var next = s.updateActorAt(
              ai, s.actors[ai].copyWith(position: Point(x, y)));
          final path = next.pathForActor(actorId);
          if (path != null && path.points.isNotEmpty) {
            final first = path.points.first;
            next = next.upsertActorPath(ActorPath(
              actorId: actorId,
              points: [
                first.copyWith(x: x, y: y),
                ...path.points.skip(1),
              ],
            ));
          }
          return next;
        });
        return AiToolResult('Актёр перемещён.', applied: true);
      case 'suggest_lighting':
        return AiToolResult(_suggestLightingText(args['goal']?.toString()));
      case 'list_scene_objects':
        final kind = args['kind']?.toString() ?? '';
        final lines = <String>[];
        if (kind.isEmpty || kind == 'actors') {
          for (final a in scene.actors) {
            lines.add(
                'actor ${a.id} «${a.name}» (${a.position.x.toStringAsFixed(1)}, ${a.position.y.toStringAsFixed(1)}) h=${a.height}');
          }
        }
        if (kind.isEmpty || kind == 'fixtures') {
          for (final f in scene.fixtures) {
            lines.add(
                'fixture ${f.id} ${f.model} (${f.position.x.toStringAsFixed(1)}, ${f.position.y.toStringAsFixed(1)}, z=${f.position.z.toStringAsFixed(1)}) ${(f.power * 100).round()}%');
          }
        }
        if (kind.isEmpty || kind == 'stands') {
          for (final s in scene.stands) {
            lines.add(
                'stand ${s.id} ${s.type} (${s.position.x.toStringAsFixed(1)}, ${s.position.y.toStringAsFixed(1)}) h=${s.currentHeight.toStringAsFixed(1)}');
          }
        }
        if (kind.isEmpty || kind == 'cameras') {
          for (final c in scene.cameras) {
            lines.add(
                'camera ${c.id} ${c.name} (${c.position.x.toStringAsFixed(1)}, ${c.position.y.toStringAsFixed(1)}) ${c.focalLength.round()}мм');
          }
        }
        return AiToolResult(
            lines.isEmpty ? 'Объекты не найдены.' : lines.join('\n'));
      case 'set_actor_path_key':
        final actorId = args['actorId']?.toString() ?? '';
        final actor = scene.actors.where((a) => a.id == actorId).firstOrNull;
        if (actor == null) throw AiException('Актёр не найден: $actorId');
        final time = (args['time'] as num).toDouble();
        final x = (args['x'] as num).toDouble();
        final y = (args['y'] as num).toDouble();
        final rotation = (args['rotation'] as num?)?.toDouble();
        final path = scene.pathForActor(actorId);
        final points = path?.points ?? const <PathPoint>[];
        final hasNear = points.any((p) => (p.time - time).abs() < 0.01);
        if (!apply) {
          return AiToolResult(
              'Будет ${hasNear ? 'обновлён' : 'добавлен'} ключ маршрута '
              '«${actor.name}» на t=$time в (${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)}).');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        _ref.read(sceneControllerProvider.notifier).update((s) {
          final cur = s.pathForActor(actorId);
          final pts = <PathPoint>[
            for (final p in cur?.points ?? const <PathPoint>[])
              if ((p.time - time).abs() < 0.01)
                p.copyWith(x: x, y: y, rotation: rotation)
              else
                p,
            if (!points.any((p) => (p.time - time).abs() < 0.01))
              PathPoint(
                  id: const Uuid().v4(),
                  x: x,
                  y: y,
                  time: time,
                  rotation: rotation ?? actor.rotation),
          ]..sort((a, b) => a.time.compareTo(b.time));
          return s.upsertActorPath(
              ActorPath(actorId: actorId, points: pts));
        });
        return AiToolResult('Ключ маршрута поставлен.', applied: true);
      case 'set_stand_params':
        final standId = args['standId']?.toString() ?? '';
        final idx = scene.stands.indexWhere((s) => s.id == standId);
        if (idx < 0) throw AiException('Стойка не найдена: $standId');
        final stand = scene.stands[idx];
        final height = (args['height'] as num?)?.toDouble();
        final rigRaw = args['rig'];
        final rigMerge = <String, double>{
          if (rigRaw is Map)
            for (final e in rigRaw.entries)
              if (e.value is num) e.key.toString(): (e.value as num).toDouble(),
        };
        if (!apply) {
          return AiToolResult(
              'Будут изменены параметры стойки ${stand.type}: '
              '${[if (height != null) 'высота ${height.toStringAsFixed(2)} м', if (rigMerge.isNotEmpty) 'риг $rigMerge'].join(', ')}.');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        _ref.read(sceneControllerProvider.notifier).update(
              (s) => s.updateStandAt(
                idx,
                stand.copyWith(
                  currentHeight: height,
                  rigParams: {
                    ...stand.rigParams,
                    if (height != null) 'height_mm': height * 1000,
                    ...rigMerge,
                  },
                ),
              ),
            );
        return AiToolResult('Параметры стойки обновлены.', applied: true);
      case 'build_truss':
        final tx = (args['x'] as num?)?.toDouble() ?? 0;
        final ty = (args['y'] as num?)?.toDouble() ?? 0;
        final th = ((args['height'] as num?)?.toDouble() ?? 3).clamp(0.5, 12).toDouble();
        final tl = ((args['length'] as num?)?.toDouble() ?? 6).clamp(1, 30).toDouble();
        if (!apply) {
          return AiToolResult(
              'Будет построена ферма ${tl.toStringAsFixed(1)} м на высоте ${th.toStringAsFixed(1)} м '
              'от точки ($tx, $ty): секции, башни, клампы из каталога.');
        }
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        final result = buildTruss(
          scene: scene,
          totalLengthM: tl,
          heightM: th,
          x: tx,
          y: ty,
          newId: const Uuid().v4,
          towerCatalogStem: '16_crank_stand',
          clampCatalogStem: '57_truss_clamp_coupler',
          beamStemsByMm: const {
            2000: '50_truss_quad_2000',
            1000: '49_truss_quad_1000',
          },
        );
        _ref.read(sceneControllerProvider.notifier).setState(result.scene);
        return AiToolResult(
            'Ферма построена: башен ${result.towerCount}'
            '${result.warnings.isEmpty ? '' : ', предупреждения: ${result.warnings.join('; ')}'}.',
            applied: true);
      case 'delete_key':
        final kind = args['kind']?.toString() ?? '';
        final id = args['id']?.toString() ?? '';
        if (kind == 'actor') {
          var found = false;
          for (final path in scene.actorPaths) {
            if (path.points.any((p) => p.id == id)) found = true;
          }
          if (!found) throw AiException('Ключ актёра не найден: $id');
          if (!apply) {
            return const AiToolResult('Будет удалён ключ маршрута актёра.');
          }
          _ref.read(undoManagerProvider.notifier).recordAction(scene);
          _ref.read(sceneControllerProvider.notifier).update((s) {
            var next = s;
            for (final path in s.actorPaths) {
              if (path.points.any((p) => p.id == id)) {
                next = next.upsertActorPath(ActorPath(
                    actorId: path.actorId,
                    points: [
                      for (final p in path.points)
                        if (p.id != id) p,
                    ]));
              }
            }
            return next;
          });
          return AiToolResult('Ключ актёра удалён.', applied: true);
        }
        if (kind == 'camera') {
          Shot? owner;
          for (final sItem in structure.scenes) {
            for (final sh in sItem.shots) {
              if (sh.cameraPoints.any((p) => p.id == id)) owner = sh;
            }
          }
          if (owner == null) {
            throw AiException('Ключ камеры не найден: $id');
          }
          if (!apply) {
            return const AiToolResult('Будет удалён ключ камеры.');
          }
          _ref.read(shotControllerProvider.notifier).updateShot(
                owner.id,
                (s) => s.copyWith(cameraPoints: [
                  for (final p in s.cameraPoints)
                    if (p.id != id) p,
                ]),
              );
          return AiToolResult('Ключ камеры удалён.', applied: true);
        }
        if (kind == 'light') {
          final time = (args['time'] as num?)?.toDouble();
          Shot? owner;
          for (final sItem in structure.scenes) {
            for (final sh in sItem.shots) {
              if (sh.lightKeys.any((k) =>
                  k.fixtureId == id &&
                  (time == null || (k.time - time).abs() < 0.01))) {
                owner = sh;
              }
            }
          }
          if (owner == null) {
            throw AiException('Ключ света не найден: $id');
          }
          if (!apply) {
            return const AiToolResult('Будет удалён ключ света.');
          }
          _ref.read(shotControllerProvider.notifier).updateShot(
                owner.id,
                (s) => s.copyWith(lightKeys: [
                  for (final k in s.lightKeys)
                    if (!(k.fixtureId == id &&
                        (time == null || (k.time - time).abs() < 0.01)))
                      k,
                ]),
              );
          return AiToolResult('Ключ света удалён.', applied: true);
        }
        throw AiException('Неизвестный вид ключа: $kind');
      case 'import_script':
        final path = args['path']?.toString() ?? '';
        final preview = await ScriptImportService.parseFile(File(path));
        if (!apply) {
          return AiToolResult(
              'Будет импортирован сценарий из ${preview.sourceName}: '
              'сцен ${preview.scenes.length}, блоков ${preview.blockCount} — '
              'добавится в конец проекта одним шагом undo.');
        }
        _ref
            .read(shotControllerProvider.notifier)
            .importScriptScenes(preview.scenes);
        return AiToolResult(
            'Сценарий импортирован: сцен ${preview.scenes.length}.',
            applied: true);
      case 'update_character_card':
        final cardId = args['cardId']?.toString() ?? '';
        final card = structure.characterCards
            .where((c) => c.id == cardId)
            .firstOrNull;
        if (card == null) {
          throw AiException('Карточка персонажа не найдена: $cardId');
        }
        if (!apply) {
          return AiToolResult(
              'Будет обновлена карточка «${card.name}»: '
              '${[if (args['name'] != null) 'имя', if (args['nnDescription'] != null) 'описание для нейросети', if (args['speechManner'] != null) 'манера речи', if (args['characterNotes'] != null) 'характер', if (args['notes'] != null) 'заметки'].join(', ')}.');
        }
        _ref.read(shotControllerProvider.notifier).updateCharacterCard(
              cardId,
              (c) => c.copyWith(
                name: args['name']?.toString(),
                nnDescription: args['nnDescription']?.toString(),
                speechManner: args['speechManner']?.toString(),
                characterNotes: args['characterNotes']?.toString(),
                notes: args['notes']?.toString(),
              ),
            );
        return AiToolResult('Карточка персонажа обновлена.', applied: true);
      case 'create_location_card':
        final locName = args['name']?.toString() ?? '';
        if (!apply) {
          return AiToolResult(
              'Будет создана карточка локации${locName.isEmpty ? '' : ' «$locName»'}.');
        }
        final newId = _ref
            .read(shotControllerProvider.notifier)
            .createLocationCard(name: locName);
        return AiToolResult('Карточка локации создана: $newId.',
            applied: true);
      case 'update_location_card':
        final cardId = args['cardId']?.toString() ?? '';
        final locCard =
            structure.locationCards.where((c) => c.id == cardId).firstOrNull;
        if (locCard == null) {
          throw AiException('Карточка локации не найдена: $cardId');
        }
        if (!apply) {
          return AiToolResult(
              'Будет обновлена карточка локации «${locCard.name}».');
        }
        _ref.read(shotControllerProvider.notifier).updateLocationCard(
              cardId,
              (c) => c.copyWith(
                name: args['name']?.toString(),
                description: args['description']?.toString(),
                lightingMood: args['lightingMood']?.toString(),
                interiorExterior: args['interiorExterior']?.toString(),
                timeOfDay: args['timeOfDay']?.toString(),
                weather: args['weather']?.toString(),
                stylePalette: args['stylePalette']?.toString(),
              ),
            );
        return AiToolResult('Карточка локации обновлена.', applied: true);
      case 'export_generation_pack':
        final folderPath = args['folderPath']?.toString() ?? '';
        if (folderPath.isEmpty) {
          throw const AiException('Не указан folderPath для пакета.');
        }
        final shotIdArg = args['shotId']?.toString();
        Shot? packShot;
        for (final s in structure.scenes) {
          for (final sh in s.shots) {
            if (sh.id == shotIdArg) packShot = sh;
          }
        }
        packShot ??= structure.currentShot ??
            structure.scenes
                .where((s) => s.shots.isNotEmpty)
                .firstOrNull
                ?.shots
                .firstOrNull;
        if (packShot == null) {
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
          shot: packShot,
          profile: promptProfiles.first,
          projectDir: projectDir?.isEmpty ?? true ? null : projectDir,
        );
        if (!apply) {
          return AiToolResult(
              'Будет записан пакет кадра ${packShot.number} в $folderPath '
              '(референсов: ${built.references.length}).');
        }
        final folder = await exportShotPack(
            shot: packShot, built: built, packRoot: folderPath);
        return AiToolResult('Пакет записан: $folder', applied: true);
      case 'export_animatic':
        final scopeName = args['scope']?.toString() ?? 'shot';
        final scope = AnimaticScope.values.firstWhere(
          (s) => s.name == scopeName,
          orElse: () => AnimaticScope.shot,
        );
        final outPath = args['path']?.toString() ?? '';
        if (outPath.isEmpty) {
          throw const AiException('Не указан path для аниматика.');
        }
        var shots = selectAnimaticShots(
          structure,
          scope,
          shotId: args['shotId']?.toString() ??
              structure.currentShot?.id,
          sceneId: args['sceneId']?.toString() ??
              structure.currentSceneId,
        );
        // Фолбэки агента: нет текущего кадра — берём первый кадр сцены/проекта.
        if (shots.isEmpty && scope != AnimaticScope.project) {
          shots = selectAnimaticShots(structure, AnimaticScope.scene,
              sceneId: structure.currentSceneId);
        }
        if (shots.isEmpty) {
          // Последний фолбэк — один первый кадр проекта, не весь проект:
          // экспорт аниматика агентом не должен превращаться в рендер всего фильма.
          final firstShot = structure.scenes
              .where((s) => s.shots.isNotEmpty)
              .firstOrNull
              ?.shots
              .firstOrNull;
          if (firstShot != null) shots = [firstShot];
        }
        if (shots.isEmpty) {
          throw const AiException('Нет кадров для аниматика.');
        }
        final frames =
            buildAnimaticFramePlan(shots, fps: 24, pauseBetweenShots: 0);
        if (!apply) {
          return AiToolResult(
              'Будет экспортирован аниматик ($scopeName): ${frames.length} кадров '
              'на ${outPath}. Нужен открытый 3D-вид.');
        }
        final capture = _ref.read(animaticCaptureFnProvider);
        final exportResult = await exportAnimatic(
          shots: shots,
          capture: capture,
          settings: const AnimaticSettings(widthPx: 854, fps: 24),
          outputPath: outPath,
        );
        if (!exportResult.success) {
          return AiToolResult(
              'Экспорт аниматика не выполнен: ${exportResult.errorMessage}');
        }
        return AiToolResult(
            exportResult.isPngSequence
                ? 'Сохранена PNG-последовательность: ${exportResult.outputPath}. ${exportResult.errorMessage ?? ''}'
                : 'Аниматик записан: ${exportResult.outputPath} (${frames.length} кадров).',
            applied: true);
      default:
        throw AiException('Неизвестный инструмент: $name');
    }
  }

  /// Схема света по текущей геометрии: камера → актёр, ключ 45°,
  /// заполнение напротив ×0.35, контровой сзади-сверху. Детерминированно,
  /// без выдуманных характеристик: координаты — из фактических позиций.
  String _suggestLightingText(String? goalRaw) {
    final structure = _ref.read(shotControllerProvider);
    final scene = _ref.read(sceneControllerProvider);
    final actor = scene.actors.firstOrNull;
    if (actor == null) {
      return 'В сцене нет актёров — сначала расставьте их или переместите '
          'инструментом move_actor, потом запросите схему света.';
    }
    final shot = structure.currentShot;
    final camPoint = shot?.cameraPoints.firstOrNull;
    final sceneCam = scene.cameras.firstOrNull;
    final camX = camPoint?.x ?? sceneCam?.position.x ?? 0.6;
    final camY = camPoint?.y ?? sceneCam?.position.y ?? 3.7;
    final yawDeg = camPoint?.yaw ?? sceneCam?.rotation ?? 45;
    final yawRad = yawDeg * math.pi / 180;
    final fx = math.cos(yawRad), fy = -math.sin(yawRad);
    final rx = fy, ry = -fx;
    final ax = actor.position.x, ay = actor.position.y;
    String pt(double along, double side) =>
        '(${(ax + fx * along + rx * side).toStringAsFixed(1)}, '
        '${(ay + fy * along + ry * side).toStringAsFixed(1)})';
    final goal = (goalRaw ?? '').toLowerCase();
    if (goal.contains('силуэт') || goal.contains('контр')) {
      return 'Схема «силуэт/контровой» для кадра ${shot?.number ?? '—'} '
          '(камера ${camX.toStringAsFixed(1)},${camY.toStringAsFixed(1)}):\n'
          'Контровой (главный): ${pt(2.2, 0)}, высота 2.6 м, 2700–3200K, 100% — '
          'ореол по плечам и волосам; ключевой почти выключен, заполнение 10–15% '
          'слева от камеры ${pt(-1.2, -1.6)}, высота 1.6 м.';
    }
    final portrait = goal.contains('портрет');
    final scheme = portrait
        ? 'Рембрандт (ключ 45°/90° к оси камеры, контраст ~4:1)'
        : 'Трёхточечная (ключ 45°, заполнение напротив ×0.35, контровой сзади-сверху)';
    final keySide = portrait ? -2.0 : -1.6;
    return 'Схема «$scheme» для кадра ${shot?.number ?? '—'} '
        '(камера ${camX.toStringAsFixed(1)},${camY.toStringAsFixed(1)}, '
        'актёр ${actor.name} в (${ax.toStringAsFixed(1)}, ${ay.toStringAsFixed(1)})):\n'
        'Ключевой: ${pt(-1.4, keySide)}, высота ${portrait ? 2.4 : 2.2} м, 100%, 5600K (день) или 3200K (интерьер);\n'
        'Заполняющий: ${pt(-1.0, -keySide * 1.1)}, высота 1.8 м, 30–40%, тот же CCT;\n'
        'Контровой: ${pt(2.0, 0.4)}, высота 2.6 м, 3200–4500K — кромка по плечам и волосам.\n'
        'Поставьте приборы place_catalog_item в эти точки на стойки, '
        'затем докрутите set_fixture_params/set_light_key.';
  }

  /// Сохранить историю чата (последние 60 сообщений) в app-support:
  /// агент продолжает длинные задачи между запусками, контекст не теряется.
  Future<void> persistHistory(List<AiChatMessage> history) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file =
          File('${dir.path}${Platform.pathSeparator}ai_chat_history.json');
      await file.parent.create(recursive: true);
      final trimmed =
          history.length > 60 ? history.sublist(history.length - 60) : history;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
          jsonEncode([for (final m in trimmed) m.toJson()]),
          flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // История — best effort: не удалось сохранить — диалог работает и так.
    }
  }

  /// Загрузить сохранённую историю чата (пусто при отсутствии/битом файле).
  static Future<List<AiChatMessage>> loadPersistedHistory() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file =
          File('${dir.path}${Platform.pathSeparator}ai_chat_history.json');
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString()) as List;
      return [
        for (final e in decoded)
          if (e is Map) AiChatMessage.fromJson(e.cast<String, dynamic>()),
      ];
    } catch (_) {
      return const [];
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
    for (var round = 0; round < 12; round++) {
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
                'инструменты пользователь подтверждает отдельно. '
                'База света: трёхточка — ключевой под 45° к оси камеры, заполняющий '
                'напротив в 2–4 раза слабее, контровой сзади-сверху; схему уточняйте '
                'suggest_lighting по геометрии сцены. Модели ищите list_catalog, '
                'ставьте place_catalog_item; позы — set_actor_pose, ключи камеры — '
                'set_camera_key, диммер — set_light_key.',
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
        // Устойчивость длинных задач: ошибка инструмента возвращается модели
        // текстом, цикл не падает — модель может поправить аргументы и повторить.
        try {
          if (def.mutating) {
            final preview =
                await executeTool(name, args: callArgs, apply: false);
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
            final applied =
                await executeTool(name, args: callArgs, apply: true);
            history.add(AiChatMessage('tool', applied.text,
                toolCallId: callId, name: name));
          } else {
            final result =
                await executeTool(name, args: callArgs, apply: false);
            history.add(AiChatMessage('tool', result.text,
                toolCallId: callId, name: name));
          }
        } on AiException catch (e) {
          history.add(AiChatMessage(
              'tool', 'Ошибка инструмента $name: ${e.message}',
              toolCallId: callId, name: name));
        } catch (e) {
          history.add(AiChatMessage(
              'tool', 'Ошибка инструмента $name: $e',
              toolCallId: callId, name: name));
        }
      }
    }
    throw const AiException(
        'Превышен лимит раундов диалога (12). Продолжите новым сообщением — история сохранена.');
  }
}
