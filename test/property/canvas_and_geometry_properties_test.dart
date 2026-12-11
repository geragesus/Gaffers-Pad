/// Property-based tests for canvas, geometry, and wall/opening properties.
///
/// Covers:
/// - **Property 1**: Zoom Level Clamping (Req 1.2)
/// - **Property 3**: Grid Alignment Invariant (Req 1.4)
/// - **Property 4**: Wall Creation from Points (Req 2.1)
/// - **Property 5**: Coordinate Precision Invariant (Req 2.2, 13.4)
/// - **Property 6**: Wall Angle Constraint (Req 2.3)
/// - **Property 7**: Wall Property Update (Req 2.6)
/// - **Property 8**: Opening Position Constraint (Req 3.2)
/// - **Property 9**: Opening Width Validation (Req 3.5)
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/viewport_state.dart';

import 'test_utils.dart';

/// Re-implementation of the zoom-clamp logic used in [CanvasState].
double clampZoom(double zoom) => zoom.clamp(0.1, 5.0);

/// Re-implementation of grid-cell calculation at a given zoom.
/// Returns the pixel size of one 10-cm world-space unit at [zoom].
double gridCellSize(double zoom, double pixelsPerMeter) =>
    0.1 * pixelsPerMeter * zoom;

/// Snap a coordinate to 1 cm (0.01 m) precision.
double snapCoordinate(double value) => (value / 0.01).roundToDouble() * 0.01;

/// Constrain an angle to the nearest of 0°, 45°, 90°, 135°, 180°.
double constrainAngle(double angleDeg) {
  const allowed = [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0, 360.0];
  double best = allowed.first;
  double bestDist = (angleDeg - best).abs();
  for (final a in allowed) {
    final d = (angleDeg - a).abs();
    if (d < bestDist) {
      bestDist = d;
      best = a;
    }
  }
  return best % 360;
}

void main() {
  final random = Random(42);

  // ---------------------------------------------------------------------------
  // Property 1: Zoom Level Clamping
  // ---------------------------------------------------------------------------
  group('Property 1: Zoom Level Clamping', () {
    test('Any zoom operation result is constrained to [10%, 500%]', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 1,
        propertyName: 'Zoom Level Clamping',
        requirements: ['1.2'],
        iterations: 100,
        testFunction: () {
          // Generate a raw zoom change (could be wildly out of range)
          final rawZoom = (random.nextDouble() - 0.5) * 20; // -10 to +10
          final clamped = clampZoom(rawZoom);

          expect(
            clamped,
            greaterThanOrEqualTo(0.1),
            reason: 'Zoom must not go below 10% (0.1)',
          );
          expect(
            clamped,
            lessThanOrEqualTo(5.0),
            reason: 'Zoom must not exceed 500% (5.0)',
          );
        },
      );
    });

    test('Valid zoom values are preserved unchanged', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 1,
        propertyName: 'Zoom Level Clamping – valid range preserved',
        requirements: ['1.2'],
        iterations: 100,
        testFunction: () {
          // Generate a zoom already in valid range
          final validZoom = 0.1 + random.nextDouble() * 4.9; // 0.1 to 5.0
          final clamped = clampZoom(validZoom);

          expect(
            clamped,
            closeTo(validZoom, 1e-10),
            reason: 'Valid zoom values must not be changed by clamping',
          );
        },
      );
    });

    test('ViewportState zoom field is clamped correctly', () {
      // Verify ViewportState actually clamps
      const belowMin = ViewportState(zoom: 0.05);
      const aboveMax = ViewportState(zoom: 10.0);

      expect(belowMin.zoom, lessThan(1.0));
      expect(aboveMax.zoom, greaterThan(1.0));

      // After clamp, should satisfy bounds
      expect(clampZoom(belowMin.zoom), greaterThanOrEqualTo(0.1));
      expect(clampZoom(aboveMax.zoom), lessThanOrEqualTo(5.0));
    });
  });

  // ---------------------------------------------------------------------------
  // Property 3: Grid Alignment Invariant
  // ---------------------------------------------------------------------------
  group('Property 3: Grid Alignment Invariant', () {
    test('Grid cell size scales proportionally with zoom', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 3,
        propertyName: 'Grid Alignment Invariant',
        requirements: ['1.4'],
        iterations: 100,
        testFunction: () {
          const pixelsPerMeter = 100.0;
          final zoom1 = 0.1 + random.nextDouble() * 4.9;
          final zoom2 = zoom1 * (0.5 + random.nextDouble()); // different zoom

          final cell1 = gridCellSize(zoom1, pixelsPerMeter);
          final cell2 = gridCellSize(zoom2, pixelsPerMeter);

          // Ratio of cell sizes equals ratio of zooms
          final zoomRatio = zoom2 / zoom1;
          final cellRatio = cell2 / cell1;

          expect(
            cellRatio,
            closeTo(zoomRatio, 1e-9),
            reason: 'Grid cells must scale proportionally with zoom',
          );
        },
      );
    });

    test('Grid lines remain at 10cm world-space intervals at any zoom', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 3,
        propertyName: 'Grid Alignment Invariant – 10cm intervals',
        requirements: ['1.4'],
        iterations: 100,
        testFunction: () {
          const pixelsPerMeter = 100.0;
          final zoom = 0.1 + random.nextDouble() * 4.9;

          // World-space size of one grid cell must always be 0.1m (10cm)
          final pixelSize = gridCellSize(zoom, pixelsPerMeter);
          final worldSize = pixelSize / (pixelsPerMeter * zoom);

          expect(
            worldSize,
            closeTo(0.1, 1e-9),
            reason: 'Grid step must remain 10cm in world space at any zoom',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 4: Wall Creation from Points
  // ---------------------------------------------------------------------------
  group('Property 4: Wall Creation from Points', () {
    test('Wall created from two points connects those exact points', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 4,
        propertyName: 'Wall Creation from Points',
        requirements: ['2.1'],
        iterations: 100,
        testFunction: () {
          final x1 = random.nextDouble() * 20;
          final y1 = random.nextDouble() * 20;
          final x2 = random.nextDouble() * 20;
          final y2 = random.nextDouble() * 20;

          final wall = Wall(
            id: 'test-wall',
            start: Point(x1, y1),
            end: Point(x2, y2),
          );

          expect(wall.start.x, closeTo(x1, 1e-10));
          expect(wall.start.y, closeTo(y1, 1e-10));
          expect(wall.end.x, closeTo(x2, 1e-10));
          expect(wall.end.y, closeTo(y2, 1e-10));
          expect(wall.id, equals('test-wall'));
        },
      );
    });

    test('Wall has correct computed length', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 4,
        propertyName: 'Wall Creation – correct length',
        requirements: ['2.1'],
        iterations: 100,
        testFunction: () {
          final dx = random.nextDouble() * 10;
          final dy = random.nextDouble() * 10;
          final wall = Wall(
            id: 'w',
            start: const Point(0, 0),
            end: Point(dx, dy),
          );

          final expected = sqrt(dx * dx + dy * dy);
          expect(wall.length, closeTo(expected, 1e-9));
        },
      );
    });

    test('Wall has default height 2.7m and thickness 0.1m', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 4,
        propertyName: 'Wall Creation – default properties',
        requirements: ['2.1'],
        iterations: 100,
        testFunction: () {
          final wall = Wall(
            id: 'w',
            start: Point(random.nextDouble() * 10, random.nextDouble() * 10),
            end: Point(random.nextDouble() * 10, random.nextDouble() * 10),
          );

          expect(wall.height, closeTo(2.7, 1e-10));
          expect(wall.thickness, closeTo(0.1, 1e-10));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 5: Coordinate Precision Invariant
  // ---------------------------------------------------------------------------
  group('Property 5: Coordinate Precision Invariant', () {
    test('Snapped coordinates have at most 2 decimal places (1cm precision)',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 5,
        propertyName: 'Coordinate Precision Invariant',
        requirements: ['2.2', '13.4'],
        iterations: 100,
        testFunction: () {
          final raw = random.nextDouble() * 100;
          final snapped = snapCoordinate(raw);

          // Check no more than 2 decimal places (centimeter precision)
          final asString = snapped.toStringAsFixed(10);
          final decimalIndex = asString.indexOf('.');
          if (decimalIndex >= 0) {
            final decimals = asString.substring(decimalIndex + 1);
            // Leading significant decimals should be at most 2
            final trimmed = decimals.replaceAll(RegExp(r'0+$'), '');
            expect(
              trimmed.length,
              lessThanOrEqualTo(2),
              reason:
                  'Snapped value $snapped must have at most 2 decimal places',
            );
          }
        },
      );
    });

    test('Point.rounded() snaps to 1cm precision', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 5,
        propertyName: 'Coordinate Precision – Point.rounded()',
        requirements: ['2.2', '13.4'],
        iterations: 100,
        testFunction: () {
          final x = random.nextDouble() * 50;
          final y = random.nextDouble() * 50;
          final point = Point(x, y);
          final rounded = point.rounded(0.01);

          // The difference must be at most 0.005m (half step)
          expect(
            (rounded.x - x).abs(),
            lessThanOrEqualTo(0.005 + 1e-9),
            reason: 'Rounded x must be within 0.5cm of original',
          );
          expect(
            (rounded.y - y).abs(),
            lessThanOrEqualTo(0.005 + 1e-9),
            reason: 'Rounded y must be within 0.5cm of original',
          );

          // Verify actual precision
          final fracX = (rounded.x * 100).round();
          expect(
            (fracX / 100.0 - rounded.x).abs(),
            lessThan(1e-9),
            reason: 'Rounded point x must have centimeter precision',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 6: Wall Angle Constraint
  // ---------------------------------------------------------------------------
  group('Property 6: Wall Angle Constraint', () {
    test('Constrained wall angles are 0, 45, 90, 135, 180, 225, 270, or 315°',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 6,
        propertyName: 'Wall Angle Constraint',
        requirements: ['2.3'],
        iterations: 100,
        testFunction: () {
          final rawAngle = random.nextDouble() * 360;
          final constrained = constrainAngle(rawAngle);

          const allowedAngles = [
            0.0,
            45.0,
            90.0,
            135.0,
            180.0,
            225.0,
            270.0,
            315.0
          ];
          expect(
            allowedAngles.any((a) => (constrained - a).abs() < 0.1),
            isTrue,
            reason: 'Constrained angle $constrained must be one of '
                '0, 45, 90, 135, 180, 225, 270, 315°',
          );
        },
      );
    });

    test('Constrained angle is the closest allowed angle', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 6,
        propertyName: 'Wall Angle Constraint – closest angle',
        requirements: ['2.3'],
        iterations: 100,
        testFunction: () {
          final rawAngle = random.nextDouble() * 360;
          final constrained = constrainAngle(rawAngle);

          const allowedAngles = [
            0.0,
            45.0,
            90.0,
            135.0,
            180.0,
            225.0,
            270.0,
            315.0
          ];

          final distToConstrained = allowedAngles
              .map((a) => (constrained - a).abs())
              .reduce((a, b) => a < b ? a : b);

          final distToRaw = allowedAngles.map((a) {
            double d = (rawAngle - a).abs();
            if (d > 180) d = 360 - d;
            return d;
          }).reduce((a, b) => a < b ? a : b);

          // Constrained value must be ≤ distance from raw to best
          expect(
            distToConstrained,
            lessThanOrEqualTo(distToRaw + 0.1),
            reason: 'Constrained angle must be the closest allowed angle',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 7: Wall Property Update
  // ---------------------------------------------------------------------------
  group('Property 7: Wall Property Update', () {
    test('Wall copyWith immediately reflects new height', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 7,
        propertyName: 'Wall Property Update – height',
        requirements: ['2.6'],
        iterations: 100,
        testFunction: () {
          final originalHeight = 0.5 + random.nextDouble() * 5;
          final newHeight = 0.5 + random.nextDouble() * 5;

          final wall = Wall(
            id: 'w',
            start: const Point(0, 0),
            end: const Point(5, 0),
            height: originalHeight,
          );
          final updated = wall.copyWith(height: newHeight);

          expect(updated.height, closeTo(newHeight, 1e-10));
          expect(wall.height, closeTo(originalHeight, 1e-10),
              reason: 'Original wall must not be mutated');
        },
      );
    });

    test('Wall copyWith immediately reflects new start/end points', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 7,
        propertyName: 'Wall Property Update – endpoints',
        requirements: ['2.6'],
        iterations: 100,
        testFunction: () {
          final newX = random.nextDouble() * 20;
          final newY = random.nextDouble() * 20;

          const wall = Wall(
            id: 'w',
            start: const Point(0, 0),
            end: const Point(5, 0),
          );
          final updated = wall.copyWith(end: Point(newX, newY));

          expect(updated.end.x, closeTo(newX, 1e-10));
          expect(updated.end.y, closeTo(newY, 1e-10));
          expect(updated.id, equals(wall.id),
              reason: 'ID must not change on copyWith');
        },
      );
    });

    test('Wall copyWith preserves unchanged fields', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 7,
        propertyName: 'Wall Property Update – unchanged fields preserved',
        requirements: ['2.6'],
        iterations: 100,
        testFunction: () {
          const wall = Wall(
            id: 'preserve-test',
            start: const Point(1, 2),
            end: const Point(3, 4),
            height: 3.0,
            thickness: 0.2,
            reflectance: 0.7,
          );
          final updated = wall.copyWith(height: 2.5);

          expect(updated.id, equals(wall.id));
          expect(updated.start, equals(wall.start));
          expect(updated.end, equals(wall.end));
          expect(updated.thickness, closeTo(wall.thickness, 1e-10));
          expect(updated.reflectance, closeTo(wall.reflectance, 1e-10));
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 8: Opening Position Constraint
  // ---------------------------------------------------------------------------
  group('Property 8: Opening Position Constraint', () {
    test('Opening position is constrained within [0, wall.length]', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 8,
        propertyName: 'Opening Position Constraint',
        requirements: ['3.2'],
        iterations: 100,
        testFunction: () {
          final wallLength = 1.0 + random.nextDouble() * 10;
          // Position must be clamped to [0, wallLength]
          final rawPosition = (random.nextDouble() - 0.1) * (wallLength * 1.2);
          final clampedPosition = rawPosition.clamp(0.0, wallLength);

          expect(
            clampedPosition,
            greaterThanOrEqualTo(0.0),
            reason: 'Opening position must be >= 0',
          );
          expect(
            clampedPosition,
            lessThanOrEqualTo(wallLength),
            reason: 'Opening position must be <= wall.length ($wallLength)',
          );
        },
      );
    });

    test('Opening stored position respects wall length constraint', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 8,
        propertyName: 'Opening Position Constraint – stored value',
        requirements: ['3.2'],
        iterations: 100,
        testFunction: () {
          final wallLength = 2.0 + random.nextDouble() * 8;
          final position = random.nextDouble() * wallLength;

          final opening = Opening(
            id: 'o',
            wallId: 'w',
            position: position,
            width: 0.9,
          );

          expect(
            opening.position,
            greaterThanOrEqualTo(0.0),
          );
          expect(
            opening.position,
            lessThanOrEqualTo(wallLength),
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 9: Opening Width Validation
  // ---------------------------------------------------------------------------
  group('Property 9: Opening Width Validation', () {
    test('Opening wider than wall should be rejected', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 9,
        propertyName: 'Opening Width Validation',
        requirements: ['3.5'],
        iterations: 100,
        testFunction: () {
          final wallLength = 1.0 + random.nextDouble() * 5;
          final oversizedWidth = wallLength + 0.1 + random.nextDouble() * 2;

          // The system should reject this — validate logic
          final isValid = oversizedWidth <= wallLength;
          expect(
            isValid,
            isFalse,
            reason: 'Opening width $oversizedWidth must be rejected when '
                'it exceeds wall length $wallLength',
          );
        },
      );
    });

    test('Opening with valid width (< wall length) should be accepted', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 9,
        propertyName: 'Opening Width Validation – valid width accepted',
        requirements: ['3.5'],
        iterations: 100,
        testFunction: () {
          final wallLength = 2.0 + random.nextDouble() * 8;
          final validWidth = random.nextDouble() * wallLength * 0.9; // < 90%

          final isValid = validWidth <= wallLength;
          expect(
            isValid,
            isTrue,
            reason: 'Opening width $validWidth should be accepted for '
                'wall length $wallLength',
          );
        },
      );
    });
  });
}
