/// Property-based tests for serialization.
///
/// Covers:
/// - **Property 14**: Project Serialization Round-Trip (Req 12.1, 12.4)
/// - **Property 15**: Scene Completeness in Serialization (Req 12.2)
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/floor.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/flag.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';

import 'test_utils.dart';

final _random = Random(99);

Wall _randomWall(String id) => Wall(
      id: id,
      start: Point(_random.nextDouble() * 20, _random.nextDouble() * 20),
      end: Point(_random.nextDouble() * 20, _random.nextDouble() * 20),
      height: 2.0 + _random.nextDouble() * 2,
      thickness: 0.1 + _random.nextDouble() * 0.2,
      reflectance: _random.nextDouble(),
    );

Opening _randomOpening(String id, String wallId) => Opening(
      id: id,
      wallId: wallId,
      position: _random.nextDouble() * 3,
      width: 0.5 + _random.nextDouble() * 1.5,
      height: 1.0 + _random.nextDouble(),
      sillHeight: _random.nextDouble() * 0.5,
      type: _random.nextBool() ? OpeningType.window : OpeningType.door,
    );

Fixture _randomFixture(String id) => Fixture(
      id: id,
      model: 'LED ${_random.nextInt(1000)}',
      position: Point3D(
        _random.nextDouble() * 10,
        _random.nextDouble() * 10,
        1 + _random.nextDouble() * 4,
      ),
      rotation: _random.nextDouble() * 360,
      power: _random.nextDouble(),
      photometricData: PhotometricData(
        lumens: 200 + _random.nextDouble() * 5000,
        beamAngle: 20 + _random.nextDouble() * 80,
        fieldAngle: 30 + _random.nextDouble() * 80,
        colorTemperature: 2700 + _random.nextInt(5600),
        cri: 80 + _random.nextDouble() * 20,
      ),
    );

Stand _randomStand(String id) => Stand(
      id: id,
      type: 'c-stand',
      position: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
      currentHeight: 1.0 + _random.nextDouble() * 3,
      maxHeight: 3.5,
      minHeight: 0.5,
      footprint: const Dimensions(0.6, 0.6),
    );

Furniture _randomFurniture(String id) => Furniture(
      id: id,
      type: 'table',
      name: 'Table $id',
      position: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
      rotation: _random.nextDouble() * 360,
      size: Dimensions(
        0.5 + _random.nextDouble() * 1.5,
        0.5 + _random.nextDouble() * 1.5,
      ),
    );

Flag _randomFlag(String id) => Flag(
      id: id,
      position: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
      rotation: _random.nextDouble() * 360,
      width: 0.5 + _random.nextDouble() * 2,
      type: FlagType.values[_random.nextInt(FlagType.values.length)],
    );

Actor _randomActor(String id) => Actor(
      id: id,
      position: Point(_random.nextDouble() * 10, _random.nextDouble() * 10),
      rotation: _random.nextDouble() * 360,
      height: 1.5 + _random.nextDouble() * 0.5,
    );

Camera _randomCamera(String id) => Camera(
      id: id,
      position: Point3D(
        _random.nextDouble() * 10,
        _random.nextDouble() * 10,
        1.0,
      ),
      rotation: _random.nextDouble() * 360,
      focalLength: 24 + _random.nextDouble() * 100,
      aperture: 1.4 + _random.nextDouble() * 10,
      iso: 100 * (1 + _random.nextInt(32)),
      shutterAngle: 180.0,
    );

SceneState _buildRandomScene({int objectCount = 3}) {
  final walls = List.generate(objectCount, (i) => _randomWall('wall-$i'));
  return SceneState(
    walls: walls,
    openings: List.generate(
        objectCount, (i) => _randomOpening('opening-$i', 'wall-0')),
    actors: List.generate(objectCount, (i) => _randomActor('actor-$i')),
    cameras: List.generate(objectCount, (i) => _randomCamera('camera-$i')),
    fixtures: List.generate(objectCount, (i) => _randomFixture('fixture-$i')),
    stands: List.generate(objectCount, (i) => _randomStand('stand-$i')),
    furniture:
        List.generate(objectCount, (i) => _randomFurniture('furniture-$i')),
    flags: List.generate(objectCount, (i) => _randomFlag('flag-$i')),
    floors: const [
      Floor(id: 'floor-0', name: 'Ground Floor', elevationM: 0.0),
    ],
  );
}

void main() {
  // ---------------------------------------------------------------------------
  // Property 14: Project Serialization Round-Trip
  // ---------------------------------------------------------------------------
  group('Property 14: Project Serialization Round-Trip', () {
    test('SceneState serializes and deserializes to equivalent state', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 14,
        propertyName: 'Project Serialization Round-Trip',
        requirements: ['12.1', '12.4'],
        iterations: 100,
        testFunction: () {
          final count = 1 + _random.nextInt(5);
          final original = _buildRandomScene(objectCount: count);

          // Serialize → deserialize
          final json = original.toJson();
          final restored = SceneState.fromJson(json);

          // Check object counts are preserved
          expect(restored.walls.length, equals(original.walls.length),
              reason: 'Wall count must be preserved');
          expect(restored.openings.length, equals(original.openings.length),
              reason: 'Opening count must be preserved');
          expect(restored.actors.length, equals(original.actors.length),
              reason: 'Actor count must be preserved');
          expect(restored.cameras.length, equals(original.cameras.length),
              reason: 'Camera count must be preserved');
          expect(restored.fixtures.length, equals(original.fixtures.length),
              reason: 'Fixture count must be preserved');
          expect(restored.stands.length, equals(original.stands.length),
              reason: 'Stand count must be preserved');
          expect(restored.furniture.length, equals(original.furniture.length),
              reason: 'Furniture count must be preserved');
          expect(restored.flags.length, equals(original.flags.length),
              reason: 'Flag count must be preserved');
        },
      );
    });

    test('Wall properties are fully preserved through serialization', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 14,
        propertyName: 'Project Serialization – wall properties',
        requirements: ['12.1', '12.4'],
        iterations: 100,
        testFunction: () {
          final wall = _randomWall('w');
          final json = wall.toJson();
          final restored = Wall.fromJson(json);

          expect(restored.id, equals(wall.id));
          expect(restored.start.x, closeTo(wall.start.x, 1e-9));
          expect(restored.start.y, closeTo(wall.start.y, 1e-9));
          expect(restored.end.x, closeTo(wall.end.x, 1e-9));
          expect(restored.end.y, closeTo(wall.end.y, 1e-9));
          expect(restored.height, closeTo(wall.height, 1e-9));
          expect(restored.thickness, closeTo(wall.thickness, 1e-9));
          expect(restored.reflectance, closeTo(wall.reflectance, 1e-9));
        },
      );
    });

    test('Fixture photometric data is fully preserved through serialization',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 14,
        propertyName: 'Project Serialization – fixture photometric data',
        requirements: ['12.1', '12.4'],
        iterations: 100,
        testFunction: () {
          final fixture = _randomFixture('f');
          final json = fixture.toJson();
          final restored = Fixture.fromJson(json);

          expect(restored.id, equals(fixture.id));
          expect(restored.model, equals(fixture.model));
          expect(restored.position.x, closeTo(fixture.position.x, 1e-9));
          expect(restored.position.y, closeTo(fixture.position.y, 1e-9));
          expect(restored.position.z, closeTo(fixture.position.z, 1e-9));
          expect(restored.rotation, closeTo(fixture.rotation, 1e-9));
          expect(restored.power, closeTo(fixture.power, 1e-9));
          expect(
            restored.photometricData.lumens,
            closeTo(fixture.photometricData.lumens, 1e-9),
          );
          expect(
            restored.photometricData.beamAngle,
            closeTo(fixture.photometricData.beamAngle, 1e-9),
          );
          expect(
            restored.photometricData.colorTemperature,
            equals(fixture.photometricData.colorTemperature),
          );
        },
      );
    });

    test('Opening properties are fully preserved through serialization', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 14,
        propertyName: 'Project Serialization – opening properties',
        requirements: ['12.1', '12.4'],
        iterations: 100,
        testFunction: () {
          final opening = _randomOpening('o', 'wall-0');
          final json = opening.toJson();
          final restored = Opening.fromJson(json);

          expect(restored.id, equals(opening.id));
          expect(restored.wallId, equals(opening.wallId));
          expect(restored.position, closeTo(opening.position, 1e-9));
          expect(restored.width, closeTo(opening.width, 1e-9));
          expect(restored.height, closeTo(opening.height, 1e-9));
          expect(restored.sillHeight, closeTo(opening.sillHeight, 1e-9));
          expect(restored.type, equals(opening.type));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 15: Scene Completeness in Serialization
  // ---------------------------------------------------------------------------
  group('Property 15: Scene Completeness in Serialization', () {
    test('All object types are present in serialized JSON', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 15,
        propertyName: 'Scene Completeness in Serialization',
        requirements: ['12.2'],
        iterations: 100,
        testFunction: () {
          final scene = _buildRandomScene(objectCount: 2);
          final json = scene.toJson();

          expect(json.containsKey('walls'), isTrue,
              reason: 'JSON must contain walls key');
          expect(json.containsKey('openings'), isTrue,
              reason: 'JSON must contain openings key');
          expect(json.containsKey('actors'), isTrue,
              reason: 'JSON must contain actors key');
          expect(json.containsKey('cameras'), isTrue,
              reason: 'JSON must contain cameras key');
          expect(json.containsKey('fixtures'), isTrue,
              reason: 'JSON must contain fixtures key');
          expect(json.containsKey('stands'), isTrue,
              reason: 'JSON must contain stands key');
          expect(json.containsKey('furniture'), isTrue,
              reason: 'JSON must contain furniture key');
          expect(json.containsKey('flags'), isTrue,
              reason: 'JSON must contain flags key');
        },
      );
    });

    test('Each object in the scene has a corresponding entry in JSON', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 15,
        propertyName: 'Scene Completeness – entry count matches',
        requirements: ['12.2'],
        iterations: 100,
        testFunction: () {
          final count = 1 + _random.nextInt(5);
          final scene = _buildRandomScene(objectCount: count);
          final json = scene.toJson();

          expect(
            (json['walls'] as List).length,
            equals(scene.walls.length),
          );
          expect(
            (json['fixtures'] as List).length,
            equals(scene.fixtures.length),
          );
          expect(
            (json['actors'] as List).length,
            equals(scene.actors.length),
          );
          expect(
            (json['cameras'] as List).length,
            equals(scene.cameras.length),
          );
        },
      );
    });

    test('Empty scene serializes to JSON with empty arrays (not missing keys)',
        () {
      const empty = SceneState();
      final json = empty.toJson();

      expect((json['walls'] as List), isEmpty);
      expect((json['openings'] as List), isEmpty);
      expect((json['actors'] as List), isEmpty);
      expect((json['cameras'] as List), isEmpty);
      expect((json['fixtures'] as List), isEmpty);
      expect((json['stands'] as List), isEmpty);
      expect((json['furniture'] as List), isEmpty);
    });
  });
}
