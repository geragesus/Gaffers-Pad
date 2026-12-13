/// R4: вход в кадр, локальные ключи, автоточка, монитор по кадру под ползунком.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/fly_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

void main() {
  group('shotAtGlobalTime', () {
    final shots = <Shot>[
      for (final e in (buildExampleStructure(buildExampleProject())['scenes']
              as List)
          .first['shots'] as List)
        Shot.fromJson(e as Map<String, dynamic>),
    ];
    test('кадр под ползунком: начало включительно, конец — нет', () {
      expect(shotAtGlobalTime(shots, 0)?.number, '1');
      expect(shotAtGlobalTime(shots, 6.9)?.number, '1');
      expect(shotAtGlobalTime(shots, 7)?.number, '2');
      expect(shotAtGlobalTime(shots, 19.9)?.number, '3');
      expect(shotAtGlobalTime(shots, 25), isNull);
    });
  });

  group('shotAspectFromFormat', () {
    test('пресеты, свой и числовой', () {
      expect(shotAspectFromFormat('16:9'), closeTo(16 / 9, 1e-9));
      expect(shotAspectFromFormat('2.39:1'), closeTo(2.39, 1e-9));
      expect(shotAspectFromFormat('1.85:1'), closeTo(1.85, 1e-9));
      expect(shotAspectFromFormat('custom:2.0'), 2.0);
      expect(shotAspectFromFormat('2.0'), 2.0);
      expect(shotAspectFromFormat('мусор'), closeTo(16 / 9, 1e-9));
    });
  });

  group('shouldAutoKey', () {
    test('правило: включён, вне проигрывания, заметное смещение', () {
      expect(
          shouldAutoKey(
              enabled: true, playing: false, distMoved: 0.2, yawDeltaDeg: 0),
          isTrue);
      expect(
          shouldAutoKey(
              enabled: true, playing: true, distMoved: 1, yawDeltaDeg: 0),
          isFalse);
      expect(
          shouldAutoKey(
              enabled: false, playing: false, distMoved: 1, yawDeltaDeg: 0),
          isFalse);
      expect(
          shouldAutoKey(
              enabled: true, playing: false, distMoved: 0.05, yawDeltaDeg: 1),
          isFalse);
    });
  });

  test('addShotAtTime ставит кадр в ползунок по порядку и одним undo', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    final ctrl = c.read(shotControllerProvider.notifier);
    ctrl.loadFromJson(buildExampleStructure(example));

    final newId = ctrl.addShotAtTime(10, durationSeconds: 3);
    expect(newId, isNotNull);
    final shots = c.read(shotControllerProvider).currentScene!.shots;
    expect(shots.map((s) => s.miseStart), [0.0, 7.0, 10.0, 14.0]);
    final created = shots.firstWhere((s) => s.id == newId);
    expect(created.durationSeconds, 3);
    expect(created.cameraPoints.single.time, 0);
    expect(c.read(shotControllerProvider).currentShotId, newId);

    c.read(undoManagerProvider.notifier).undo();
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 3);
  });
}
