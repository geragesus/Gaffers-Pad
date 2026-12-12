/// Шаг 3: параметры камеры кадра — FOV по сенсору и фокусному расстоянию.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';

void main() {
  group('FOV из сенсора и фокусного расстояния', () {
    test('полный кадр 36x24 при 35 мм: горизонтальный, вертикальный, диагональный', () {
      const cam = Camera(
        id: 'c',
        position: Point3D(0, 0, 1.5),
        focalLength: 35,
      );
      // 2*atan(36/70), 2*atan(24/70), 2*atan(sqrt(36²+24²)/70) в градусах.
      expect(cam.fieldOfView, closeTo(54.40, 0.05));
      expect(cam.verticalFieldOfView, closeTo(37.85, 0.05));
      expect(cam.diagonalFieldOfView, closeTo(63.40, 0.05));
    });

    test('уже фокус — шире угол; меньший сенсор — уже угол при том же фокусе', () {
      const wide = Camera(
        id: 'w',
        position: Point3D(0, 0, 1.5),
        focalLength: 24,
      );
      const tele = Camera(
        id: 't',
        position: Point3D(0, 0, 1.5),
        focalLength: 85,
      );
      expect(wide.fieldOfView, greaterThan(tele.fieldOfView));
      expect(wide.verticalFieldOfView, greaterThan(tele.verticalFieldOfView));

      const apsc = Camera(
        id: 'a',
        position: Point3D(0, 0, 1.5),
        focalLength: 35,
        sensorSize: SensorSize.apsc,
      );
      const ff = Camera(
        id: 'f',
        position: Point3D(0, 0, 1.5),
        focalLength: 35,
      );
      expect(apsc.fieldOfView, lessThan(ff.fieldOfView));
      expect(apsc.verticalFieldOfView, lessThan(ff.verticalFieldOfView));
    });

    test('выдержка/диафрагма/ISO не влияют на FOV, фокус объектива влияет', () {
      const a = Camera(
        id: 'a',
        position: Point3D(0, 0, 1.5),
        focalLength: 50,
        aperture: 1.4,
        iso: 3200,
      );
      const b = Camera(
        id: 'b',
        position: Point3D(0, 0, 1.5),
        focalLength: 50,
        aperture: 16,
        iso: 100,
      );
      expect(a.fieldOfView, closeTo(b.fieldOfView, 1e-9));
    });
  });

  group('Camera JSON: tilt аддитивно', () {
    test('старый JSON без tilt: 0; новый пишется только при ненулевом', () {
      const cam = Camera(id: 'c', position: Point3D(1, 2, 1.5), rotation: 90);
      expect(cam.toJson().containsKey('tilt'), isFalse);
      expect(Camera.fromJson(cam.toJson()).tilt, 0);
      final tilted = cam.copyWith(tilt: 12);
      expect(tilted.toJson()['tilt'], 12.0);
      expect(Camera.fromJson(tilted.toJson()).tilt, 12);
    });
  });
}
