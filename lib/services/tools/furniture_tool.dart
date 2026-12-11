import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/dimensions.dart';
import '../../models/geometry/point.dart';
import '../../models/scene_objects/furniture.dart';
import 'tool.dart';

/// Инструмент размещения мебели.
///
/// Реализует требования 32.2–32.5, 56.2–56.3 и Этап 2 (пресеты-фигуры).
class FurnitureTool extends Tool {
  final String furnitureName;
  final double widthM;
  final double depthM;
  final double objectHeightM;

  const FurnitureTool({
    this.furnitureName = 'Мебель',
    this.widthM = 1.0,
    this.depthM = 0.5,
    this.objectHeightM = 0.75,
  });

  /// Пресеты фигур конструктора локации: имя, ширина, глубина, высота (м).
  static const presets = <(String, double, double, double)>[
    ('Шкаф', 1.8, 0.6, 2.0),
    ('Стол', 1.4, 0.8, 0.75),
    ('Стул', 0.45, 0.45, 0.9),
    ('Диван', 2.0, 0.9, 0.8),
    ('Кровать', 2.0, 1.4, 0.55),
    ('Блок', 1.0, 1.0, 1.0),
  ];

  static const _uuid = Uuid();

  @override
  String get name => furnitureName;

  @override
  IconData get icon => Icons.chair_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snap(worldPoint);

    final item = Furniture(
      id: _uuid.v4(),
      type: 'furniture',
      name: furnitureName,
      position: Point(snapped.dx, snapped.dy),
      size: Dimensions(widthM, depthM),
      objectHeight: objectHeightM,
    );

    context.updateScene(context.scene.addFurniture(item));
  }

  Offset _snap(Offset p) {
    const s = 0.1;
    return Offset((p.dx / s).round() * s, (p.dy / s).round() * s);
  }
}
