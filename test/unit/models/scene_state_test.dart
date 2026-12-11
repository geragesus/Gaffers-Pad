/// Unit tests for SceneState model.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/floor.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';

Wall _wall(String id) => Wall(
      id: id,
      start: const Point(0, 0),
      end: const Point(5, 0),
    );

Fixture _fixture(String id) => Fixture(
      id: id,
      model: 'LED',
      position: const Point3D(0, 0, 2),
      power: 1.0,
      photometricData: const PhotometricData(
        lumens: 1000,
        beamAngle: 60,
        fieldAngle: 70,
        colorTemperature: 5600,
      ),
    );

void main() {
  group('SceneState', () {
    test('empty() creates scene with no objects', () {
      final scene = SceneState.empty();
      expect(scene.isEmpty, isTrue);
      expect(scene.totalObjects, 0);
    });

    test('addWall increases wall count', () {
      const scene = SceneState();
      final updated = scene.addWall(_wall('w1'));
      expect(updated.walls.length, 1);
      expect(updated.walls.first.id, 'w1');
    });

    test('removeWallAt removes the correct wall', () {
      final scene =
          const SceneState().addWall(_wall('w1')).addWall(_wall('w2'));
      final removed = scene.removeWallAt(0);
      expect(removed.walls.length, 1);
      expect(removed.walls.first.id, 'w2');
    });

    test('updateWallAt replaces the correct wall', () {
      final scene = const SceneState().addWall(_wall('w1'));
      final updated = scene.updateWallAt(0, _wall('w1-updated'));
      expect(updated.walls.first.id, 'w1-updated');
    });

    test('removeWallAt with out-of-range index returns same scene', () {
      final scene = const SceneState().addWall(_wall('w1'));
      final same = scene.removeWallAt(99);
      expect(same.walls.length, 1);
    });

    test('addFixture increases fixture count', () {
      const scene = SceneState();
      final updated = scene.addFixture(_fixture('f1'));
      expect(updated.fixtures.length, 1);
    });

    test('removeFixtureAt removes correct fixture', () {
      final scene = const SceneState()
          .addFixture(_fixture('f1'))
          .addFixture(_fixture('f2'));
      final removed = scene.removeFixtureAt(0);
      expect(removed.fixtures.length, 1);
      expect(removed.fixtures.first.id, 'f2');
    });

    test('addOpening increases opening count', () {
      const scene = SceneState();
      const opening = Opening(
        id: 'o1',
        wallId: 'w1',
        position: 1.0,
        width: 0.9,
      );
      final updated = scene.addOpening(opening);
      expect(updated.openings.length, 1);
    });

    test('addActor increases actor count', () {
      const scene = SceneState();
      const actor = Actor(id: 'a1', position: const Point(2, 2));
      final updated = scene.addActor(actor);
      expect(updated.actors.length, 1);
    });

    test('addCamera increases camera count', () {
      const scene = SceneState();
      const camera = Camera(id: 'c1', position: const Point3D(0, 0, 1));
      final updated = scene.addCamera(camera);
      expect(updated.cameras.length, 1);
    });

    test('addStand increases stand count', () {
      const scene = SceneState();
      const stand = Stand(
        id: 's1',
        type: 'c-stand',
        position: const Point(0, 0),
        currentHeight: 2.0,
        maxHeight: 3.5,
        minHeight: 0.5,
        footprint: const Dimensions(0.6, 0.6),
      );
      final updated = scene.addStand(stand);
      expect(updated.stands.length, 1);
    });

    test('addFurniture increases furniture count', () {
      const scene = SceneState();
      const furniture = Furniture(
        id: 'fur1',
        type: 'table',
        name: 'Table',
        position: const Point(1, 1),
        size: const Dimensions(1.0, 0.6),
      );
      final updated = scene.addFurniture(furniture);
      expect(updated.furniture.length, 1);
    });

    test('setBackgroundImage sets path and properties', () {
      const scene = SceneState();
      final updated = scene.setBackgroundImage(
        path: '/test/image.jpg',
        scale: 10.0,
        offsetX: 1.0,
        offsetY: 2.0,
        opacity: 0.8,
      );
      expect(updated.backgroundImagePath, '/test/image.jpg');
      expect(updated.backgroundImageScale, closeTo(10.0, 1e-9));
      expect(updated.backgroundImageOpacity, closeTo(0.8, 1e-9));
    });

    test('removeBackgroundImage clears the path', () {
      const scene = SceneState(backgroundImagePath: '/test/img.jpg');
      final updated = scene.removeBackgroundImage();
      expect(updated.backgroundImagePath, isNull);
    });

    test('totalObjects sums all object types', () {
      final scene = const SceneState()
          .addWall(_wall('w1'))
          .addWall(_wall('w2'))
          .addFixture(_fixture('f1'));
      expect(scene.totalObjects, 3);
    });

    test('isEmpty returns false when objects exist', () {
      final scene = const SceneState().addWall(_wall('w1'));
      expect(scene.isEmpty, isFalse);
    });

    test('copyWith preserves unchanged fields', () {
      const scene = SceneState(backgroundImageScale: 5.0);
      final updated = scene.copyWith(backgroundImageOpacity: 0.5);
      expect(updated.backgroundImageScale, closeTo(5.0, 1e-9));
      expect(updated.backgroundImageOpacity, closeTo(0.5, 1e-9));
    });

    test('serialization round-trip preserves all fields', () {
      final scene =
          const SceneState().addWall(_wall('w1')).addFixture(_fixture('f1'));
      final restored = SceneState.fromJson(scene.toJson());
      expect(restored.walls.length, 1);
      expect(restored.fixtures.length, 1);
      expect(restored.walls.first.id, 'w1');
      expect(restored.fixtures.first.id, 'f1');
    });
  });

  group('SceneState floor filtering', () {
    test('visibleWalls with active floor returns filtered list', () {
      const floorA = 'floor-a';
      const scene = SceneState(
        walls: [
          Wall(
              id: 'w-a',
              start: const Point(0, 0),
              end: const Point(5, 0),
              floorId: floorA),
          Wall(
              id: 'w-b',
              start: const Point(0, 0),
              end: const Point(5, 0),
              floorId: 'floor-b'),
          Wall(
              id: 'w-global', start: const Point(0, 0), end: const Point(5, 0)),
        ],
        floors: [const Floor(id: floorA, name: 'A')],
        activeFloorId: floorA,
      );

      final visible = scene.visibleWalls();
      final ids = visible.map((w) => w.id).toList();
      expect(ids, containsAll(['w-a', 'w-global']));
      expect(ids, isNot(contains('w-b')));
    });

    test('addFloor increases floor list', () {
      const scene = SceneState();
      final updated = scene.addFloor(const Floor(id: 'f1', name: 'Ground'));
      expect(updated.floors.length, 1);
    });

    test('setActiveFloor updates activeFloorId', () {
      const scene = SceneState();
      final updated = scene
          .addFloor(const Floor(id: 'f1', name: 'Ground'))
          .setActiveFloor('f1');
      expect(updated.activeFloorId, 'f1');
    });

    test('setActiveFloor(null) clears active floor', () {
      const scene = SceneState(activeFloorId: 'f1');
      final updated = scene.setActiveFloor(null);
      expect(updated.activeFloorId, isNull);
    });
  });
}
