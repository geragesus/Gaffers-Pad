import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point3d.dart';
import '../../models/scene_objects/fixture.dart';
import '../../models/scene_objects/photometric_data.dart';
import '../library_manager.dart';
import 'tool.dart';

/// Инструмент размещения осветительных приборов.
///
/// Реализует требования:
/// - 7.2: Размещение прибора из библиотеки на холсте
/// - 7.3: Установка свойств по умолчанию при размещении
class FixtureTool extends Tool {
  /// Запись из библиотеки для размещения (null = последний выбранный)
  final FixtureLibraryEntry? libraryEntry;

  const FixtureTool({this.libraryEntry});

  static const _uuid = Uuid();

  /// Фотометрические данные по умолчанию (если нет библиотечной записи)
  static const _defaultPhotometric = PhotometricData(
    lumens: 5000,
    beamAngle: 45,
    fieldAngle: 60,
    colorTemperature: 5600,
    cri: 95,
  );

  @override
  String get name => 'Прибор';

  @override
  IconData get icon => Icons.lightbulb_outline;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snapToGrid(worldPoint);

    final entry = libraryEntry;
    final fixture = Fixture(
      id: _uuid.v4(),
      model: entry?.model ?? 'Прибор',
      manufacturer: entry?.manufacturer ?? '',
      position: Point3D(snapped.dx, snapped.dy, 3.0), // высота 3 м по умолчанию
      photometricData: entry?.photometricData ?? _defaultPhotometric,
    );

    context.updateScene(context.scene.addFixture(fixture));
    context.onObjectPlaced?.call(fixture.id, 'fixture');
  }

  Offset _snapToGrid(Offset worldPoint) {
    const gridStep = 0.1;
    return Offset(
      (worldPoint.dx / gridStep).round() * gridStep,
      (worldPoint.dy / gridStep).round() * gridStep,
    );
  }
}
