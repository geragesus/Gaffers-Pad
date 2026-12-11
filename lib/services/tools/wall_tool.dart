import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/wall.dart';
import '../../models/scene_state.dart';
import 'tool.dart';

/// Инструмент рисования стен.
///
/// Реализует требования:
/// - 2.1: Создание стены по двум точкам
/// - 2.2: Привязка к сетке 10 см
/// - 2.3: Ограничение углов (0°, 45°, 90°) при зажатом Shift
class WallTool extends Tool {
  const WallTool();

  static const _uuid = Uuid();

  @override
  String get name => 'Стена';

  @override
  IconData get icon => Icons.straighten;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return; // только левая кнопка
    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snapToGrid(worldPoint);
    // Сохраняем начальную точку в временном состоянии через updateScene
    // Используем специальный маркер: стена с нулевой длиной = "в процессе"
    final tempWall = Wall(
      id: '__preview__',
      start: Point(snapped.dx, snapped.dy),
      end: Point(snapped.dx, snapped.dy),
    );
    context.updateScene(
      context.scene.copyWith(
        walls: [...context.scene.walls, tempWall],
      ),
    );
  }

  @override
  void onPointerMove(PointerMoveEvent event, ToolContext context) {
    final previewIndex = _findPreviewIndex(context.scene);
    if (previewIndex < 0) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    var snapped = _snapToGrid(worldPoint);

    // Ограничение угла: по умолчанию 0°/45°/90°, Shift отключает ограничение
    final start = context.scene.walls[previewIndex].start;
    if (!HardwareKeyboard.instance.isShiftPressed) {
      snapped = _constrainAngle(
        start,
        Offset(snapped.dx, snapped.dy),
      );
    }

    final updated = context.scene.walls[previewIndex].copyWith(
      end: Point(snapped.dx, snapped.dy),
    );
    context.updateScene(context.scene.updateWallAt(previewIndex, updated));
  }

  @override
  void onPointerUp(PointerUpEvent event, ToolContext context) {
    final previewIndex = _findPreviewIndex(context.scene);
    if (previewIndex < 0) return;

    final preview = context.scene.walls[previewIndex];

    // Отменяем если длина слишком мала (< 1 см)
    if (preview.length < 0.01) {
      context.updateScene(context.scene.removeWallAt(previewIndex));
      return;
    }

    // Финализируем стену с реальным ID
    final finalWall = preview.copyWith(id: _uuid.v4());
    context.updateScene(context.scene.updateWallAt(previewIndex, finalWall));
  }

  @override
  void onPointerCancel(PointerCancelEvent event, ToolContext context) {
    final previewIndex = _findPreviewIndex(context.scene);
    if (previewIndex >= 0) {
      context.updateScene(context.scene.removeWallAt(previewIndex));
    }
  }

  // ── Вспомогательные методы ────────────────────────────────────────────────

  /// Привязка к сетке 10 см (Requirement 2.2)
  Offset _snapToGrid(Offset worldPoint) {
    const gridStep = 0.1; // 10 см
    return Offset(
      (worldPoint.dx / gridStep).round() * gridStep,
      (worldPoint.dy / gridStep).round() * gridStep,
    );
  }

  /// Ограничение угла до 0°, 45°, 90°, 135°, 180° (Requirement 2.3)
  Offset _constrainAngle(Point start, Offset end) {
    final dx = end.dx - start.x;
    final dy = end.dy - start.y;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1e-6) return end;

    final angle = math.atan2(dy, dx);
    // Ближайший кратный 45°
    const step = math.pi / 4;
    final snappedAngle = (angle / step).round() * step;

    return Offset(
      start.x + length * math.cos(snappedAngle),
      start.y + length * math.sin(snappedAngle),
    );
  }

  /// Найти индекс временной стены (preview) в списке
  int _findPreviewIndex(scene) => findPreviewIndex(scene);

  /// Индекс preview-стены (`__preview__`) в сцене, -1 если рисования нет.
  static int findPreviewIndex(SceneState scene) {
    for (var i = 0; i < scene.walls.length; i++) {
      if (scene.walls[i].id == '__preview__') return i;
    }
    return -1;
  }

  /// Установить preview-стене точную длину [length] по её текущему направлению.
  /// Возвращает сцену без изменений, если preview нет или длина некорректна.
  static SceneState setPreviewLength(SceneState scene, double length) {
    final idx = findPreviewIndex(scene);
    if (idx < 0 || length <= 0) return scene;
    final preview = scene.walls[idx];
    final dir = preview.direction;
    final end = Point(
      preview.start.x + dir.x * length,
      preview.start.y + dir.y * length,
    );
    return scene.updateWallAt(idx, preview.copyWith(end: end));
  }

  /// Заменить id preview-стены на настоящий (завершение рисования с клавиатуры).
  static SceneState finalizePreview(SceneState scene, String id) {
    final idx = findPreviewIndex(scene);
    if (idx < 0) return scene;
    return scene.updateWallAt(idx, scene.walls[idx].copyWith(id: id));
  }
}
