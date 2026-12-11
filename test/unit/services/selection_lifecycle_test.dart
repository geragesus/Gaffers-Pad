/// Selection lifecycle tests (Этап 2 follow-up, AUDIT C11):
/// after load / new project / undo / redo the selection must not keep
/// pointing at objects that no longer exist in the current scene, and
/// surviving selections must get a fresh index.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_serializer.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/selection_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

Wall _wall(String id) =>
    Wall(id: id, start: const Point(0, 0), end: const Point(1, 0));

SceneState _scene(List<String> wallIds) =>
    SceneState(walls: wallIds.map(_wall).toList());

void _selectWall(ProviderContainer c, String id, int index) {
  c.read(selectionControllerProvider.notifier).selectOne(
        SelectedObject(id: id, type: SelectionType.wall, index: index),
      );
}

void main() {
  group('selection after load / new project', () {
    late Directory tmp;
    late ProviderContainer container;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_sel_test_');
      container = ProviderContainer();
      addTearDown(container.dispose);
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    test('load() drops selection belonging to the previous scene', () async {
      final service = container.read(projectServiceProvider);
      final scenes = container.read(sceneControllerProvider.notifier);

      scenes.setState(_scene(['w1']));
      final path = '${tmp.path}/proj.gpd';
      await service.save(filePath: path);

      // Different scene, its wall selected.
      scenes.setState(_scene(['other']));
      _selectWall(container, 'other', 0);

      await service.load(path);

      expect(container.read(sceneControllerProvider).walls.single.id, 'w1');
      expect(container.read(selectionControllerProvider).isEmpty, isTrue,
          reason: 'selection from the previous scene must not survive load');
    });

    test('newProject() clears selection', () {
      final service = container.read(projectServiceProvider);
      container
          .read(sceneControllerProvider.notifier)
          .setState(_scene(['w1']));
      _selectWall(container, 'w1', 0);

      service.newProject();

      expect(container.read(selectionControllerProvider).isEmpty, isTrue);
    });
  });

  group('selection after undo / redo', () {
    late ProviderContainer container;
    late SceneController scenes;
    late UndoManager undo;

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
      scenes = container.read(sceneControllerProvider.notifier);
      undo = container.read(undoManagerProvider.notifier);
    });

    test('undo prunes selection of an object that no longer exists', () {
      final one = _scene(['w1']);
      final both = _scene(['w1', 'w2']);
      scenes.setState(one);
      undo.recordAction(one);
      scenes.setState(both);
      _selectWall(container, 'w2', 1);

      undo.undo();

      expect(container.read(sceneControllerProvider).walls.single.id, 'w1');
      expect(container.read(selectionControllerProvider).isEmpty, isTrue);
    });

    test('redo prunes selection of an object that no longer exists', () {
      final one = _scene(['w1']);
      final both = _scene(['w1', 'w2']);
      scenes.setState(both);
      undo.recordAction(one);
      scenes.setState(one);
      undo.undo(); // back to both, redo now holds 'one'
      _selectWall(container, 'w2', 1);

      undo.redo();

      expect(container.read(sceneControllerProvider).walls.single.id, 'w1');
      expect(container.read(selectionControllerProvider).isEmpty, isTrue);
    });

    test('undo refreshes the index of a surviving selection', () {
      final ac = _scene(['wa', 'wc']);
      final abc = _scene(['wa', 'wb', 'wc']);
      scenes.setState(ac);
      undo.recordAction(ac);
      scenes.setState(abc);
      _selectWall(container, 'wc', 2);

      undo.undo();

      final sel = container.read(selectionControllerProvider);
      expect(sel.selected, hasLength(1));
      expect(sel.single!.id, 'wc');
      expect(sel.single!.index, 1,
          reason: 'index must be re-resolved against the restored scene');
    });
  });
}
