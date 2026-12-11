import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/actor.dart';
import 'tool.dart';

/// Инструмент размещения актёров.
///
/// Реализует требования:
/// - 5.1: Размещение актёра кликом
/// - 5.2: Отображение фигуры с направлением взгляда
/// - 5.4: Редактирование имени и высоты
/// - 5.5: Поворот актёра
class ActorTool extends Tool {
  const ActorTool();

  static const _uuid = Uuid();

  @override
  String get name => 'Актёр';

  @override
  IconData get icon => Icons.person_outline;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snapToGrid(worldPoint);

    final actor = Actor(
      id: _uuid.v4(),
      name: 'Актёр ${context.scene.actors.length + 1}',
      position: Point(snapped.dx, snapped.dy),
    );

    context.updateScene(context.scene.addActor(actor));
    context.onObjectPlaced?.call(actor.id, 'actor');
  }

  Offset _snapToGrid(Offset worldPoint) {
    const gridStep = 0.1;
    return Offset(
      (worldPoint.dx / gridStep).round() * gridStep,
      (worldPoint.dy / gridStep).round() * gridStep,
    );
  }
}
