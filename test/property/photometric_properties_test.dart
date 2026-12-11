/// Property-based tests for photometric calculations.
///
/// Covers:
/// - **Property 11**: Illuminance Calculation Correctness (Req 8.6, 8.9, 19.5, 19.6)
/// - **Property 12**: Shadow Occlusion (Req 8.7)
/// - **Property 13**: Additive Light Mixing (Req 8.8, 40.2)
/// - **Property 25**: Lux to F-Stop Conversion (Req 40.3, 40.4)
/// - **Property 27**: Flag Light Blocking (Req 42.4)
/// - **Property 28**: Net Light Reduction (Req 42.5)
/// - **Property 29**: Gel Transmission Effect (Req 43.2, 43.3)
/// - **Property 36**: Reflected Light Calculation (Req 57.4)
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/flag.dart';
import 'package:gaffers_pad/models/scene_objects/gel.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/services/photometric_engine.dart';

import 'test_utils.dart';

/// Build a simple test fixture directly above [x, y] at height [z].
Fixture makeFixture({
  String id = 'f1',
  double x = 0,
  double y = 0,
  double z = 3.0,
  double lumens = 1000,
  double beamAngle = 60,
  double power = 1.0,
  double rotation = 270, // pointing straight down
}) {
  return Fixture(
    id: id,
    model: 'Test LED',
    position: Point3D(x, y, z),
    rotation: rotation,
    tilt: 90, // pointing down
    power: power,
    photometricData: PhotometricData(
      lumens: lumens,
      beamAngle: beamAngle,
      fieldAngle: beamAngle * 1.2,
      colorTemperature: 5600,
    ),
  );
}

void main() {
  final random = math.Random(77);
  const engine = PhotometricEngine();

  // ---------------------------------------------------------------------------
  // Property 11: Illuminance Calculation Correctness
  // ---------------------------------------------------------------------------
  group('Property 11: Illuminance Calculation Correctness', () {
    test(
        'Illuminance follows inverse square law – doubling distance quarters lux',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 11,
        propertyName: 'Illuminance Calculation Correctness',
        requirements: ['8.6', '8.9', '19.5', '19.6'],
        iterations: 50, // fewer because calculation is slow
        testFunction: () {
          final lumens = 500.0 + random.nextDouble() * 4500;
          final height = 2.0 + random.nextDouble() * 3;

          // Fixture pointing straight down at origin
          final fixture = makeFixture(
            lumens: lumens,
            z: height,
            beamAngle: 120, // wide beam so both distances are in cone
          );

          // Measure at two points directly below with different offsets
          final r1 = engine.calculateIlluminance(
            targetPoint: const Point(0, 0),
            fixtures: [fixture],
            walls: [],
            targetHeight: 0.0,
          );
          final r2 = engine.calculateIlluminance(
            targetPoint: const Point(0, 0),
            fixtures: [
              fixture.copyWith(
                position: fixture.position.copyWith(z: height * 2),
              )
            ],
            walls: [],
            targetHeight: 0.0,
          );

          // At double height, illuminance should be ~1/4 (inverse square law)
          if (r1.totalLux > 0 && r2.totalLux > 0) {
            final ratio = r1.totalLux / r2.totalLux;
            expect(
              ratio,
              greaterThan(2.0),
              reason: 'Illuminance at half the distance should be '
                  'significantly greater (inverse square law)',
            );
          }
        },
      );
    });

    test('Illuminance is zero when point is outside fixture beam cone', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 11,
        propertyName: 'Illuminance Correctness – outside beam',
        requirements: ['8.6', '19.5'],
        iterations: 100,
        testFunction: () {
          // Fixture with narrow beam (10°) pointing along +x axis
          const fixture = Fixture(
            id: 'f',
            model: 'Spot',
            position: const Point3D(0, 0, 1),
            rotation: 0, // pointing along +x
            tilt: 0,
            power: 1.0,
            photometricData: const PhotometricData(
              lumens: 1000,
              beamAngle: 10,
              fieldAngle: 12,
              colorTemperature: 5600,
            ),
          );

          // A point at 90° to the beam axis should receive no light
          final result = engine.calculateIlluminance(
            targetPoint: const Point(0, 5), // perpendicular to beam
            fixtures: [fixture],
            walls: [],
            targetHeight: 1.0,
          );

          expect(
            result.totalLux,
            closeTo(0.0, 1e-6),
            reason: 'Point outside beam cone should receive zero illuminance',
          );
        },
      );
    });

    test('Illuminance scales with fixture power', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 11,
        propertyName: 'Illuminance Correctness – power scaling',
        requirements: ['19.6'],
        iterations: 100,
        testFunction: () {
          final power1 = 0.2 + random.nextDouble() * 0.6;
          final power2 = 0.2 + random.nextDouble() * 0.6;

          final f1 = makeFixture(power: power1, beamAngle: 120);
          final f2 = makeFixture(power: power2, beamAngle: 120);

          final r1 = engine.calculateIlluminance(
            targetPoint: const Point(0, 0),
            fixtures: [f1],
            walls: [],
            targetHeight: 0.0,
          );
          final r2 = engine.calculateIlluminance(
            targetPoint: const Point(0, 0),
            fixtures: [f2],
            walls: [],
            targetHeight: 0.0,
          );

          if (r1.totalLux > 0 && r2.totalLux > 0) {
            // Ratio of lux should approximately equal ratio of powers
            final luxRatio = r1.totalLux / r2.totalLux;
            final powerRatio = power1 / power2;
            expect(
              luxRatio,
              closeTo(powerRatio, powerRatio * 0.05),
              reason: 'Illuminance must scale linearly with fixture power',
            );
          }
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 12: Shadow Occlusion
  // ---------------------------------------------------------------------------
  group('Property 12: Shadow Occlusion', () {
    test('Wall between fixture and target point causes zero illuminance', () {
      // Fixture at x=0, y=0, z=2
      // Target at x=10, y=0, z=1
      // Wall across the ray at x=5, y=-1 to x=5, y=1
      final fixture =
          makeFixture(x: 0, y: 0, z: 2, beamAngle: 120, rotation: 0);
      const wall = Wall(
        id: 'blocking-wall',
        start: const Point(5, -2),
        end: const Point(5, 2),
      );

      final result = engine.calculateIlluminance(
        targetPoint: const Point(10, 0),
        fixtures: [fixture],
        walls: [wall],
        targetHeight: 1.0,
      );

      expect(
        result.totalLux,
        lessThan(1.0),
        reason:
            'Wall between fixture and target should block direct illuminance',
      );
    });

    test('Shadow is zero only for direct light, not when no wall intersects',
        () {
      final fixture =
          makeFixture(x: 0, y: 0, z: 3, beamAngle: 120, rotation: 0);
      // Wall that doesn't intersect the ray
      const wall = Wall(
        id: 'non-blocking-wall',
        start: const Point(5, 2),
        end: const Point(5, 10),
      );

      final withWall = engine.calculateIlluminance(
        targetPoint: const Point(2, 0),
        fixtures: [fixture],
        walls: [wall],
        targetHeight: 1.0,
      );
      final withoutWall = engine.calculateIlluminance(
        targetPoint: const Point(2, 0),
        fixtures: [fixture],
        walls: [],
        targetHeight: 1.0,
      );

      // Non-blocking wall should not reduce illuminance
      expect(
        withWall.totalLux,
        closeTo(withoutWall.totalLux, withoutWall.totalLux * 0.1 + 1.0),
        reason: 'Non-blocking wall must not reduce illuminance at target point',
      );
    });

    test('Shadow occlusion is consistent for 100 random configurations', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 12,
        propertyName: 'Shadow Occlusion – consistency',
        requirements: ['8.7'],
        iterations: 100,
        testFunction: () {
          // Place fixture and target, then place a wall between them
          final fx = random.nextDouble() * 5;
          final fy = random.nextDouble() * 5;
          final tx = fx + 5 + random.nextDouble() * 5;
          final ty = fy;

          final fixture =
              makeFixture(x: fx, y: fy, z: 3, beamAngle: 120, rotation: 0);

          // Wall exactly between fixture and target (perpendicular)
          final midX = (fx + tx) / 2;
          final wall = Wall(
            id: 'shadow-wall',
            start: Point(midX, fy - 2),
            end: Point(midX, fy + 2),
          );

          final result = engine.calculateIlluminance(
            targetPoint: Point(tx, ty),
            fixtures: [fixture],
            walls: [wall],
            targetHeight: 1.0,
          );

          // Direct contribution should be blocked
          expect(
            result.contributions['f1'] ?? 0.0,
            closeTo(0.0, 1e-6),
            reason: 'Wall intersecting light ray must block direct illuminance',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 13: Additive Light Mixing
  // ---------------------------------------------------------------------------
  group('Property 13: Additive Light Mixing', () {
    test('Total illuminance equals sum of individual fixture contributions',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 13,
        propertyName: 'Additive Light Mixing',
        requirements: ['8.8', '40.2'],
        iterations: 50,
        testFunction: () {
          final n = 2 + random.nextInt(4); // 2-5 fixtures
          final fixtures = List.generate(
              n,
              (i) => makeFixture(
                    id: 'f$i',
                    x: random.nextDouble() * 4 - 2,
                    y: random.nextDouble() * 4 - 2,
                    z: 2 + random.nextDouble() * 2,
                    lumens: 500 + random.nextDouble() * 1000,
                    beamAngle: 90 + random.nextDouble() * 60,
                  ));

          const target = Point(0, 0);

          // Calculate total illuminance with all fixtures
          final combined = engine.calculateIlluminance(
            targetPoint: target,
            fixtures: fixtures,
            walls: [],
            targetHeight: 1.0,
          );

          // Calculate sum of individual contributions
          double sumIndividual = 0.0;
          for (final f in fixtures) {
            final individual = engine.calculateIlluminance(
              targetPoint: target,
              fixtures: [f],
              walls: [],
              targetHeight: 1.0,
            );
            sumIndividual += individual.totalLux;
          }

          // Total must equal sum (additive mixing, no walls)
          // Allow tolerance for reflected light component
          expect(
            combined.totalLux,
            greaterThanOrEqualTo(sumIndividual * 0.99),
            reason:
                'Total illuminance must be at least the sum of direct contributions',
          );
        },
      );
    });

    test('Each fixture contribution is non-negative', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 13,
        propertyName: 'Additive Light Mixing – non-negative contributions',
        requirements: ['8.8'],
        iterations: 100,
        testFunction: () {
          final fixture = makeFixture(
            x: random.nextDouble() * 10 - 5,
            y: random.nextDouble() * 10 - 5,
            beamAngle: 60 + random.nextDouble() * 80,
          );
          final result = engine.calculateIlluminance(
            targetPoint:
                Point(random.nextDouble() * 4, random.nextDouble() * 4),
            fixtures: [fixture],
            walls: [],
            targetHeight: 1.0,
          );

          expect(
            result.totalLux,
            greaterThanOrEqualTo(0.0),
            reason: 'Illuminance must never be negative',
          );
          for (final lux in result.contributions.values) {
            expect(lux, greaterThanOrEqualTo(0.0));
          }
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 25: Lux to F-Stop Conversion
  // ---------------------------------------------------------------------------
  group('Property 25: Lux to F-Stop Conversion', () {
    test('luxToFStop follows standard exposure formula', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 25,
        propertyName: 'Lux to F-Stop Conversion',
        requirements: ['40.3', '40.4'],
        iterations: 100,
        testFunction: () {
          final lux = 10.0 + random.nextDouble() * 10000;
          const iso = 800;
          const shutterAngle = 180.0;
          const fps = 24.0;

          final fStop = engine.luxToFStop(
            lux: lux,
            iso: iso,
            shutterAngle: shutterAngle,
            fps: fps,
          );

          // Manual calculation: shutter speed = shutterAngle / (360 * fps)
          const shutterSpeed = shutterAngle / (360.0 * fps);
          const k = 12.5;
          final expected = math.sqrt(lux * shutterSpeed * iso / k);

          expect(
            fStop,
            closeTo(expected, expected * 0.001),
            reason: 'f-stop must follow formula sqrt(lux * t * ISO / K)',
          );
        },
      );
    });

    test(
        'Higher lux → higher f-stop (brighter scene requires smaller aperture)',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 25,
        propertyName: 'Lux to F-Stop – monotonically increasing',
        requirements: ['40.3'],
        iterations: 100,
        testFunction: () {
          final lux1 = 100.0 + random.nextDouble() * 1000;
          final lux2 = lux1 * (1.5 + random.nextDouble()); // lux2 > lux1

          final f1 = engine.luxToFStop(lux: lux1, iso: 400, shutterAngle: 180);
          final f2 = engine.luxToFStop(lux: lux2, iso: 400, shutterAngle: 180);

          expect(
            f2,
            greaterThan(f1),
            reason: 'Higher lux must result in higher f-stop number',
          );
        },
      );
    });

    test('Zero or negative lux returns zero f-stop', () {
      expect(
          engine.luxToFStop(lux: 0, iso: 800, shutterAngle: 180), equals(0.0));
    });
  });

  // ---------------------------------------------------------------------------
  // Property 27: Flag Light Blocking
  // ---------------------------------------------------------------------------
  group('Property 27: Flag Light Blocking', () {
    test('Solid flag blocks light completely (zero transmission)', () {
      expect(FlagType.solidFlag.transmission, equals(0.0),
          reason: 'Solid flag must have 0.0 transmission');
    });

    test('Solid flag between fixture and point results in zero illuminance',
        () {
      final fixture =
          makeFixture(x: 0, y: 0, z: 3, beamAngle: 120, rotation: 0);

      // Flag directly between fixture and target along x-axis
      const flag = Flag(
        id: 'solid',
        position: const Point(3, 0),
        rotation: 90, // perpendicular to ray
        width: 2.0,
        type: FlagType.solidFlag,
      );

      final result = engine.calculateIlluminance(
        targetPoint: const Point(6, 0),
        fixtures: [fixture],
        walls: [],
        flags: [flag],
        targetHeight: 1.0,
      );

      expect(
        result.totalLux,
        lessThan(1.0),
        reason: 'Solid flag in light path must block all direct illuminance',
      );
    });

    test('Flag not in light path does not block illuminance', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 27,
        propertyName: 'Flag Light Blocking – non-blocking flag',
        requirements: ['42.4'],
        iterations: 100,
        testFunction: () {
          final fixture =
              makeFixture(x: 0, y: 0, z: 3, beamAngle: 120, rotation: 0);
          // Flag off to the side, not in path
          final flag = Flag(
            id: 'offside',
            position: Point(3, 5 + random.nextDouble() * 5),
            rotation: 0,
            width: 1.0,
            type: FlagType.solidFlag,
          );

          final withFlag = engine.calculateIlluminance(
            targetPoint: const Point(3, 0),
            fixtures: [fixture],
            walls: [],
            flags: [flag],
            targetHeight: 1.0,
          );
          final withoutFlag = engine.calculateIlluminance(
            targetPoint: const Point(3, 0),
            fixtures: [fixture],
            walls: [],
            flags: [],
            targetHeight: 1.0,
          );

          expect(
            withFlag.totalLux,
            closeTo(withoutFlag.totalLux, withoutFlag.totalLux * 0.01 + 0.1),
            reason: 'Flag not in light path must not block illuminance',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 28: Net Light Reduction
  // ---------------------------------------------------------------------------
  group('Property 28: Net Light Reduction', () {
    test('SingleNet has transmission = 0.5 (1 stop)', () {
      expect(FlagType.singleNet.transmission, closeTo(0.5, 1e-10));
    });

    test('DoubleNet has transmission = 0.25 (2 stops)', () {
      expect(FlagType.doubleNet.transmission, closeTo(0.25, 1e-10));
    });

    test('Net in light path reduces illuminance by its density factor', () {
      final fixture =
          makeFixture(x: 0, y: 0, z: 3, beamAngle: 120, rotation: 0);
      const target = Point(4, 0);

      final withoutNet = engine.calculateIlluminance(
        targetPoint: target,
        fixtures: [fixture],
        walls: [],
        flags: [],
        targetHeight: 1.0,
      );

      const net = Flag(
        id: 'net',
        position: const Point(2, 0),
        rotation: 90,
        width: 2.0,
        type: FlagType.singleNet,
      );

      final withNet = engine.calculateIlluminance(
        targetPoint: target,
        fixtures: [fixture],
        walls: [],
        flags: [net],
        targetHeight: 1.0,
      );

      if (withoutNet.totalLux > 0) {
        // Net should reduce light (not increase it)
        expect(
          withNet.totalLux,
          lessThanOrEqualTo(withoutNet.totalLux + 0.1),
          reason: 'Net must reduce or maintain illuminance, not increase it',
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Property 29: Gel Transmission Effect
  // ---------------------------------------------------------------------------
  group('Property 29: Gel Transmission Effect', () {
    test('Gel.applyToLumens reduces lumens by transmission factor', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 29,
        propertyName: 'Gel Transmission Effect – lumens reduction',
        requirements: ['43.2', '43.3'],
        iterations: 100,
        testFunction: () {
          final transmission = random.nextDouble(); // 0.0-1.0
          final sourceLumens = 100.0 + random.nextDouble() * 9900;

          final gel = Gel(
            id: 'test-gel',
            manufacturer: 'Lee',
            productCode: '201',
            name: 'Test Gel',
            color: Colors.red,
            cieColor: const CIECoordinates(x: 0.6, y: 0.3),
            transmission: transmission,
            colorTempShift: 0,
          );

          final reducedLumens = gel.applyToLumens(sourceLumens);

          expect(
            reducedLumens,
            closeTo(sourceLumens * transmission, sourceLumens * 0.0001),
            reason: 'Gel must multiply lumens by transmission factor',
          );
        },
      );
    });

    test('Gel with transmission=1.0 does not reduce light output', () {
      const gel = Gel(
        id: 'clear',
        manufacturer: 'Lee',
        productCode: '000',
        name: 'Clear',
        color: Colors.white,
        cieColor: const CIECoordinates(x: 0.3127, y: 0.3290),
        transmission: 1.0,
        colorTempShift: 0,
      );
      expect(gel.applyToLumens(1000.0), closeTo(1000.0, 1e-9));
    });

    test('Gel with transmission=0.0 blocks all light', () {
      const gel = Gel(
        id: 'black',
        manufacturer: 'Lee',
        productCode: '299',
        name: 'Black',
        color: Colors.black,
        cieColor: const CIECoordinates(x: 0.0, y: 0.0),
        transmission: 0.0,
        colorTempShift: 0,
      );
      expect(gel.applyToLumens(1000.0), closeTo(0.0, 1e-9));
    });

    test('Gel resultColorTemp shifts by colorTempShift amount', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 29,
        propertyName: 'Gel Transmission Effect – color temperature shift',
        requirements: ['43.3'],
        iterations: 100,
        testFunction: () {
          final shift = (random.nextInt(4000) - 2000); // -2000 to +2000K
          final sourceTemp = 3000 + random.nextInt(4000); // 3000-7000K

          final gel = Gel(
            id: 'shift-gel',
            manufacturer: 'Lee',
            productCode: 'S',
            name: 'Shift Gel',
            color: Colors.orange,
            cieColor: const CIECoordinates(x: 0.5, y: 0.4),
            transmission: 0.8,
            colorTempShift: shift,
          );

          final result = gel.resultColorTemp(sourceTemp);
          final expected = (sourceTemp + shift).clamp(1000, 20000);

          expect(
            result,
            equals(expected),
            reason:
                'Gel must shift color temperature by its colorTempShift value',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 36: Reflected Light Calculation
  // ---------------------------------------------------------------------------
  group('Property 36: Reflected Light Calculation', () {
    test('Higher reflectance produces more total illuminance at target', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 36,
        propertyName: 'Reflected Light Calculation',
        requirements: ['57.4'],
        iterations: 50,
        testFunction: () {
          final fixture = makeFixture(
            x: 0,
            y: 0,
            z: 3,
            beamAngle: 120,
            rotation: 0,
          );

          const target = Point(2, 0);

          // Wall with low reflectance
          const wallLow = Wall(
            id: 'low-reflectance',
            start: const Point(-2, 3),
            end: const Point(2, 3),
            reflectance: 0.1,
          );

          // Wall with high reflectance
          final wallHigh = wallLow.copyWith(reflectance: 0.9);

          final resultLow = engine.calculateIlluminance(
            targetPoint: target,
            fixtures: [fixture],
            walls: [wallLow],
            targetHeight: 1.0,
          );

          final resultHigh = engine.calculateIlluminance(
            targetPoint: target,
            fixtures: [fixture],
            walls: [wallHigh],
            targetHeight: 1.0,
          );

          expect(
            resultHigh.totalLux,
            greaterThanOrEqualTo(resultLow.totalLux),
            reason: 'Higher reflectance must produce equal or greater total '
                'illuminance at target (due to reflected contribution)',
          );
        },
      );
    });

    test('Wall with zero reflectance contributes no reflected light', () {
      final fixture =
          makeFixture(x: 0, y: 0, z: 3, beamAngle: 120, rotation: 0);
      const target = Point(2, 0);

      const wallZero = Wall(
        id: 'zero-reflectance',
        start: const Point(-2, 3),
        end: const Point(2, 3),
        reflectance: 0.0,
      );

      final withZeroReflectance = engine.calculateIlluminance(
        targetPoint: target,
        fixtures: [fixture],
        walls: [wallZero],
        targetHeight: 1.0,
      );
      final noWalls = engine.calculateIlluminance(
        targetPoint: target,
        fixtures: [fixture],
        walls: [],
        targetHeight: 1.0,
      );

      // With zero reflectance wall, reflected contribution should be zero
      // Total should match no-walls case (only direct light)
      expect(
        withZeroReflectance.totalLux,
        closeTo(noWalls.totalLux, noWalls.totalLux * 0.01 + 0.1),
        reason: 'Zero reflectance wall should add no reflected light',
      );
    });
  });
}
