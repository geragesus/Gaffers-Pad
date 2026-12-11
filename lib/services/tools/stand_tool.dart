import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/dimensions.dart';
import '../../models/geometry/point.dart';
import '../../models/scene_objects/stand.dart';
import 'tool.dart';

/// Инструмент размещения стоек.
///
/// Реализует требования 26.1–26.3.
class StandTool extends Tool {
  const StandTool();

  static const _uuid = Uuid();

  @override
  String get name => 'Стойка';

  @override
  IconData get icon => Icons.vertical_align_top;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snap(worldPoint);

    final stand = Stand(
      id: _uuid.v4(),
      type: 'c_stand',
      position: Point(snapped.dx, snapped.dy),
      currentHeight: 2.0,
      maxHeight: 3.0,
      minHeight: 0.6,
      footprint: const Dimensions(0.9, 0.9),
    );

    context.updateScene(context.scene.addStand(stand));
  }

  Offset _snap(Offset p) {
    const s = 0.1;
    return Offset((p.dx / s).round() * s, (p.dy / s).round() * s);
  }
}
