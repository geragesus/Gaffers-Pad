/// Шаг 5: плавная траектория камеры (Catmull-Rom по времени), режимы отрезков,
/// предупреждения способов съёмки.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/services/camera_path.dart';

CameraPoint pt(String id, double t, double x, double y,
        {double h = 1.5, double yaw = 0, double tilt = 0, double focal = 35, String mode = camSegmentSmooth}) =>
    CameraPoint(
      id: id,
      time: t,
      x: x,
      y: y,
      height: h,
      yaw: yaw,
      tilt: tilt,
      focalLength: focal,
      segmentMode: mode,
    );

void main() {
  group('sampleCameraPath: Catmull-Rom по времени', () {
    final pts = [
      pt('a', 0, 0, 0, yaw: 350, focal: 24),
      pt('b', 2, 2, 0, yaw: 10),
      pt('c', 5, 4, 3, h: 2.5, yaw: 80, tilt: 20, focal: 85),
    ];

    test('проходит через все точки точно', () {
      for (final p in pts) {
        final s = sampleCameraPath(pts, p.time)!;
        expect(s.x, closeTo(p.x, 1e-9));
        expect(s.y, closeTo(p.y, 1e-9));
        expect(s.height, closeTo(p.height, 1e-9));
        expect(s.focalLength, closeTo(p.focalLength, 1e-9));
      }
      expect(sampleCameraPath(pts, 5)!.yaw, 80);
    });

    test('скорость непрерывна в стыке при разных длинах отрезков', () {
      const e = 0.001;
      final left =
          (sampleCameraPath(pts, 2)!.x - sampleCameraPath(pts, 2 - e)!.x) / e;
      final right =
          (sampleCameraPath(pts, 2 + e)!.x - sampleCameraPath(pts, 2)!.x) / e;
      expect((left - right).abs(), lessThan(0.05));
      final leftY =
          (sampleCameraPath(pts, 2)!.y - sampleCameraPath(pts, 2 - e)!.y) / e;
      final rightY =
          (sampleCameraPath(pts, 2 + e)!.y - sampleCameraPath(pts, 2)!.y) / e;
      expect((leftY - rightY).abs(), lessThan(0.05));
    });

    test('yaw идёт кратчайшей дугой 350→10 через 0', () {
      final two = [pt('a', 0, 0, 0, yaw: 350), pt('b', 2, 1, 0, yaw: 10)];
      expect(sampleCameraPath(two, 1)!.yaw, closeTo(0, 1e-9));
      // На трёх точках будущий поворот слегка уводит середину (358°), но не назад через 180.
      final mid = sampleCameraPath(pts, 1)!;
      expect(mid.yaw, closeTo(358, 2.5));
    });

    test('две точки: движение между ними, до/после — крайние позы', () {
      final two = [pt('a', 1, 0, 0), pt('b', 3, 4, 0)];
      expect(sampleCameraPath(two, 0)!.x, 0);
      expect(sampleCameraPath(two, 2)!.x, closeTo(2, 1e-6));
      expect(sampleCameraPath(two, 99)!.x, 4);
    });

    test('совпадающие точки: стоит на месте, без делений на ноль', () {
      final same = [pt('a', 0, 1, 1), pt('b', 2, 1, 1), pt('c', 4, 1, 1)];
      final s = sampleCameraPath(same, 2)!;
      expect(s.x, 1);
      expect(s.y, 1);
    });

    test('одинаковое время: побеждает последняя точка момента', () {
      final dup = [pt('a', 0, 0, 0), pt('b', 0, 5, 0), pt('c', 2, 5, 0)];
      expect(sampleCameraPath(dup, 0)!.x, 5);
      expect(sampleCameraPath(dup, 1)!.x, 5);
    });

    test('режимы отрезка: linear и easeEnds', () {
      final linear = [
        pt('a', 0, 0, 0, mode: camSegmentLinear),
        pt('b', 2, 2, 0),
      ];
      expect(sampleCameraPath(linear, 0.5)!.x, closeTo(0.5, 1e-9));
      final ease = [
        pt('a', 0, 0, 0, mode: camSegmentEaseEnds),
        pt('b', 2, 2, 0),
      ];
      // smoothstep(0.25) = 0.15625 → x = 0.3125
      expect(sampleCameraPath(ease, 0.5)!.x, closeTo(0.3125, 1e-9));
      expect(sampleCameraPath(ease, 1)!.x, closeTo(1.0, 1e-9));
    });

    test('пустой список — null, одна точка — статична', () {
      expect(sampleCameraPath(const [], 1), isNull);
      expect(sampleCameraPath([pt('a', 3, 7, 8)], 100)!.x, 7);
    });
  });

  group('validateCameraSupport', () {
    test('штатив: движение по позиции — предупреждение; только поворот — ок', () {
      final moving = [pt('a', 0, 0, 0), pt('b', 1, 1, 0)];
      final w = validateCameraSupport(moving, 'tripod');
      expect(w.single, contains('не двигается по позиции'));
      final rotating = [pt('a', 0, 1, 1, yaw: 0), pt('b', 1, 1, 1, yaw: 90)];
      expect(validateCameraSupport(rotating, 'tripod'), isEmpty);
    });

    test('слайдер: длина и прямолинейность', () {
      final straight = [pt('a', 0, 0, 0), pt('b', 1, 2, 0), pt('c', 2, 4, 0)];
      expect(validateCameraSupport(straight, 'slider', sliderLength: 5), isEmpty);
      final tooLong = validateCameraSupport(straight, 'slider', sliderLength: 3);
      expect(tooLong.any((m) => m.contains('длиной') || m.contains('Длина')), isTrue);
      final bent = [pt('a', 0, 0, 0), pt('b', 1, 2, 1), pt('c', 2, 4, 0)];
      final bentW = validateCameraSupport(bent, 'slider', sliderLength: 10);
      expect(bentW.any((m) => m.contains('не по прямой')), isTrue);
    });

    test('тележка по плоскости и кран по высоте', () {
      final rising = [pt('a', 0, 0, 0, h: 1.5), pt('b', 1, 1, 0, h: 2.5)];
      expect(validateCameraSupport(rising, 'dolly').single,
          contains('по плоскости'));
      expect(
          validateCameraSupport([pt('a', 0, 0, 0, h: 9)], 'crane'), isEmpty);
      final high = [pt('a', 0, 0, 0, h: 9), pt('b', 1, 1, 0, h: 9.5)];
      expect(
          validateCameraSupport(high, 'crane', craneMaxHeight: 8).single,
          contains('Высота крана'));
    });

    test('руки и стабилизатор предупреждений не дают', () {
      final pts = [pt('a', 0, 0, 0), pt('b', 1, 5, 5, h: 4)];
      expect(validateCameraSupport(pts, 'handheld'), isEmpty);
      expect(validateCameraSupport(pts, 'stabilizer'), isEmpty);
    });
  });
}
