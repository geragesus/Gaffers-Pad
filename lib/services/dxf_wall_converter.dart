import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/point.dart';
import '../models/scene_objects/wall.dart';
import 'dxf_importer.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Результат преобразования DXF-сегментов в стены.
class DxfConversionResult {
  /// Список созданных стен.
  final List<Wall> walls;

  /// Количество пропущенных сегментов (нулевая длина и т.п.)
  final int skippedCount;

  const DxfConversionResult({
    required this.walls,
    required this.skippedCount,
  });
}

/// Преобразует DXF-сегменты в объекты [Wall] (Requirement 52.3).
///
/// Формула преобразования координат:
/// ```
/// scenePoint = (dxfPoint - dxfOrigin) * scale + sceneOrigin
/// ```
///
/// Значения по умолчанию подразумевают DXF в миллиметрах
/// (1000 единиц DXF = 1 метр, то есть [scale] = 0.001).
class DxfWallConverter {
  static const _uuid = Uuid();

  /// Минимальная длина стены в метрах (стены короче игнорируются).
  static const double _minWallLength = 0.01;

  /// Конвертировать список DXF-сегментов в стены.
  ///
  /// [segments] — список сегментов из [DxfImporter].
  /// [scale] — масштаб (DXF unit → метры), по умолчанию 0.001 (мм→м).
  /// [dxfOrigin] — точка начала координат в пространстве DXF.
  /// [sceneOrigin] — смещение в пространстве сцены (метры).
  DxfConversionResult convert(
    List<DxfSegment> segments, {
    double scale = 0.001,
    Offset dxfOrigin = Offset.zero,
    Offset sceneOrigin = Offset.zero,
  }) {
    final walls = <Wall>[];
    int skipped = 0;

    for (final seg in segments) {
      final start = _transformPoint(seg.start.x, seg.start.y,
          scale: scale, dxfOrigin: dxfOrigin, sceneOrigin: sceneOrigin);
      final end = _transformPoint(seg.end.x, seg.end.y,
          scale: scale, dxfOrigin: dxfOrigin, sceneOrigin: sceneOrigin);

      // Пропускаем нулевые сегменты
      if (start.distanceTo(end) < _minWallLength) {
        skipped++;
        continue;
      }

      walls.add(Wall(
        id: _uuid.v4(),
        start: start,
        end: end,
        height: 2.7,
        thickness: 0.1,
      ));
    }

    return DxfConversionResult(walls: walls, skippedCount: skipped);
  }

  /// Преобразовать точку DXF в точку сцены.
  Point _transformPoint(
    double dxfX,
    double dxfY, {
    required double scale,
    required Offset dxfOrigin,
    required Offset sceneOrigin,
  }) {
    final worldX = (dxfX - dxfOrigin.dx) * scale + sceneOrigin.dx;
    final worldY = (dxfY - dxfOrigin.dy) * scale + sceneOrigin.dy;
    // Округляем до 1 см (0.01 м)
    return Point(worldX, worldY).rounded(0.01);
  }
}

/// Применить импортированные из DXF стены к сцене как одно undo-действие.
void applyImportedWalls(Ref ref, List<Wall> walls) {
  if (walls.isEmpty) return;
  ref
      .read(undoManagerProvider.notifier)
      .recordAction(ref.read(sceneControllerProvider));
  ref.read(sceneControllerProvider.notifier).update((scene) {
    var updated = scene;
    for (final wall in walls) {
      updated = updated.addWall(wall);
    }
    return updated;
  });
}
