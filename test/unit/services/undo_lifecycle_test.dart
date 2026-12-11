/// Tests for undo lifecycle (AUDIT C5/C7, Этап 2 item 3):
/// - one history entry per pointer gesture, not per mouse-move;
/// - opening/creating a project clears undo history (no undoing into the
///   previous project).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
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
}
