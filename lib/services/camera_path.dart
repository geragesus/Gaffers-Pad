import 'dart:math' as math;

import '../models/project/camera_point.dart';
import '../models/scene_objects/actor_path.dart' show shortestAngleDelta, normalizeDeg;

/// Поза камеры в момент времени по точкам кадра (Шаг 4).
typedef CameraPoseSample = ({
  double x,
  double y,
  double height,
  double yaw,
  double tilt,
  double focalLength,
});

CameraPoseSample _poseOf(CameraPoint p) => (
      x: p.x,
      y: p.y,
      height: p.height,
      yaw: normalizeDeg(p.yaw),
      tilt: p.tilt,
      focalLength: p.focalLength,
);

/// Сэмплирование траектории камеры: плавная интерполяция (smoothstep) между
/// соседними точками, поворот — кратчайшей дугой. Одна точка — статично,
/// пустой список — null. Точки сортируются по времени для расчёта.
CameraPoseSample? sampleCameraPath(List<CameraPoint> points, double t) {
  if (points.isEmpty) return null;
  final pts = [...points]..sort((a, b) => a.time.compareTo(b.time));
  if (pts.length == 1 || t <= pts.first.time) return _poseOf(pts.first);
  if (t >= pts.last.time) return _poseOf(pts.last);

  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i];
    final b = pts[i + 1];
    if (t >= a.time && t <= b.time) {
      final span = b.time - a.time;
      var k = span <= 0 ? 1.0 : ((t - a.time) / span).clamp(0.0, 1.0);
      // Smoothstep: плавный старт/стоп движения.
      k = k * k * (3 - 2 * k);
      double lerp(double u, double v) => u + (v - u) * k;
      return (
        x: lerp(a.x, b.x),
        y: lerp(a.y, b.y),
        height: lerp(a.height, b.height),
        yaw: normalizeDeg(a.yaw + shortestAngleDelta(a.yaw, b.yaw) * k),
        tilt: lerp(a.tilt, b.tilt),
        focalLength: lerp(a.focalLength, b.focalLength),
      );
    }
  }
  return _poseOf(pts.last);
}

/// Длительность траектории камеры кадра (момент последней точки).
double cameraPathDuration(List<CameraPoint> points) =>
    points.isEmpty ? 0 : points.map((p) => p.time).reduce(math.max);
