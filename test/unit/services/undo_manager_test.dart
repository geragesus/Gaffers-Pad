/// Unit tests for UndoState (standalone model tests, no Riverpod).
///
/// Tests the UndoState model directly without requiring a ProviderContainer.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

SceneState _scene(int wallCount) => SceneState(
      walls: List.generate(
        wallCount,
        (i) => Wall(
          id: 'w$i',
          start: Point(i.toDouble(), 0),
          end: Point(i + 5.0, 0),
        ),
      ),
    );

void main() {
  ProjectSnapshot _snap(int n) =>
      (scene: _scene(n), structure: const ProjectStructure());

  group('UndoState model', () {
    test('initial state has empty stacks', () {
      const state = UndoState();
      expect(state.undoStack, isEmpty);
      expect(state.redoStack, isEmpty);
      expect(state.canUndo, isFalse);
      expect(state.canRedo, isFalse);
    });

    test('canUndo is true when undo stack has entries', () {
      final state = UndoState(undoStack: [_snap(1)]);
      expect(state.canUndo, isTrue);
    });

    test('canRedo is true when redo stack has entries', () {
      final state = UndoState(redoStack: [_snap(2)]);
      expect(state.canRedo, isTrue);
    });

    test('copyWith updates undoStack', () {
      const state = UndoState();
      final updated = state.copyWith(undoStack: [_snap(1), _snap(2)]);
      expect(updated.undoStack.length, 2);
      expect(updated.redoStack, isEmpty);
    });

    test('copyWith updates redoStack', () {
      const state = UndoState();
      final updated = state.copyWith(redoStack: [_snap(1)]);
      expect(updated.redoStack.length, 1);
      expect(updated.undoStack, isEmpty);
    });

    test('copyWith preserves unchanged fields', () {
      final original =
          UndoState(undoStack: [_snap(1)], redoStack: [_snap(2)]);
      final updated = original.copyWith(undoStack: [_snap(3), _snap(4)]);
      expect(updated.undoStack.length, 2);
      expect(updated.redoStack.length, 1); // preserved
    });
  });
}
