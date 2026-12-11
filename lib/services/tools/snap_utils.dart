import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/scene_objects/wall.dart';

/// Чистая геометрия конструктора локации (Этап 2): снап, проекция на стену,
/// калибровка подложки. Без состояния — покрыта unit-тестами.

/// Привязка точки (метры) к сетке 0.1 м.
Offset snapToGrid01(Offset p) {
  // Деление, а не умножение на 0.1: 29*0.1 != 2.9 в double, а 29/10 == 2.9.
  return Offset((p.dx * 10).round() / 10, (p.dy * 10).round() / 10);
}

/// Ограничить направление от [start] к [end] ближайшим углом, кратным 45°.
Offset constrainDirection45(Offset start, Offset end) {
  final dx = end.dx - start.dx;
  final dy = end.dy - start.dy;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 1e-9) return end;
  final angle = math.atan2(dy, dx);
  const step = math.pi / 4;
  final snapped = (angle / step).round() * step;
  return Offset(
    start.dx + len * math.cos(snapped),
    start.dy + len * math.sin(snapped),
  );
}

/// Позиция центра проёма при перетаскивании вдоль стены: проекция точки на
/// отрезок стены, зажатая так, чтобы проём не выходил за её концы.
double openingPositionAlongWall(Wall wall, Offset world, double openingWidth) {
  final len = wall.length;
  if (len < 1e-9) return 0;
  final dx = wall.end.x - wall.start.x;
  final dy = wall.end.y - wall.start.y;
  final t = ((world.dx - wall.start.x) * dx + (world.dy - wall.start.y) * dy) /
      (len * len);
  final pos = (t * len).clamp(0.0, len);
  final half = math.min(openingWidth / 2, len / 2);
  return pos.clamp(half, len - half);
}

/// Новый масштаб подложки после калибровки по двум точкам: ширина изображения
/// в метрах пропорциональна реально измеренному расстоянию между точками.
double calibratedBackgroundScale({
  required double currentScale,
  required double distanceMeters,
  required double realDistanceMeters,
}) {
  if (distanceMeters < 1e-6 || realDistanceMeters <= 0) return currentScale;
  return (currentScale * realDistanceMeters / distanceMeters).clamp(0.05, 1000.0);
}
