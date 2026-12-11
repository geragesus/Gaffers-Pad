import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point3d.dart';
import '../../models/scene_objects/camera.dart';
import 'tool.dart';

/// Инструмент размещения камер.
///
/// Реализует требования:
/// - 6.1: Размещение камеры кликом
/// - 6.2: Отображение конуса FOV
/// - 6.4: Расчёт и отображение зоны глубины резкости
/// - 6.6, 6.7: Параметры камеры (фокусное расстояние, диафрагма, ISO)
class CameraTool extends Tool {
  const CameraTool();

  static const _uuid = Uuid();

  @override
  String get name => 'Камера';

  @override
  IconData get icon => Icons.camera_alt_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snapToGrid(worldPoint);

    final camera = Camera(
      id: _uuid.v4(),
      name: 'Камера ${context.scene.cameras.length + 1}',
      position: Point3D(snapped.dx, snapped.dy, 1.0),
    );

    context.updateScene(context.scene.addCamera(camera));
    context.onObjectPlaced?.call(camera.id, 'camera');
  }

  Offset _snapToGrid(Offset worldPoint) {
    const gridStep = 0.1;
    return Offset(
      (worldPoint.dx / gridStep).round() * gridStep,
      (worldPoint.dy / gridStep).round() * gridStep,
    );
  }
}
