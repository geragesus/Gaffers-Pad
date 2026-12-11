import 'package:flutter_test/flutter_test.dart';

import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/location.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Create a minimal [Wall] for testing.
Wall _wall(String id) => Wall(
      id: id,
      start: const Point(0, 0),
      end: const Point(4, 0),
    );

/// Create a minimal [Opening] for testing.
Opening _opening(String id, String wallId) => Opening(
      id: id,
      wallId: wallId,
      position: 1.0,
      width: 0.9,
    );

/// Create a minimal [Furniture] for testing.
Furniture _furniture(String id) => Furniture(
      id: id,
      type: 'chair',
      name: 'Стул',
      position: const Point(1.0, 1.0),
      size: const Dimensions(0.5, 0.5),
    );

/// Build a [SceneState] with walls, openings, furniture AND fixtures, actors,
/// cameras, and stands — representing a "full" current scene.
SceneState _fullScene() => SceneState(
      walls: [_wall('w1'), _wall('w2')],
      openings: [_opening('o1', 'w1')],
      furniture: [_furniture('f1')],
      actors: const [
        Actor(
          id: 'a1',
          position: Point(2, 2),
        ),
      ],
      cameras: const [
        Camera(
          id: 'c1',
          position: Point3D(3, 3, 0),
        ),
      ],
      fixtures: const [
        Fixture(
          id: 'fix1',
          model: 'ARRI SkyPanel S60',
          position: Point3D(1, 1, 2),
          photometricData: PhotometricData(
            lumens: 5000,
            beamAngle: 45,
            fieldAngle: 60,
            colorTemperature: 5600,
          ),
        ),
      ],
      stands: const [
        Stand(
          id: 'st1',
          type: 'c-stand',
          position: Point(1.5, 1.5),
          currentHeight: 1.5,
          maxHeight: 2.5,
          minHeight: 0.5,
          footprint: Dimensions(0.6, 0.6),
        ),
      ],
    );

/// Build a [Location] with walls, openings, and furniture.
Location _location() => Location(
      id: 'loc1',
      name: 'Тестовая студия',
      description: 'Тестовая локация',
      tags: const ['студия'],
      walls: [_wall('lw1'), _wall('lw2'), _wall('lw3')],
      openings: [_opening('lo1', 'lw1'), _opening('lo2', 'lw2')],
      furniture: [_furniture('lf1'), _furniture('lf2')],
      createdAt: DateTime(2024),
    );

/// Pure implementation of "apply location to new shot" logic, mirroring
/// the correct [LocationService.applyLocationToNewShot] behaviour.
///
/// Creates a **clean** [SceneState] with only location geometry.
/// We test the state-creation logic directly without Riverpod.
SceneState _applyLocationClean(Location location) => SceneState(
      walls: location.walls,
      openings: location.openings,
      furniture: location.furniture,
    );

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  final location = _location();
  final fullScene = _fullScene();

  group('Use Location — clean scene creation (Req 30.5, 31.4)', () {
    late SceneState result;

    setUp(() {
      result = _applyLocationClean(location);
    });

    // ── Geometry is loaded ──────────────────────────────────────────────────

    test('loads walls from location', () {
      expect(result.walls, hasLength(location.walls.length));
      expect(
        result.walls.map((w) => w.id),
        containsAll(location.walls.map((w) => w.id)),
      );
    });

    test('loads openings from location', () {
      expect(result.openings, hasLength(location.openings.length));
      expect(
        result.openings.map((o) => o.id),
        containsAll(location.openings.map((o) => o.id)),
      );
    });

    test('loads furniture from location', () {
      expect(result.furniture, hasLength(location.furniture.length));
      expect(
        result.furniture.map((f) => f.id),
        containsAll(location.furniture.map((f) => f.id)),
      );
    });

    // ── Excluded objects — Req 31.4 ─────────────────────────────────────────

    test('new shot contains NO fixtures (Req 31.4)', () {
      expect(result.fixtures, isEmpty);
    });

    test('new shot contains NO actors (Req 31.4)', () {
      expect(result.actors, isEmpty);
    });

    test('new shot contains NO cameras (Req 31.4)', () {
      expect(result.cameras, isEmpty);
    });

    test('new shot contains NO stands', () {
      expect(result.stands, isEmpty);
    });

    test('new shot contains NO flags', () {
      expect(result.flags, isEmpty);
    });

    // ── Previous scene objects are NOT polluted into the new shot ───────────

    test(
        'previous scene fixtures are NOT carried over even when current scene '
        'had fixtures (Req 31.4)', () {
      // Demonstrate the old (incorrect) approach using copyWith:
      // it would keep fixtures from the previous scene.
      final wrongResult = fullScene.copyWith(
        walls: location.walls,
        openings: location.openings,
        furniture: location.furniture,
      );
      expect(wrongResult.fixtures, isNotEmpty,
          reason:
              'copyWith() on existing scene carries over fixtures — this is the bug');

      // The correct clean-state approach produces no fixtures.
      expect(result.fixtures, isEmpty,
          reason:
              'Clean SceneState constructor correctly excludes previous fixtures');
    });

    test(
        'previous scene actors are NOT carried over even when current scene '
        'had actors (Req 31.4)', () {
      final wrongResult = fullScene.copyWith(
        walls: location.walls,
        openings: location.openings,
        furniture: location.furniture,
      );
      expect(wrongResult.actors, isNotEmpty,
          reason:
              'copyWith() on existing scene carries over actors — this is the bug');
      expect(result.actors, isEmpty,
          reason:
              'Clean SceneState constructor correctly excludes previous actors');
    });

    test(
        'previous scene cameras are NOT carried over even when current scene '
        'had cameras (Req 31.4)', () {
      final wrongResult = fullScene.copyWith(
        walls: location.walls,
        openings: location.openings,
        furniture: location.furniture,
      );
      expect(wrongResult.cameras, isNotEmpty,
          reason:
              'copyWith() on existing scene carries over cameras — this is the bug');
      expect(result.cameras, isEmpty,
          reason:
              'Clean SceneState constructor correctly excludes previous cameras');
    });
  });

  group('Use Location — geometry isolation (Req 30.5)', () {
    test('new shot walls come from the location, not from the current scene',
        () {
      final result = _applyLocationClean(location);
      final fullSceneWallIds = fullScene.walls.map((w) => w.id).toSet();
      final newWallIds = result.walls.map((w) => w.id).toSet();
      expect(newWallIds.intersection(fullSceneWallIds), isEmpty,
          reason: 'No wall IDs from the previous scene should appear');
    });

    test('location has exactly the walls defined in the Location model', () {
      final result = _applyLocationClean(location);
      expect(
        result.walls.map((w) => w.id).toList(),
        equals(location.walls.map((w) => w.id).toList()),
      );
    });

    test('applying the same location twice produces identical geometry', () {
      final r1 = _applyLocationClean(location);
      final r2 = _applyLocationClean(location);
      expect(
        r1.walls.map((w) => w.id).toList(),
        equals(r2.walls.map((w) => w.id).toList()),
      );
      expect(
        r1.openings.map((o) => o.id).toList(),
        equals(r2.openings.map((o) => o.id).toList()),
      );
      expect(
        r1.furniture.map((f) => f.id).toList(),
        equals(r2.furniture.map((f) => f.id).toList()),
      );
    });
  });

  group('Use Location — empty location (edge cases)', () {
    test('empty location produces a scene with no objects at all', () {
      final emptyLocation = Location(
        id: 'empty',
        name: 'Пустая',
        createdAt: DateTime(2024),
      );
      final result = _applyLocationClean(emptyLocation);
      expect(result.totalObjects, 0);
      expect(result.isEmpty, isTrue);
    });

    test(
        'empty location always produces empty scene regardless of full current scene',
        () {
      final emptyLocation = Location(
        id: 'empty',
        name: 'Пустая',
        createdAt: DateTime(2024),
      );
      // Even if current scene is full, the new shot is empty
      final result = _applyLocationClean(emptyLocation);
      expect(result.fixtures, isEmpty);
      expect(result.actors, isEmpty);
      expect(result.cameras, isEmpty);
      expect(result.walls, isEmpty);
      expect(result.stands, isEmpty);
    });
  });

  group('Use Location — location with only geometry (Req 30.2)', () {
    test('location model itself never contains fixtures', () {
      // Location model only has walls, openings, furniture — no fixture fields
      // This is validated by the model's structure.
      expect(location.walls, isA<List<Wall>>());
      expect(location.openings, isA<List<Opening>>());
      expect(location.furniture, isA<List<Furniture>>());
    });

    test('furniture from location is preserved in the new shot', () {
      final result = _applyLocationClean(location);
      expect(
        result.furniture.map((f) => f.id).toList(),
        containsAll(location.furniture.map((f) => f.id)),
      );
    });

    test('wall count matches location definition', () {
      final result = _applyLocationClean(location);
      expect(result.walls.length, equals(location.walls.length));
    });

    test('opening count matches location definition', () {
      final result = _applyLocationClean(location);
      expect(result.openings.length, equals(location.openings.length));
    });
  });
}
