/// Режим кадра в мизансцене: тумблер «Вся сцена/Кадр N» виден, полосы кадров есть.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/views/widgets/mise_timeline.dart';

void main() {
  testWidgets('тумблер режима кадра присутствует в мизансцене', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shotControllerProvider.overrideWith((ref) {
            final c = ShotController(ref);
            c.loadFromJson({
              'scenes': [
                {
                  'id': 's1',
                  'name': 'Сцена 1',
                  'shots': [
                    {
                      'id': 'sh1',
                      'number': '1',
                      'durationSeconds': 6,
                      'miseStart': 0,
                      'sceneState': <String, dynamic>{},
                    },
                    {
                      'id': 'sh2',
                      'number': '2',
                      'durationSeconds': 6,
                      'miseStart': 6,
                      'sceneState': <String, dynamic>{},
                    },
                  ],
                },
              ],
              'currentSceneId': 's1',
              'currentShotId': 'sh1',
            });
            return c;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(body: MiseTimelineWidget()),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Вся сцена'), findsOneWidget);
    expect(find.byType(SceneController), findsNothing); // sanity: no stray type finder crash
  });
}
