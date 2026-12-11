import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/scene_objects/opening.dart';
import '../../models/scene_objects/wall.dart';
import '../../models/scene_state.dart';
import 'tool.dart';

/// Инструмент размещения проёмов (дверей и окон).
///
/// Реализует требования:
/// - 3.1: Размещение проёма на стене
/// - 3.2: Позиция проёма ограничена длиной стены
/// - 3.5: Ширина проёма не превышает длину стены
class OpeningTool extends Tool {
  final OpeningType openingType;

  const OpeningTool({this.openingType = OpeningType.door});

  static const _uuid = Uuid();

  static const double _defaultDoorWidth = 0.9;
  static const double _defaultWindowWidth = 1.2;
  static const double _defaultDoorHeight = 2.1;
  static const double _defaultWindowHeight = 1.2;
  static const double _defaultWindowSill = 0.9;

  @override
  String get name => openingType == OpeningType.door ? 'Дверь' : 'Окно';

  @override
  IconData get icon => openingType == OpeningType.door
      ? Icons.door_front_door_outlined
      : Icons.window_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final nearestResult = _findNearestWallPoint(worldPoint, context.scene);
    if (nearestResult == null) return;

    final wall = nearestResult.$1;
    final positionOnWall = nearestResult.$2;

    final defaultWidth = openingType == OpeningType.door
        ? _defaultDoorWidth
        : _defaultWindowWidth;

    // Ограничиваем позицию так, чтобы проём не выходил за стену (Req 3.2)
    final clampedPosition = _clampPosition(
      positionOnWall,
      defaultWidth,
      wall.length,
    );

    // Проверяем, что ширина не превышает длину стены (Req 3.5)
    final clampedWidth = math.min(defaultWidth, wall.length * 0.9);

    final opening = Opening(
      id: _uuid.v4(),
      wallId: wall.id,
      position: clampedPosition,
      width: clampedWidth,
      height: openingType == OpeningType.door
          ? _defaultDoorHeight
          : _defaultWindowHeight,
      sillHeight: openingType == OpeningType.window ? _defaultWindowSill : 0.0,
      type: openingType,
    );

    context.updateScene(context.scene.addOpening(opening));
  }

  // ── Вспомогательные методы ────────────────────────────────────────────────

  /// Найти ближайшую стену к точке [worldPoint] и позицию вдоль неё.
  ///
  /// Возвращает null если нет стены в радиусе 0.5 м.
  (Wall, double)? _findNearestWallPoint(
    Offset worldPoint,
    SceneState scene,
  ) {
    Wall? nearest;
    double nearestDist = 0.5; // максимальный радиус захвата (метры)
    double nearestPos = 0;

    for (final wall in scene.walls) {
      if (wall.id == '__preview__') continue;

      final result = _projectPointOntoWall(worldPoint, wall);
      if (result == null) continue;

      final pos = result.$1;
      final dist = result.$2;
      if (dist < nearestDist) {
        nearestDist = dist;
        nearest = wall;
        nearestPos = pos;
      }
    }

    if (nearest == null) return null;
    return (nearest, nearestPos);
  }

  /// Проецирует точку на стену, возвращает (позиция вдоль стены, расстояние).
  ///
  /// Возвращает null если проекция выходит за пределы стены.
  (double, double)? _projectPointOntoWall(Offset point, Wall wall) {
    final dx = wall.end.x - wall.start.x;
    final dy = wall.end.y - wall.start.y;
    final len = wall.length;
    if (len < 1e-6) return null;

    // Параметр t вдоль стены [0..1]
    final t =
        ((point.dx - wall.start.x) * dx + (point.dy - wall.start.y) * dy) /
            (len * len);

    if (t < 0 || t > 1) return null;

    // Ближайшая точка на стене
    final closestX = wall.start.x + t * dx;
    final closestY = wall.start.y + t * dy;

    final dist = math.sqrt(
      math.pow(point.dx - closestX, 2) + math.pow(point.dy - closestY, 2),
    );

    return (t * len, dist);
  }

  /// Ограничить позицию проёма так, чтобы он не выходил за стену (Req 3.2).
  double _clampPosition(double pos, double width, double wallLength) {
    final half = width / 2;
    return pos.clamp(half, wallLength - half);
  }
}
