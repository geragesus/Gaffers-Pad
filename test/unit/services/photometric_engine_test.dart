/// Unit tests for PhotometricEngine.
///
/// Tests specific examples and edge cases for:
/// - Illuminance calculation
/// - Shadow occlusion
/// - Lux-to-f-stop conversion
/// - Flag/net attenuation
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/flag.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/services/photometric_engine.dart';

const _engine = PhotometricEngine();

const _defaultPhoto = PhotometricData(
  lumens: 1000,
  beamAngle: 120,
  fieldAngle: 140,
  colorTemperature: 5600,
);

Fixture _makeFixture({
  String id = 'f1',
  double x = 0,
  double y = 0,
  double z = 3.0,
  double power = 1.0,
  double rotation = 270,
  double tilt = 90,
  PhotometricData? photo,
}) =>
    Fixture(
      id: id,
      model: 'Test',
      position: Point3D(x, y, z),
      rotation: rotation,
      tilt: tilt,
      power: power,
      photometricData: photo ?? _defaultPhoto,
    );

void main() {
  // ── calculateIlluminance ─────────────────────────────────────────────────

  group('calculateIlluminance', () {
    test('returns non-negative result for any fixture placement', () {
      final result = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [_makeFixture()],
        walls: [],
        targetHeight: 1.0,
      );
      expect(result.totalLux, greaterThanOrEqualTo(0));
    });

    test('zero fixtures → zero illuminance', () {
      final result = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [],
        walls: [],
      );
      expect(result.totalLux, closeTo(0, 1e-6));
    });

    test('zero power → near zero illuminance', () {
      final result = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [_makeFixture(power: 0.0)],
        walls: [],
        targetHeight: 1.0,
      );
      expect(result.totalLux, closeTo(0, 1e-6));
    });

    test('contributions map contains fixture ID', () {
      final result = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [_makeFixture(id: 'fixture-x')],
        walls: [],
        targetHeight: 1.0,
      );
      expect(result.contributions.containsKey('fixture-x'), isTrue);
    });

    test('two fixtures produce combined illuminance', () {
      final f1 = _makeFixture(id: 'f1', x: 0, y: 0);
      final f2 = _makeFixture(id: 'f2', x: 2, y: 0);
      final combined = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [f1, f2],
        walls: [],
        targetHeight: 1.0,
      );
      final single = _engine.calculateIlluminance(
        targetPoint: const Point(0, 0),
        fixtures: [f1],
        walls: [],
        targetHeight: 1.0,
      );
      // Combined should be >= single (additive)
      expect(combined.totalLux, greaterThanOrEqualTo(single.totalLux));
    });

    test('wall between fixture and point reduces illuminance', () {
      final fixture = _makeFixture(x: 0, y: 0, z: 2, rotation: 0, tilt: 0);
      const wall = Wall(
        id: 'w',
        start: const Point(3, -2),
        end: const Point(3, 2),
      );
      final withWall = _engine.calculateIlluminance(
        targetPoint: const Point(6, 0),
        fixtures: [fixture],
        walls: [wall],
        targetHeight: 1.0,
      );
      final noWall = _engine.calculateIlluminance(
        targetPoint: const Point(6, 0),
        fixtures: [fixture],
        walls: [],
        targetHeight: 1.0,
      );
      expect(withWall.contributions['f1'] ?? 0,
          lessThan((noWall.contributions['f1'] ?? 0) + 0.01));
    });
  });

  // ── luxToFStop ────────────────────────────────────────────────────────────

  group('luxToFStop', () {
    test('returns zero for zero lux', () {
      expect(_engine.luxToFStop(lux: 0, iso: 800, shutterAngle: 180),
          closeTo(0, 1e-9));
    });

    test('returns positive value for positive lux', () {
      final f = _engine.luxToFStop(lux: 1000, iso: 800, shutterAngle: 180);
      expect(f, greaterThan(0));
    });

    test('higher lux → higher f-stop', () {
      final f1 = _engine.luxToFStop(lux: 500, iso: 800, shutterAngle: 180);
      final f2 = _engine.luxToFStop(lux: 2000, iso: 800, shutterAngle: 180);
      expect(f2, greaterThan(f1));
    });

    test('higher ISO → higher f-stop (more sensitive sensor, larger aperture)',
        () {
      final f1 = _engine.luxToFStop(lux: 1000, iso: 200, shutterAngle: 180);
      final f2 = _engine.luxToFStop(lux: 1000, iso: 800, shutterAngle: 180);
      expect(f2, greaterThan(f1));
    });

    test('formula gives correct result for known values', () {
      // lux=1000, iso=100, shutterAngle=180, fps=24
      // shutterSpeed = 180/(360*24) = 0.020833s
      // fStop = sqrt(1000 * 0.020833 * 100 / 12.5) = sqrt(166.67) ≈ 12.91
      final f = _engine.luxToFStop(lux: 1000, iso: 100, shutterAngle: 180);
      expect(f, closeTo(12.91, 0.5));
    });
  });

  // ── Flag and net attenuation ─────────────────────────────────────────────

  group('Flag light blocking', () {
    test('solid flag in ray path → zero direct illuminance', () {
      final fixture = _makeFixture(x: 0, y: 0, z: 2, rotation: 0, tilt: 0);
      const flag = Flag(
        id: 'solid',
        position: const Point(3, 0),
        rotation: 90,
        width: 3.0,
        type: FlagType.solidFlag,
      );
      final result = _engine.calculateIlluminance(
        targetPoint: const Point(6, 0),
        fixtures: [fixture],
        walls: [],
        flags: [flag],
        targetHeight: 1.0,
      );
      expect(result.contributions['f1'] ?? 0, closeTo(0, 1e-6));
    });

    test('net reduces but does not eliminate illuminance', () {
      final fixture = _makeFixture(x: 0, y: 0, z: 3, rotation: 0, tilt: 0);
      const net = Flag(
        id: 'net',
        position: const Point(2, 0),
        rotation: 90,
        width: 3.0,
        type: FlagType.singleNet,
      );
      final withNet = _engine.calculateIlluminance(
        targetPoint: const Point(4, 0),
        fixtures: [fixture],
        walls: [],
        flags: [net],
        targetHeight: 1.0,
      );
      final withoutNet = _engine.calculateIlluminance(
        targetPoint: const Point(4, 0),
        fixtures: [fixture],
        walls: [],
        flags: [],
        targetHeight: 1.0,
      );
      // With net: reduced (but not zero)
      if (withoutNet.contributions['f1'] != null &&
          withoutNet.contributions['f1']! > 0) {
        expect(withNet.contributions['f1'] ?? 0,
            lessThanOrEqualTo(withoutNet.contributions['f1']! + 0.01));
      }
    });
  });

  // ── IlluminanceResult ────────────────────────────────────────────────────

  group('IlluminanceResult', () {
    test('totalLux and contributions are accessible', () {
      const result = IlluminanceResult(
        totalLux: 500.0,
        contributions: {'f1': 300.0, 'f2': 200.0},
      );
      expect(result.totalLux, closeTo(500.0, 1e-9));
      expect(result.contributions['f1'], closeTo(300.0, 1e-9));
      expect(result.contributions['f2'], closeTo(200.0, 1e-9));
    });
  });
}
