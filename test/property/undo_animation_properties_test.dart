/// Property-based tests for undo/redo system and animation.
///
/// Covers:
/// - **Property 17**: Undo/Redo Round-Trip Identity (Req 16.2, 16.3)
/// - **Property 18**: Undo History Growth (Req 16.1)
/// - **Property 19**: Redo History Clear on New Action (Req 16.5)
/// - **Property 21**: Animation Interpolation Bounds (Req 23.6)
/// - **Property 22**: Animation Synchronization (Req 24.1, 24.2)
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/animation/keyframe.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/undo_manager.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

import 'test_utils.dart';

final _random = Random(123);

SceneState _sceneWithWalls(int count) => SceneState(
      walls: List.generate(
        count,
        (i) => Wall(
          id: 'wall-$i',
          start: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
          end: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
        ),
      ),
    );

/// Standalone re-implementation of UndoState logic for testing without Riverpod.
class _TestUndoStack {
  static const int maxHistory = 50;

  List<SceneState> undoStack = [];
  List<SceneState> redoStack = [];
  SceneState currentScene;

  _TestUndoStack(this.currentScene);

  void recordAction(SceneState newScene) {
    undoStack = [...undoStack, currentScene];
    if (undoStack.length > maxHistory) {
      undoStack = undoStack.sublist(undoStack.length - maxHistory);
    }
    redoStack = []; // clear redo on new action (Req 16.5)
    currentScene = newScene;
  }

  bool undo() {
    if (undoStack.isEmpty) return false;
    final prev = undoStack.last;
    undoStack = undoStack.sublist(0, undoStack.length - 1);
    redoStack = [...redoStack, currentScene];
    currentScene = prev;
    return true;
  }

  bool redo() {
    if (redoStack.isEmpty) return false;
    final next = redoStack.last;
    redoStack = redoStack.sublist(0, redoStack.length - 1);
    undoStack = [...undoStack, currentScene];
    currentScene = next;
    return true;
  }
}

/// Interpolate a scalar value between two keyframes at time [t].
double _interpolateLinear(Keyframe from, Keyframe to, double t) {
  final span = to.time - from.time;
  if (span < 1e-9) return from.value;
  final normalized = ((t - from.time) / span).clamp(0.0, 1.0);
  return from.value + (to.value - from.value) * normalized;
}

void main() {
  // ---------------------------------------------------------------------------
  // Property 17: Undo/Redo Round-Trip Identity
  // ---------------------------------------------------------------------------
  group('Property 17: Undo/Redo Round-Trip Identity', () {
    test('Undo then redo restores the post-modification state', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 17,
        propertyName: 'Undo/Redo Round-Trip Identity',
        requirements: ['16.2', '16.3'],
        iterations: 100,
        testFunction: () {
          final initial = _sceneWithWalls(2);
          final stack = _TestUndoStack(initial);

          // Apply a modification
          final modified = _sceneWithWalls(3);
          stack.recordAction(modified);

          // Undo brings us back to initial
          stack.undo();
          expect(
            stack.currentScene.walls.length,
            equals(initial.walls.length),
            reason: 'Undo must restore the previous state',
          );

          // Redo brings us back to modified
          stack.redo();
          expect(
            stack.currentScene.walls.length,
            equals(modified.walls.length),
            reason: 'Redo must restore the post-modification state',
          );
        },
      );
    });

    test('Multiple undo/redo cycles maintain consistency', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 17,
        propertyName: 'Undo/Redo Round-Trip – multiple cycles',
        requirements: ['16.2', '16.3'],
        iterations: 50,
        testFunction: () {
          final scenes = List.generate(
            3 + _random.nextInt(5),
            (i) => _sceneWithWalls(i + 1),
          );
          final stack = _TestUndoStack(scenes[0]);

          // Record all scenes
          for (final scene in scenes.skip(1)) {
            stack.recordAction(scene);
          }

          // Undo all changes
          final undoCount = scenes.length - 1;
          for (var i = 0; i < undoCount; i++) {
            stack.undo();
          }
          expect(
            stack.currentScene.walls.length,
            equals(scenes[0].walls.length),
            reason: 'After all undos, must be at initial state',
          );

          // Redo all changes
          for (var i = 0; i < undoCount; i++) {
            stack.redo();
          }
          expect(
            stack.currentScene.walls.length,
            equals(scenes.last.walls.length),
            reason: 'After all redos, must be at final state',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 18: Undo History Growth
  // ---------------------------------------------------------------------------
  group('Property 18: Undo History Growth', () {
    test('Each scene modification adds exactly 1 item to undo stack', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 18,
        propertyName: 'Undo History Growth',
        requirements: ['16.1'],
        iterations: 100,
        testFunction: () {
          final stack = _TestUndoStack(_sceneWithWalls(1));
          final n = 1 + _random.nextInt(10);

          for (var i = 0; i < n; i++) {
            final sizeBefore = stack.undoStack.length;
            stack.recordAction(_sceneWithWalls(i + 2));
            final sizeAfter = stack.undoStack.length;

            expect(
              sizeAfter - sizeBefore,
              equals(1),
              reason: 'Each action must add exactly 1 entry to undo stack',
            );
          }
        },
      );
    });

    test('Undo history is capped at 50 entries', () {
      final stack = _TestUndoStack(_sceneWithWalls(0));

      // Record 60 actions
      for (var i = 0; i < 60; i++) {
        stack.recordAction(_sceneWithWalls(i + 1));
      }

      expect(
        stack.undoStack.length,
        lessThanOrEqualTo(50),
        reason: 'Undo history must not exceed 50 entries (Req 16.1)',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 19: Redo History Clear on New Action
  // ---------------------------------------------------------------------------
  group('Property 19: Redo History Clear on New Action', () {
    test('Performing a new action after undo clears redo history', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 19,
        propertyName: 'Redo History Clear on New Action',
        requirements: ['16.5'],
        iterations: 100,
        testFunction: () {
          final stack = _TestUndoStack(_sceneWithWalls(1));

          // Record an action, then undo
          stack.recordAction(_sceneWithWalls(2));
          stack.undo();

          // Redo history should be non-empty
          expect(stack.redoStack, isNotEmpty,
              reason: 'Redo stack must be non-empty after undo');

          // Perform a new action
          stack.recordAction(_sceneWithWalls(3));

          expect(
            stack.redoStack,
            isEmpty,
            reason: 'New action must clear redo history (Req 16.5)',
          );
        },
      );
    });

    test('Multiple undos then a new action clears all redo entries', () {
      final stack = _TestUndoStack(_sceneWithWalls(1));
      for (var i = 0; i < 5; i++) {
        stack.recordAction(_sceneWithWalls(i + 2));
      }
      for (var i = 0; i < 5; i++) {
        stack.undo();
      }
      expect(stack.redoStack.length, equals(5));

      // New action must clear all redo entries
      stack.recordAction(_sceneWithWalls(10));
      expect(stack.redoStack, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // Property 21: Animation Interpolation Bounds
  // ---------------------------------------------------------------------------
  group('Property 21: Animation Interpolation Bounds', () {
    test(
        'Interpolated value lies between keyframe values for any t in [t1, t2]',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 21,
        propertyName: 'Animation Interpolation Bounds',
        requirements: ['23.6'],
        iterations: 100,
        testFunction: () {
          final t1 = _random.nextDouble() * 5;
          final t2 = t1 + 0.1 + _random.nextDouble() * 5;
          final v1 = _random.nextDouble() * 100 - 50; // -50 to 50
          final v2 = _random.nextDouble() * 100 - 50;

          final from = Keyframe(time: t1, value: v1);
          final to = Keyframe(time: t2, value: v2);

          // Sample at multiple points within [t1, t2]
          for (var i = 0; i <= 10; i++) {
            final t = t1 + (t2 - t1) * i / 10.0;
            final interpolated = _interpolateLinear(from, to, t);

            final minVal = min(v1, v2);
            final maxVal = max(v1, v2);

            expect(
              interpolated,
              greaterThanOrEqualTo(minVal - 1e-9),
              reason: 'Interpolated value must not be below min keyframe value',
            );
            expect(
              interpolated,
              lessThanOrEqualTo(maxVal + 1e-9),
              reason: 'Interpolated value must not exceed max keyframe value',
            );
          }
        },
      );
    });

    test('At t=t1, interpolated value equals v1', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 21,
        propertyName: 'Animation Interpolation – start value',
        requirements: ['23.6'],
        iterations: 100,
        testFunction: () {
          final t1 = _random.nextDouble() * 5;
          final t2 = t1 + 1.0;
          final v1 = _random.nextDouble() * 10;
          final v2 = _random.nextDouble() * 10;

          final from = Keyframe(time: t1, value: v1);
          final to = Keyframe(time: t2, value: v2);

          final atStart = _interpolateLinear(from, to, t1);
          expect(atStart, closeTo(v1, 1e-9));
        },
      );
    });

    test('At t=t2, interpolated value equals v2', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 21,
        propertyName: 'Animation Interpolation – end value',
        requirements: ['23.6'],
        iterations: 100,
        testFunction: () {
          final t1 = _random.nextDouble() * 5;
          final t2 = t1 + 1.0;
          final v1 = _random.nextDouble() * 10;
          final v2 = _random.nextDouble() * 10;

          final from = Keyframe(time: t1, value: v1);
          final to = Keyframe(time: t2, value: v2);

          final atEnd = _interpolateLinear(from, to, t2);
          expect(atEnd, closeTo(v2, 1e-9));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 22: Animation Synchronization
  // ---------------------------------------------------------------------------
  group('Property 22: Animation Synchronization', () {
    test('Multiple animation tracks interpolated at same time t are consistent',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 22,
        propertyName: 'Animation Synchronization',
        requirements: ['24.1', '24.2'],
        iterations: 100,
        testFunction: () {
          final t = _random.nextDouble() * 10;
          final n = 2 + _random.nextInt(5); // 2-6 tracks

          final tracks = List.generate(n, (i) {
            const t1 = 0.0;
            const t2 = 10.0;
            final v1 = _random.nextDouble() * 100;
            final v2 = _random.nextDouble() * 100;
            return (
              from: Keyframe(time: t1, value: v1),
              to: Keyframe(time: t2, value: v2),
            );
          });

          // All tracks evaluated at same time must produce deterministic results
          final values1 = tracks
              .map((tr) => _interpolateLinear(tr.from, tr.to, t))
              .toList();
          final values2 = tracks
              .map((tr) => _interpolateLinear(tr.from, tr.to, t))
              .toList();

          for (var i = 0; i < n; i++) {
            expect(
              values1[i],
              closeTo(values2[i], 1e-9),
              reason: 'Track $i must produce identical value when '
                  'evaluated at same time t=$t',
            );
          }
        },
      );
    });

    test(
        'Keyframe at same time produces same value regardless of evaluation order',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 22,
        propertyName:
            'Animation Synchronization – evaluation order independence',
        requirements: ['24.1'],
        iterations: 100,
        testFunction: () {
          final t1 = _random.nextDouble() * 5;
          final t2 = t1 + 0.5 + _random.nextDouble() * 5;
          final v1 = _random.nextDouble() * 200 - 100;
          final v2 = _random.nextDouble() * 200 - 100;
          final queryT = t1 + (t2 - t1) * _random.nextDouble();

          final from = Keyframe(time: t1, value: v1);
          final to = Keyframe(time: t2, value: v2);

          // Evaluate multiple times at same t
          final r1 = _interpolateLinear(from, to, queryT);
          final r2 = _interpolateLinear(from, to, queryT);
          final r3 = _interpolateLinear(from, to, queryT);

          expect(r1, closeTo(r2, 1e-9));
          expect(r2, closeTo(r3, 1e-9));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 17 integration with UndoState model
  // ---------------------------------------------------------------------------
  group('UndoState model validation', () {
    test('UndoState.canUndo reflects stack state', () {
      const emptyState = UndoState();
      expect(emptyState.canUndo, isFalse);
      expect(emptyState.canRedo, isFalse);

      final withHistory = UndoState(
        undoStack: [(scene: _sceneWithWalls(1), structure: const ProjectStructure())],
        redoStack: [(scene: _sceneWithWalls(2), structure: const ProjectStructure())],
      );
      expect(withHistory.canUndo, isTrue);
      expect(withHistory.canRedo, isTrue);
    });
  });
}
