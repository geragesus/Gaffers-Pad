/// Tests for animation playback vs undo history (Этап 2 item 3):
/// playing/scrubbing writes interpolated poses into the live scene, but
/// must not add history entries, must not erase redo, and a later real
/// edit must snapshot the pre-playback scene — not an interpolated pose.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/animation/keyframe.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/animation_engine.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

SceneState _sceneWithPower(double power) => SceneState(
      fixtures: [
        Fixture(
          id: 'f1',
          model: 'M',
          manufacturer: 'T',
          position: const Point3D(0, 0, 3),
          power: power,
          photometricData: const PhotometricData(
            lumens: 1000,
            beamAngle: 45,
            fieldAngle: 60,
            colorTemperature: 3200,
          ),
        ),
      ],
    );

const _anim = SceneAnimation(
  duration: 2.0,
  tracks: [
    AnimationTrack(
      objectId: 'f1',
      property: 'power',
      keyframes: [
        Keyframe(time: 0, value: 0),
        Keyframe(time: 2, value: 1),
      ],
    ),
  ],
);

void main() {
  group('animation playback and undo history', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(sceneControllerProvider.notifier).setState(
            _sceneWithPower(0.8),
          );
      container.read(sceneAnimationProvider.notifier).state = _anim;
    });

    double livePower() =>
        container.read(sceneControllerProvider).fixtures.single.power;

    test('play/tick/seek do not change undo/redo stacks', () {
      final undo = container.read(undoManagerProvider.notifier);
      // Seed: one undo entry and one redo entry.
      undo.recordAction(_sceneWithPower(0.1));
      container.read(sceneControllerProvider.notifier).setState(
            _sceneWithPower(0.8),
          );
      undo.recordAction(_sceneWithPower(0.2));
      undo.undo();
      final beforeUndo = container.read(undoManagerProvider).undoStack;
      final beforeRedo = container.read(undoManagerProvider).redoStack;
      expect(beforeUndo, hasLength(1));
      expect(beforeRedo, hasLength(1));

      final engine = container.read(animationEngineProvider.notifier);
      engine.play();
      engine.tick(0.5);
      engine.tick(0.5);
      engine.seekTo(1.5);
      engine.pause();

      final after = container.read(undoManagerProvider);
      expect(after.undoStack.length, beforeUndo.length);
      expect(after.redoStack.length, beforeRedo.length);
    });

    test('edit after playback snapshots the pre-playback scene, not a pose',
        () {
      final engine = container.read(animationEngineProvider.notifier);
      final undo = container.read(undoManagerProvider.notifier);

      engine.play();
      engine.tick(1.0); // live scene now shows interpolated pose (power ~0.5)
      expect(livePower(), closeTo(0.5, 0.01));

      // A real user edit records the current (preview) scene as previous,
      // exactly like every caller in the app does.
      undo.recordAction(container.read(sceneControllerProvider));
      container.read(sceneControllerProvider.notifier).setState(
            _sceneWithPower(0.9),
          );

      undo.undo();
      // Undo must return to the scene as it was BEFORE playback (0.8),
      // not to the mid-playback interpolated pose (~0.5).
      expect(livePower(), closeTo(0.8, 0.001));
    });
  });
}
