/// Unit tests for Wall model.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';

void main() {
  group('Wall model', () {
    test('length is correct Euclidean distance', () {
      const wall = Wall(
        id: 'w1',
        start: Point(0, 0),
        end: Point(3, 4), // 3-4-5 triangle
      );
      expect(wall.length, closeTo(5.0, 1e-9));
    });

    test('length of horizontal wall', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(10, 0));
      expect(wall.length, closeTo(10.0, 1e-9));
    });

    test('angle of horizontal wall is 0°', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(5, 0));
      expect(wall.angle, closeTo(0.0, 1e-9));
    });

    test('angle of vertical wall is 90°', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(0, 5));
      expect(wall.angle, closeTo(90.0, 1e-9));
    });

    test('midpoint is center of start and end', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(4, 6));
      expect(wall.midpoint.x, closeTo(2.0, 1e-9));
      expect(wall.midpoint.y, closeTo(3.0, 1e-9));
    });

    test('direction is unit vector', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(3, 4));
      final dir = wall.direction;
      final magnitude = (dir.x * dir.x + dir.y * dir.y);
      expect(magnitude, closeTo(1.0, 1e-9));
    });

    test('direction of zero-length wall defaults to (1, 0)', () {
      const wall = Wall(id: 'w', start: Point(2, 2), end: Point(2, 2));
      expect(wall.direction.x, closeTo(1.0, 1e-9));
      expect(wall.direction.y, closeTo(0.0, 1e-9));
    });

    test('normal is perpendicular to direction', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(5, 0));
      // Horizontal wall → normal should be vertical
      expect(wall.normal.x, closeTo(0.0, 1e-9));
      expect(wall.normal.y.abs(), closeTo(1.0, 1e-9));
    });

    test('pointAtPosition returns correct point on wall', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(10, 0));
      final mid = wall.pointAtPosition(5.0);
      expect(mid.x, closeTo(5.0, 1e-9));
      expect(mid.y, closeTo(0.0, 1e-9));
    });

    test('default height is 2.7m and thickness is 0.1m', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(5, 0));
      expect(wall.height, closeTo(2.7, 1e-9));
      expect(wall.thickness, closeTo(0.1, 1e-9));
    });

    test('copyWith updates height', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(5, 0));
      final updated = wall.copyWith(height: 3.5);
      expect(updated.height, closeTo(3.5, 1e-9));
      expect(updated.id, 'w'); // unchanged
    });

    test('copyWith with clearFloorId removes floor association', () {
      const wall = Wall(
          id: 'w', start: Point(0, 0), end: Point(5, 0), floorId: 'floor-1');
      final cleared = wall.copyWith(clearFloorId: true);
      expect(cleared.floorId, isNull);
    });

    test('serialization round-trip preserves all fields', () {
      const wall = Wall(
        id: 'test-wall',
        start: Point(1.5, 2.3),
        end: Point(7.8, 9.1),
        height: 3.0,
        thickness: 0.2,
        reflectance: 0.7,
        color: Color(0xFF424242),
        floorId: 'floor-1',
      );
      final json = wall.toJson();
      final restored = Wall.fromJson(json);

      expect(restored.id, wall.id);
      expect(restored.start.x, closeTo(wall.start.x, 1e-9));
      expect(restored.start.y, closeTo(wall.start.y, 1e-9));
      expect(restored.end.x, closeTo(wall.end.x, 1e-9));
      expect(restored.end.y, closeTo(wall.end.y, 1e-9));
      expect(restored.height, closeTo(wall.height, 1e-9));
      expect(restored.thickness, closeTo(wall.thickness, 1e-9));
      expect(restored.reflectance, closeTo(wall.reflectance, 1e-9));
      expect(restored.floorId, wall.floorId);
    });

    test('equality is based on id', () {
      const wall1 = Wall(id: 'same-id', start: Point(0, 0), end: Point(5, 0));
      const wall2 = Wall(id: 'same-id', start: Point(1, 1), end: Point(9, 9));
      const wall3 = Wall(id: 'other-id', start: Point(0, 0), end: Point(5, 0));
      expect(wall1, equals(wall2));
      expect(wall1, isNot(equals(wall3)));
    });

    test('materialPresets has expected entries', () {
      expect(Wall.materialPresets.containsKey('white paint'), isTrue);
      expect(Wall.materialPresets.containsKey('mirror'), isTrue);
      expect(Wall.materialPresets['mirror'], closeTo(0.95, 1e-9));
      expect(Wall.materialPresets['black'], closeTo(0.05, 1e-9));
    });
  });
}
