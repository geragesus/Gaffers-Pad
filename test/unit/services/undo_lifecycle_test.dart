/// Tests for undo lifecycle (AUDIT C5/C7, Этап 2 item 3):
/// - one history entry per pointer gesture, not per mouse-move;
/// - opening/creating a project clears undo history (no undoing into the
///   previous project).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/project/floor.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_serializer.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

SceneState _scene(String wallId) => SceneState(
      walls: [Wall(id: wallId, start: const Point(0, 0), end: const Point(1, 0))],
    );

void main() {
  group('one undo entry per gesture', () {
    test('repeated moves within one gesture record a single entry', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final undo = container.read(undoManagerProvider.notifier);

      undo.beginGesture();
      // Simulate many pointer-move updates during a single drag/draw.
      for (var i = 0; i < 10; i++) {
        undo.recordActionOncePerGesture(_scene('w$i'));
      }
      undo.endGesture();

      expect(container.read(undoManagerProvider).undoStack, hasLength(1));
    });

    test('a new gesture records again', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final undo = container.read(undoManagerProvider.notifier);

      undo.beginGesture();
      undo.recordActionOncePerGesture(_scene('a'));
      undo.endGesture();

      undo.beginGesture();
      undo.recordActionOncePerGesture(_scene('b'));
      undo.recordActionOncePerGesture(_scene('b2'));
      undo.endGesture();

      expect(container.read(undoManagerProvider).undoStack, hasLength(2));
    });
  });

  group('project open/new clears undo history', () {
    late Directory tmp;
    late ProviderContainer container;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_undo_test_');
      container = ProviderContainer();
      addTearDown(container.dispose);
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    void seedHistory() {
      final undo = container.read(undoManagerProvider.notifier);
      final scenes = container.read(sceneControllerProvider.notifier);
      scenes.setState(_scene('s1'));
      undo.recordAction(_scene('s0'));
      scenes.setState(_scene('s2'));
      undo.recordAction(_scene('s1'));
      undo.undo(); // now both undo and redo stacks are non-empty
      expect(container.read(undoManagerProvider).canUndo, isTrue);
      expect(container.read(undoManagerProvider).canRedo, isTrue);
    }

    test('load() clears undo and redo history', () async {
      final service = container.read(projectServiceProvider);
      final path = '${tmp.path}/proj.gpd';
      await service.save(filePath: path);

      seedHistory();
      await service.load(path);

      final history = container.read(undoManagerProvider);
      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);
    });

    test('newProject() clears undo and redo history', () {
      final service = container.read(projectServiceProvider);
      seedHistory();

      service.newProject();

      final history = container.read(undoManagerProvider);
      expect(history.canUndo, isFalse);
      expect(history.canRedo, isFalse);
    });
  });

  group('active floor preservation on undo/redo', () {
    SceneState sceneWithFloors(List<String> floorIds, String? active) =>
        SceneState(
          floors: floorIds
              .map((id) => Floor(id: id, name: id, elevationM: 0))
              .toList(),
          activeFloorId: active,
        );

    late ProviderContainer container;
    late SceneController scenes;
    late UndoManager undo;

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      scenes = container.read(sceneControllerProvider.notifier);
      undo = container.read(undoManagerProvider.notifier);
    });

    String? active() => container.read(sceneControllerProvider).activeFloorId;

    test('undo does not revert an unrecorded floor switch', () {
      final atF1 = sceneWithFloors(['f1', 'f2'], 'f1');
      scenes.setState(atF1);
      undo.recordAction(atF1);
      scenes.setState(sceneWithFloors(['f1', 'f2'], 'f2')); // user switched

      undo.undo();

      expect(active(), 'f2',
          reason: 'floor switching is not undoable — undo must keep it');
    });

    test('redo does not revert an unrecorded floor switch', () {
      final atF1 = sceneWithFloors(['f1', 'f2'], 'f1');
      scenes.setState(atF1);
      undo.recordAction(atF1);
      scenes.setState(sceneWithFloors(['f1', 'f2'], 'f2'));
      undo.undo(); // scene back to atF1 snapshot, redo holds f2-scene
      scenes.setState(sceneWithFloors(['f1', 'f2'], 'f1')); // switch again

      undo.redo();

      expect(active(), 'f1');
    });

    test('undo falls back to an existing floor when active one is gone',
        () {
      // Snapshot being restored has floors f2,f3 with f3 active.
      final snapshot = sceneWithFloors(['f2', 'f3'], 'f3');
      scenes.setState(sceneWithFloors(['f1'], 'f1'));
      undo.recordAction(snapshot);

      undo.undo();

      expect(active(), 'f2',
          reason: 'f1 does not exist in restored scene — pick first floor');
      expect(
          container.read(sceneControllerProvider).floors.map((f) => f.id),
          ['f2', 'f3']);
    });

    test('undo falls back to null when restored scene has no floors', () {
      scenes.setState(sceneWithFloors(['f1'], 'f1'));
      undo.recordAction(SceneState.empty());

      undo.undo();

      expect(active(), isNull);
      expect(container.read(sceneControllerProvider).floors, isEmpty);
    });
  });
}
