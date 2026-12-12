import 'dart:math' as math;

import '../models/scene_objects/wall.dart';

/// Окклюзия стен в 3D (Шаг 1, расширение 1b): стена считается скрывающей сцену,
/// если отрезок «камера → объект» пересекает стену в промежуточной точке.
/// Объекты — актёры, мебель, приборы, стойки, камеры кадров.
/// Такие стены в 3D рисуются полупрозрачными, чтобы сцену было видно сквозь них.

/// Пересекаются ли отрезки p1-p2 и p3-p4 в промежуточной точке обоих?
/// Касания в концах (t или u ∈ {0,1}) пересечением не считаются.
bool _segmentsCross(
  double x1,
  double y1,
  double x2,
  double y2,
  double x3,
  double y3,
  double x4,
  double y4,
) {
  final d1x = x2 - x1;
  final d1y = y2 - y1;
  final d2x = x4 - x3;
  final d2y = y4 - y3;
  final denom = d1x * d2y - d1y * d2x;
  if (denom.abs() < 1e-12) return false; // параллельные/коллинеарные
  final t = ((x3 - x1) * d2y - (y3 - y1) * d2x) / denom;
  final u = ((x3 - x1) * d1y - (y3 - y1) * d1x) / denom;
  return t > 0.001 && t < 0.999 && u > 0.001 && u < 0.999;
}

/// Множество id стен, закрывающих хотя бы одного актёра от камеры.
/// [camera] и [actorPoints] — плановые координаты (x, y) в метрах.
/// Если [enabled] выключено — пустое множество (все стены непрозрачны).
Set<String> occludedWallIds({
  required ({double x, double y}) camera,
  required List<Wall> walls,
  required List<({double x, double y})> actorPoints,
  bool enabled = true,
}) {
  if (!enabled || actorPoints.isEmpty) return const {};
  final result = <String>{};
  for (final wall in walls) {
    if (wall.id == '__preview__') continue;
    for (final a in actorPoints) {
      if (_segmentsCross(
        camera.x,
        camera.y,
        a.x,
        a.y,
        wall.start.x,
        wall.start.y,
        wall.end.x,
        wall.end.y,
      )) {
        result.add(wall.id);
        break;
      }
    }
  }
  return result;
}

/// Ближайшая дистанция от точки до отрезка (для тестов и отладки).
double distanceToSegment(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1;
  final dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  if (len2 < 1e-12) return math.sqrt((px - x1) * (px - x1) + (py - y1) * (py - y1));
  var t = ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  final cx = x1 + t * dx;
  final cy = y1 + t * dy;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}
