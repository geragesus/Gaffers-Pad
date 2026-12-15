/// ИИ-агент (Фаза 6.1): фейковый транспорт — tool-вызовы, dry-run превью,
/// подтверждение мутации, резолв модели через /models, честные ошибки.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/character_record.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/ai_agent_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

class _FakeTransport {
  final List<String> responses;
  final bodies = <String>[];
  var _i = 0;

  _FakeTransport(this.responses);

  Future<String> call({
    required String method,
    required String url,
    required Map<String, String> headers,
    String? body,
  }) async {
    if (body != null) bodies.add(body);
    if (method == 'GET') {
      return jsonEncode({
        'data': [
          {'id': 'test-model'},
        ],
      });
    }
    final r = responses[_i < responses.length ? _i : responses.length - 1];
    _i++;
    return r;
  }
}

String _toolCallResponse(String content) => jsonEncode({
      'choices': [
        {
          'message': {
            'role': 'assistant',
            'content': content,
            'tool_calls': [
              {
                'id': 'call-1',
                'type': 'function',
                'function': {
                  'name': 'assemble_scene_from_script',
                  'arguments': '{}',
                },
              },
            ],
          },
        },
      ],
    });

String _textResponse(String content) => jsonEncode({
      'choices': [
        {
          'message': {'role': 'assistant', 'content': content},
        },
      ],
    });

void main() {
  late ProviderContainer c;
  late ShotController ctrl;

  setUp(() {
    c = ProviderContainer();
    addTearDown(c.dispose);
    ctrl = c.read(shotControllerProvider.notifier);
    final sceneId = c.read(shotControllerProvider).currentSceneId!;
    ctrl.addScriptBlock(sceneId, kScriptBlockAction, text: 'Маша входит.');
    ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
        character: 'МАША', text: 'Привет.');
  });

  AiAgentService service(_FakeTransport fake) => AiAgentService(
        c,
        transport: fake.call,
        settings: const AiSettings(baseUrl: 'http://127.0.0.1:47831/v1'),
      );

  test('мутация отклонена: проект не изменён, цикл завершается ответом', () async {
    final fake = _FakeTransport([
      _toolCallResponse('Собираю сцену…'),
      _textResponse('Понял, без изменений.'),
    ]);
    final svc = service(fake);
    final history = [const AiChatMessage.user('Собери сцену')];
    final reply = await svc.sendUserMessage(history, confirm: (_) async => false);

    expect(reply, 'Понял, без изменений.');
    expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);
    expect(
      history.where((m) => m.role == 'tool').single.content,
      contains('отклонил'),
    );
    expect(fake.bodies.first, contains('"model":"test-model"'),
        reason: 'модель разрешилась через /models');
  });

  test('мутация разрешена: сцена собрана через контроллер', () async {
    final fake = _FakeTransport([
      _toolCallResponse('Собираю сцену…'),
      _textResponse('Готово, сцена собрана.'),
    ]);
    final svc = service(fake);
    final history = [const AiChatMessage.user('Собери сцену')];
    AiPendingTool? seen;
    final reply = await svc.sendUserMessage(
      history,
      confirm: (pending) async {
        seen = pending;
        return true;
      },
    );
    expect(reply, 'Готово, сцена собрана.');
    expect(seen!.name, 'assemble_scene_from_script');
    expect(seen!.previewText, contains('кадров +1'));
    expect(c.read(shotControllerProvider).currentScene!.shots, hasLength(1));
    expect(c.read(shotControllerProvider).characterCards, hasLength(1));
  });

  test('read-only инструменты выполняются напрямую', () async {
    final svc = service(_FakeTransport(const []));
    final summary =
        await svc.executeTool('get_project_summary', apply: false);
    expect(summary.text, contains('Сцен: 1'));
    expect(summary.applied, isFalse);

    expect(() async => await svc.executeTool('нет_такого', apply: false),
        throwsA(isA<AiException>()));
  });

  test('новые инструменты: поза актёра, ключ света, схема света', () async {
    final svc = service(_FakeTransport(const []));
    final sceneNotifier = c.read(sceneControllerProvider.notifier);
    // Актёр и прибор в живой сцене.
    sceneNotifier.update((s) => s.copyWith(
          actors: [
            ...s.actors,
            const Actor(
                id: 'ax1',
                name: 'Тест',
                position: Point(1, 1),
                height: 1.75),
          ],
          fixtures: [
            ...s.fixtures,
            const Fixture(
              id: 'fx1',
              model: 'LED',
              position: Point3D(0, 0, 2),
              photometricData: PhotometricData(
                  lumens: 1000,
                  beamAngle: 45,
                  fieldAngle: 80,
                  colorTemperature: 3200),
            ),
          ],
        ));
    ctrl.addShotAtTime(0);
    final shotId = c.read(shotControllerProvider).currentShot!.id;

    // Поза по пресету: dry-run ничего не меняет, apply создаёт блоки рук.
    final posePreview = await svc.executeTool('set_actor_pose', args: {
      'actorId': 'ax1',
      'preset': 'point',
    }, apply: false);
    expect(posePreview.text, contains('поза'));
    expect(c.read(sceneControllerProvider).bodyBlocks, isEmpty);

    final poseApplied = await svc.executeTool('set_actor_pose', args: {
      'actorId': 'ax1',
      'preset': 'point',
    }, apply: true);
    expect(poseApplied.applied, isTrue);
    expect(
        c
            .read(sceneControllerProvider)
            .bodyBlocks
            .where((b) => b.actorId == 'ax1')
            .length,
        greaterThanOrEqualTo(1));

    // Ключ света: dry-run, затем apply — ключ в кадре.
    final keyPreview = await svc.executeTool('set_light_key', args: {
      'fixtureId': 'fx1',
      'time': 1.5,
      'power': 0.6,
      'cct': 4500,
    }, apply: false);
    expect(keyPreview.text, contains('60%'));
    final keyApplied = await svc.executeTool('set_light_key', args: {
      'fixtureId': 'fx1',
      'time': 1.5,
      'power': 0.6,
      'cct': 4500,
    }, apply: true);
    expect(keyApplied.applied, isTrue);
    final keys = c
        .read(shotControllerProvider)
        .scenes
        .expand((s) => s.shots)
        .where((s) => s.id == shotId)
        .first
        .lightKeys;
    expect(keys.single.power, 0.6);
    expect(keys.single.colorTemperature, 4500);

    // Схема света: координаты вычислены по геометрии.
    final suggest = await svc.executeTool('suggest_lighting', apply: false);
    expect(suggest.text, contains('Ключевой'));
    expect(suggest.text, contains('Заполняющий'));
  });

  test('новые инструменты: карточки локации/персонажа и пакет генерации', () async {
    final svc = service(_FakeTransport(const []));
    final ctrl = c.read(shotControllerProvider.notifier);

    // Локация: создать + обновить.
    final created = await svc.executeTool('create_location_card',
        args: {'name': 'Кухня'}, apply: true);
    expect(created.applied, isTrue);
    final locCard = c.read(shotControllerProvider).locationCards.single;
    expect(locCard.name, 'Кухня');
    await svc.executeTool('update_location_card', args: {
      'cardId': locCard.id,
      'lightingMood': 'Тёплый вечер',
    }, apply: true);
    expect(
        c.read(shotControllerProvider).locationCards.single.lightingMood,
        'Тёплый вечер');

    // Персонаж: карточка из записи + правка описания.
    c.read(sceneControllerProvider.notifier).update(
          (s) => s.copyWith(characters: const [
            CharacterRecord(id: 'rec9', name: 'Тест'),
          ]),
        );
    final cardId = ctrl.createCharacterCardFromRecord('rec9');
    await svc.executeTool('update_character_card', args: {
      'cardId': cardId,
      'nnDescription': 'Женщина в красном',
    }, apply: true);
    expect(
        c.read(shotControllerProvider).characterCards.single.nnDescription,
        'Женщина в красном');

    // Пакет генерации: preview ничего не пишет, apply пишет файлы.
    ctrl.addShotAtTime(0);
    final shotId = c.read(shotControllerProvider).currentShot!.id;
    final tmp = await Directory.systemTemp.createTemp('gaffer_aipack_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    final preview = await svc.executeTool('export_generation_pack', args: {
      'shotId': shotId,
      'folderPath': tmp.path,
    }, apply: false);
    expect(preview.text, contains('Будет записан пакет'));
    expect(await Directory('${tmp.path}/shot_1').exists(), isFalse);

    final applied = await svc.executeTool('export_generation_pack', args: {
      'shotId': shotId,
      'folderPath': tmp.path,
    }, apply: true);
    expect(applied.applied, isTrue);
    expect(await File('${tmp.path}/shot_1/prompt.txt').exists(), isTrue);
    expect(await File('${tmp.path}/shot_1/manifest.json').exists(), isTrue);
  });

  test('resolve: OPENROUTER_API_KEY даёт пресет Muse Spark 1.1', () {
    final or = AiSettings.resolve({'OPENROUTER_API_KEY': 'sk-or-test'});
    expect(or.baseUrl, 'https://openrouter.ai/api/v1');
    expect(or.model, 'meta/muse-ember-1.1:free');
    expect(or.looksConfigured, isTrue);

    final gp = AiSettings.resolve({
      'GP_LLM_BASE_URL': 'https://example.com/v1/',
      'GP_LLM_API_KEY': 'k',
      'GP_LLM_MODEL': 'm1',
      'OPENROUTER_API_KEY': 'sk-or-test',
    });
    expect(gp.baseUrl, 'https://example.com/v1');
    expect(gp.model, 'm1');

    final local = AiSettings.resolve(const {});
    expect(local.baseUrl, 'http://127.0.0.1:47831/v1');
  });

  test('looksConfigured: локальный сервер — да, внешний без ключа и модели — нет', () {
    expect(
        const AiSettings(baseUrl: 'http://127.0.0.1:47831/v1').looksConfigured,
        isTrue);
    expect(const AiSettings(baseUrl: 'https://api.example.com/v1').looksConfigured,
        isFalse);
    expect(
        const AiSettings(baseUrl: 'https://api.example.com/v1', model: 'm')
            .looksConfigured,
        isTrue);
  });
}
