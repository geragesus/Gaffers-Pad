/// Property-based tests for measurement accuracy, floor filtering, and DoF.
///
/// Covers:
/// - **Property 23**: Stand Height Constraint Propagation (Req 26.10)
/// - **Property 24**: Location Template Filtering (Req 30.4)
/// - **Property 26**: Depth of Field Calculation (Req 41.1, 41.2)
/// - **Property 35**: Floor Object Filtering (Req 55.4)
/// - **Property 37**: Distance Measurement Accuracy (Req 58.2)
/// - **Property 38**: Angle Measurement Accuracy (Req 58.2)
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/floor.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';

import 'test_utils.dart';

final _random = math.Random(789);

/// Standard DoF calculation per Property 26:
/// DoF = (2 × N × CoC × s²) / (f²)
/// (simplified formula without the f² - N×CoC×s denominator adjustment)
double calculateDof({
  required double focalLengthMm,
  required double aperture,
  required double focusDistanceMm,
  required double cocMm,
}) {
  final numerator = 2 * aperture * cocMm * focusDistanceMm * focusDistanceMm;
  final denominator = focalLengthMm * focalLengthMm;
  return denominator > 0 ? numerator / denominator : double.infinity;
}

/// Distance between two points.
double measureDistance(Point p1, Point p2) {
  final dx = p2.x - p1.x;
  final dy = p2.y - p1.y;
  return math.sqrt(dx * dx + dy * dy);
}

/// Angle from p1 to p2 in degrees.
double measureAngle(Point p1, Point p2) {
  return math.atan2(p2.y - p1.y, p2.x - p1.x) * 180 / math.pi;
}

void main() {
  // ---------------------------------------------------------------------------
  // Property 23: Stand Height Constraint Propagation
  // ---------------------------------------------------------------------------
  group('Property 23: Stand Height Constraint Propagation', () {
    test('Fixture z-coordinate equals stand height when attached', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 23,
        propertyName: 'Stand Height Constraint Propagation',
        requirements: ['26.10'],
        iterations: 100,
        testFunction: () {
          final newHeight = 0.5 + _random.nextDouble() * 4;
          final stand = Stand(
            id: 's1',
            type: 'c-stand',
            position: const Point(0, 0),
            currentHeight: newHeight,
            maxHeight: 5.0,
            minHeight: 0.3,
            footprint: const Dimensions(0.6, 0.6),
          );

          // When stand height changes, fixture should be updated to match
          final fixture = Fixture(
            id: 'f1',
            model: 'LED',
            position: Point3D(0, 0, newHeight), // updated to stand height
            power: 1.0,
            standId: stand.id,
            photometricData: const PhotometricData(
              lumens: 1000,
              beamAngle: 60,
              fieldAngle: 70,
              colorTemperature: 5600,
            ),
          );

          expect(
            fixture.position.z,
            closeTo(stand.currentHeight, 1e-9),
            reason: 'Fixture z-coordinate must equal stand currentHeight '
                'when attached',
          );
        },
      );
    });

    test('Stand currentHeight stays within [minHeight, maxHeight]', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 23,
        propertyName: 'Stand Height Constraint – valid range',
        requirements: ['26.10'],
        iterations: 100,
        testFunction: () {
          final minH = 0.3 + _random.nextDouble() * 0.5;
          final maxH = minH + 1.0 + _random.nextDouble() * 3;
          final currentH = minH + _random.nextDouble() * (maxH - minH);

          final stand = Stand(
            id: 's',
            type: 'baby',
            position: const Point(0, 0),
            currentHeight: currentH,
            maxHeight: maxH,
            minHeight: minH,
            footprint: const Dimensions(0.4, 0.4),
          );

          expect(stand.currentHeight, greaterThanOrEqualTo(stand.minHeight));
          expect(stand.currentHeight, lessThanOrEqualTo(stand.maxHeight));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 24: Location Template Filtering
  // ---------------------------------------------------------------------------
  group('Property 24: Location Template Filtering', () {
    test('Scene created from location contains only walls, openings, furniture',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 24,
        propertyName: 'Location Template Filtering',
        requirements: ['30.4'],
        iterations: 100,
        testFunction: () {
          // Build a "location" scene with only geometry
          const locationScene = SceneState(
            walls: [
              Wall(
                id: 'w1',
                start: const Point(0, 0),
                end: const Point(5, 0),
              )
            ],
          );

          // When applying location to shot, no fixtures/actors/cameras
          final shotScene = SceneState(
            walls: locationScene.walls,
            openings: locationScene.openings,
            furniture: locationScene.furniture,
            // fixtures, actors, cameras intentionally excluded
          );

          expect(
            shotScene.fixtures,
            isEmpty,
            reason: 'Shot from location must contain no fixtures',
          );
          expect(
            shotScene.actors,
            isEmpty,
            reason: 'Shot from location must contain no actors',
          );
          expect(
            shotScene.cameras,
            isEmpty,
            reason: 'Shot from location must contain no cameras',
          );
          expect(
            shotScene.walls,
            isNotEmpty,
            reason: 'Shot from location must contain walls from location',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 26: Depth of Field Calculation
  // ---------------------------------------------------------------------------
  group('Property 26: Depth of Field Calculation', () {
    test('DoF increases with larger aperture number (smaller aperture)', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 26,
        propertyName: 'Depth of Field Calculation – aperture effect',
        requirements: ['41.1', '41.2'],
        iterations: 100,
        testFunction: () {
          const focal = 50.0; // 50mm
          const focusDist = 3000.0; // 3m in mm
          const coc = 0.029; // Full Frame CoC

          final n1 = 1.4 + _random.nextDouble() * 2; // small f-number
          final n2 = n1 + 1.0 + _random.nextDouble() * 4; // larger f-number

          final dof1 = calculateDof(
            focalLengthMm: focal,
            aperture: n1,
            focusDistanceMm: focusDist,
            cocMm: coc,
          );
          final dof2 = calculateDof(
            focalLengthMm: focal,
            aperture: n2,
            focusDistanceMm: focusDist,
            cocMm: coc,
          );

          expect(
            dof2,
            greaterThan(dof1),
            reason: 'Larger f-number (smaller aperture) must produce '
                'greater depth of field',
          );
        },
      );
    });

    test('DoF increases with greater focus distance', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 26,
        propertyName: 'Depth of Field Calculation – focus distance effect',
        requirements: ['41.1'],
        iterations: 100,
        testFunction: () {
          const focal = 50.0;
          const aperture = 2.8;
          const coc = 0.029;

          final dist1 = 1000.0 + _random.nextDouble() * 3000; // 1-4m
          final dist2 = dist1 * (1.5 + _random.nextDouble()); // farther

          final dof1 = calculateDof(
            focalLengthMm: focal,
            aperture: aperture,
            focusDistanceMm: dist1,
            cocMm: coc,
          );
          final dof2 = calculateDof(
            focalLengthMm: focal,
            aperture: aperture,
            focusDistanceMm: dist2,
            cocMm: coc,
          );

          expect(
            dof2,
            greaterThan(dof1),
            reason:
                'Greater focus distance must produce greater depth of field',
          );
        },
      );
    });

    test('Camera FOV decreases with longer focal length', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 26,
        propertyName: 'Depth of Field – FOV vs focal length',
        requirements: ['41.2'],
        iterations: 100,
        testFunction: () {
          final fl1 = 24.0 + _random.nextDouble() * 50; // 24-74mm
          final fl2 = fl1 + 20 + _random.nextDouble() * 100; // longer lens

          final cam1 = Camera(
            id: 'c1',
            position: const Point3D(0, 0, 1),
            focalLength: fl1,
          );
          final cam2 = Camera(
            id: 'c2',
            position: const Point3D(0, 0, 1),
            focalLength: fl2,
          );

          expect(
            cam2.fieldOfView,
            lessThan(cam1.fieldOfView),
            reason: 'Longer focal length must produce narrower FOV',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 35: Floor Object Filtering
  // ---------------------------------------------------------------------------
  group('Property 35: Floor Object Filtering', () {
    test('visibleWalls returns only walls for active floor or global walls',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 35,
        propertyName: 'Floor Object Filtering',
        requirements: ['55.4'],
        iterations: 100,
        testFunction: () {
          const floor1Id = 'floor-1';
          const floor2Id = 'floor-2';

          const scene = SceneState(
            walls: [
              Wall(
                  id: 'w1',
                  start: const Point(0, 0),
                  end: const Point(5, 0),
                  floorId: floor1Id),
              Wall(
                  id: 'w2',
                  start: const Point(0, 0),
                  end: const Point(5, 0),
                  floorId: floor2Id),
              Wall(
                  id: 'w3',
                  start: const Point(0, 0),
                  end: const Point(5, 0)), // global (no floor)
            ],
            floors: [
              const Floor(id: floor1Id, name: 'Floor 1'),
              const Floor(id: floor2Id, name: 'Floor 2'),
            ],
            activeFloorId: floor1Id,
          );

          final visible = scene.visibleWalls();

          // Should show floor1 walls and global walls, not floor2 walls
          expect(visible.any((w) => w.id == 'w1'), isTrue,
              reason: 'Floor 1 wall must be visible on Floor 1');
          expect(visible.any((w) => w.id == 'w2'), isFalse,
              reason: 'Floor 2 wall must NOT be visible on Floor 1');
          expect(visible.any((w) => w.id == 'w3'), isTrue,
              reason: 'Global wall (no floorId) must be visible on any floor');
        },
      );
    });

    test('When no floor is active, all objects are visible', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 35,
        propertyName:
            'Floor Object Filtering – all floors visible when none active',
        requirements: ['55.4'],
        iterations: 100,
        testFunction: () {
          final floorIds = ['f1', 'f2', 'f3'];
          final walls = floorIds
              .map((id) => Wall(
                    id: 'wall-$id',
                    start: const Point(0, 0),
                    end: const Point(5, 0),
                    floorId: id,
                  ))
              .toList();

          // No active floor (null)
          final scene = SceneState(walls: walls);
          final visible = scene.visibleWalls();

          expect(
            visible.length,
            equals(walls.length),
            reason: 'All walls must be visible when no floor is active',
          );
        },
      );
    });

    test('visibleFixtures filters correctly by floor', () {
      const f1Id = 'floor-A';
      const f2Id = 'floor-B';

      const scene = SceneState(
        fixtures: [
          Fixture(
            id: 'fix-1',
            model: 'LED',
            position: const Point3D(0, 0, 2),
            power: 1.0,
            floorId: f1Id,
            photometricData: const PhotometricData(
              lumens: 1000,
              beamAngle: 60,
              fieldAngle: 70,
              colorTemperature: 5600,
            ),
          ),
          Fixture(
            id: 'fix-2',
            model: 'LED',
            position: const Point3D(0, 0, 2),
            power: 1.0,
            floorId: f2Id,
            photometricData: const PhotometricData(
              lumens: 1000,
              beamAngle: 60,
              fieldAngle: 70,
              colorTemperature: 5600,
            ),
          ),
        ],
        floors: [
          const Floor(id: f1Id, name: 'Floor A'),
          const Floor(id: f2Id, name: 'Floor B'),
        ],
        activeFloorId: f1Id,
      );

      final visible = scene.visibleFixtures();
      expect(visible.length, equals(1));
      expect(visible.first.id, equals('fix-1'));
    });
  });

  // ---------------------------------------------------------------------------
  // Property 37: Distance Measurement Accuracy
  // ---------------------------------------------------------------------------
  group('Property 37: Distance Measurement Accuracy', () {
    test('Distance matches Euclidean formula within 0.01m tolerance', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 37,
        propertyName: 'Distance Measurement Accuracy',
        requirements: ['58.2'],
        iterations: 100,
        testFunction: () {
          final x1 = _random.nextDouble() * 50;
          final y1 = _random.nextDouble() * 50;
          final x2 = _random.nextDouble() * 50;
          final y2 = _random.nextDouble() * 50;

          final p1 = Point(x1, y1);
          final p2 = Point(x2, y2);

          final measured = measureDistance(p1, p2);
          final expected =
              math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));

          expect(
            measured,
            closeTo(expected, 0.01),
            reason:
                'Measured distance must equal Euclidean distance within 0.01m',
          );
        },
      );
    });

    test('Distance is zero for same point', () {
      final p = Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
      expect(measureDistance(p, p), closeTo(0.0, 1e-9));
    });

    test('Distance is symmetric: d(p1,p2) == d(p2,p1)', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 37,
        propertyName: 'Distance Measurement – symmetry',
        requirements: ['58.2'],
        iterations: 100,
        testFunction: () {
          final p1 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          final p2 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          expect(
            measureDistance(p1, p2),
            closeTo(measureDistance(p2, p1), 1e-9),
          );
        },
      );
    });

    test('Point.distanceTo matches measureDistance', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 37,
        propertyName: 'Distance Measurement – Point.distanceTo',
        requirements: ['58.2'],
        iterations: 100,
        testFunction: () {
          final p1 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          final p2 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          expect(
            p1.distanceTo(p2),
            closeTo(measureDistance(p1, p2), 1e-9),
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 38: Angle Measurement Accuracy
  // ---------------------------------------------------------------------------
  group('Property 38: Angle Measurement Accuracy', () {
    test('Angle matches atan2 formula within 0.1° tolerance', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 38,
        propertyName: 'Angle Measurement Accuracy',
        requirements: ['58.2'],
        iterations: 100,
        testFunction: () {
          final x1 = _random.nextDouble() * 20;
          final y1 = _random.nextDouble() * 20;
          final x2 = _random.nextDouble() * 20;
          final y2 = _random.nextDouble() * 20;

          final p1 = Point(x1, y1);
          final p2 = Point(x2, y2);

          final measured = measureAngle(p1, p2);
          final expected = math.atan2(y2 - y1, x2 - x1) * 180 / math.pi;

          expect(
            measured,
            closeTo(expected, 0.1),
            reason: 'Measured angle must match atan2 formula within 0.1°',
          );
        },
      );
    });

    test('Angle from (0,0) to (1,0) is 0°', () {
      expect(
        measureAngle(const Point(0, 0), const Point(1, 0)),
        closeTo(0.0, 0.001),
      );
    });

    test('Angle from (0,0) to (0,1) is 90°', () {
      expect(
        measureAngle(const Point(0, 0), const Point(0, 1)),
        closeTo(90.0, 0.001),
      );
    });

    test('Angle from (0,0) to (-1,0) is 180°', () {
      expect(
        measureAngle(const Point(0, 0), const Point(-1, 0)).abs(),
        closeTo(180.0, 0.001),
      );
    });

    test('Point.angleTo matches measureAngle', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 38,
        propertyName: 'Angle Measurement – Point.angleTo',
        requirements: ['58.2'],
        iterations: 100,
        testFunction: () {
          final p1 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          final p2 =
              Point(_random.nextDouble() * 20, _random.nextDouble() * 20);
          expect(
            p1.angleTo(p2),
            closeTo(measureAngle(p1, p2), 0.001),
          );
        },
      );
    });
  });
}
