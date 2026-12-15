/// ИИ-агент (Фаза 6.1): фейковый транспорт — tool-вызовы, dry-run превью,
/// подтверждение мутации, резолв модели через /models, честные ошибки.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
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

  test('read-only инструменты выполняются напрямую', () {
    final svc = service(_FakeTransport(const []));
    final summary = svc.executeTool('get_project_summary', apply: false);
    expect(summary.text, contains('Сцен: 1'));
    expect(summary.applied, isFalse);

    expect(() => svc.executeTool('нет_такого', apply: false),
        throwsA(isA<AiException>()));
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
