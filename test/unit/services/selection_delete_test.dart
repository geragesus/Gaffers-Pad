/// Tests for selection resolution and multi-delete (AUDIT C1/C2):
/// selection indices go stale after deletions/edits, so the id stored in
/// SelectedObject must be authoritative — indices are re-resolved by id,
/// and multi-delete must remove exactly the selected objects even when
/// several adjacent objects of the same type are selected.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/selection_controller.dart';

Wall _wall(String id, double x) =>
    Wall(id: id, start: Point(x, 0), end: Point(x + 1, 0));

Fixture _fixture(String id) => Fixture(
      id: id,
      model: 'M-$id',
      manufacturer: 'Test',
      position: const Point3D(0, 0, 3),
      photometricData: const PhotometricData(
        lumens: 1000,
        beamAngle: 45,
        fieldAngle: 60,
        colorTemperature: 3200,
        cri: 95,
      ),
    );

void main() {
  group('deleteSelectedObjects', () {
    test('adjacent same-type selection deletes exactly those objects', () {
      final scene = SceneState(walls: [
        _wall('w1', 0),
        _wall('w2', 2),
        _wall('w3', 4),
        _wall('w4', 6),
      ]);
      final selected = [
        const SelectedObject(id: 'w2', type: SelectionType.wall, index: 1),
        const SelectedObject(id: 'w3', type: SelectionType.wall, index: 2),
      ];

      final result = deleteSelectedObjects(scene, selected);

      expect(result.walls.map((w) => w.id), ['w1', 'w4']);
    });

    test('stale index still deletes the object with the selected id', () {
      final scene = SceneState(walls: [
        _wall('w1', 0),
        _wall('w2', 2),
        _wall('w3', 4),
      ]);
      // Index 0 is stale/wrong — it points at w1, but the id says w3.
      const selected = [
        SelectedObject(id: 'w3', type: SelectionType.wall, index: 0),
      ];

      final result = deleteSelectedObjects(scene, selected);

      expect(result.walls.map((w) => w.id), ['w1', 'w2']);
    });

    test('selection with a missing id deletes nothing of that type', () {
      final scene = SceneState(walls: [_wall('w1', 0), _wall('w2', 2)]);
      const selected = [
        SelectedObject(id: 'gone', type: SelectionType.wall, index: 0),
      ];

      final result = deleteSelectedObjects(scene, selected);

      expect(result.walls.map((w) => w.id), ['w1', 'w2']);
    });

    test('mixed types: walls and fixtures deleted independently', () {
      final scene = SceneState(
        walls: [_wall('w1', 0), _wall('w2', 2), _wall('w3', 4)],
        fixtures: [_fixture('f1'), _fixture('f2'), _fixture('f3')],
      );
      const selected = [
        SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
        SelectedObject(id: 'w2', type: SelectionType.wall, index: 1),
        SelectedObject(id: 'f2', type: SelectionType.fixture, index: 1),
      ];

      final result = deleteSelectedObjects(scene, selected);

      expect(result.walls.map((w) => w.id), ['w3']);
      expect(result.fixtures.map((f) => f.id), ['f1', 'f3']);
    });
  });

  group('resolveSelection', () {
    test('refreshes a stale index from the id', () {
      final scene = SceneState(walls: [
        _wall('w1', 0),
        _wall('w2', 2),
        _wall('w3', 4),
      ]);
      const selected = [
        SelectedObject(id: 'w3', type: SelectionType.wall, index: 0),
      ];

      final resolved = resolveSelection(scene, selected);

      expect(resolved, hasLength(1));
      expect(resolved.single.index, 2);
      expect(resolved.single.id, 'w3');
    });

    test('drops selections whose id no longer exists', () {
      final scene = SceneState(walls: [_wall('w1', 0)]);
      const selected = [
        SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
        SelectedObject(id: 'gone', type: SelectionType.wall, index: 5),
      ];

      final resolved = resolveSelection(scene, selected);

      expect(resolved.map((s) => s.id), ['w1']);
    });
  });
}
