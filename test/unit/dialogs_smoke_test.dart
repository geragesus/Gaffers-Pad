/// Widget-тесты диалогов и панели без реальной мыши (синтетические тапы
/// тестера): аниматик-диалог (путь ошибки без 3D), промпт-диалог (генерация),
/// секция карточки персонажа (создание из панели).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/character_record.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/services/animatic_service.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/views/dialogs/animatic_export_dialog.dart';
import 'package:gaffers_pad/views/dialogs/shot_prompt_dialog.dart';
import 'package:gaffers_pad/views/properties/character_properties_panel.dart';

Map<String, dynamic> _structureJson() => {
      'scenes': [
        {
          'id': 's1',
          'name': 'Сцена 1',
          'shots': [
            {
              'id': 'sh1',
              'number': '1',
              'description': 'Маша входит.',
              'durationSeconds': 4,
              'miseStart': 0,
              'sceneState': {
                'replicas': [
                  {
                    'id': 'r1',
                    'text': 'Привет.',
                    'character': 'МАША',
                    'start': 0.5,
                    'duration': 1,
                  },
                ],
              },
            },
          ],
        },
      ],
      'currentSceneId': 's1',
      'currentShotId': 'sh1',
    };

ProviderScope _scopeWithShot(Widget child, {ProviderContainer? container}) {
  final overrides = [
    // Живая сцена с той же репликой: loadFromJson синхронизирует геометрию
    // и реплики живой сцены в кадры (как в реальном потоке загрузки).
    sceneControllerProvider.overrideWith((ref) {
      final c = SceneController();
      c.update((s) => s.copyWith(replicas: const [
            Replica(
                id: 'r1',
                text: 'Привет.',
                characterName: 'МАША',
                start: 0.5,
                duration: 1),
          ]));
      return c;
    }),
    shotControllerProvider.overrideWith((ref) {
      final c = ShotController(ref);
      c.loadFromJson(_structureJson());
      return c;
    }),
  ];
  return ProviderScope(
    parent: container,
    overrides: overrides,
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  testWidgets('диалог аниматика: без 3D-вида — честная ошибка', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_scopeWithShot(
      const AnimaticExportDialog(
          initialScope: AnimaticScope.shot, shotId: 'sh1'),
    ));
    await tester.pump();
    expect(find.text('Аниматик из камеры (MP4)'), findsOneWidget);
    expect(find.text('Один кадр'), findsOneWidget);

    await tester.tap(find.text('Экспорт'));
    await tester.pump();
    expect(find.textContaining('3D-вид не загружен'), findsOneWidget);
  });

  testWidgets('диалог промпта: генерация EN с репликой дословно', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_scopeWithShot(
      const ShotPromptDialog(initialShotId: 'sh1'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('Промпт EN:'), findsOneWidget);
    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    // Поля по порядку: стиль, негативы, EN, RU.
    expect(fields.length, greaterThanOrEqualTo(4));
    expect(fields[2].controller!.text, contains('МАША: "Привет."'));
    expect(fields[3].controller!.text, contains('«Привет.»'));
  });

  testWidgets('панель персонажа: создание карточки из секции', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      sceneControllerProvider.overrideWith((ref) {
        final c = SceneController();
        c.update((s) => s.copyWith(characters: const [
              CharacterRecord(id: 'rec1', name: 'МАША', gender: 'f'),
            ]));
        return c;
      }),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CharacterPropertiesPanel(characterId: 'rec1'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Карточка для нейросети'), findsOneWidget);
    expect(find.text('Создать карточку персонажа'), findsOneWidget);

    await tester.ensureVisible(find.text('Создать карточку персонажа'));
    await tester.tap(find.text('Создать карточку персонажа'));
    await tester.pump();

    expect(container.read(shotControllerProvider).characterCards, hasLength(1));
    expect(find.text('Описание для нейросети'), findsOneWidget);
  });
}
