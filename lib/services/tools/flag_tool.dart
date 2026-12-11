import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/flag.dart';
import 'tool.dart';

/// Инструмент размещения флагов и сеток.
///
/// Реализует требования 42.2, 42.3.
class FlagTool extends Tool {
  final FlagType flagType;

  const FlagTool({this.flagType = FlagType.solidFlag});

  static const _uuid = Uuid();

  @override
  String get name => flagType.displayName;

  @override
  IconData get icon => Icons.crop_landscape;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snap(worldPoint);

    final flag = Flag(
      id: _uuid.v4(),
      position: Point(snapped.dx, snapped.dy),
      type: flagType,
    );

    // Добавляем флаг в сцену (Req 42.2)
    debugPrint('FlagTool: placed ${flag.type.displayName} at ${flag.position}');
    context.updateScene(context.scene.addFlag(flag));
  }

  Offset _snap(Offset p) {
    const s = 0.1;
    return Offset((p.dx / s).round() * s, (p.dy / s).round() * s);
  }
}
