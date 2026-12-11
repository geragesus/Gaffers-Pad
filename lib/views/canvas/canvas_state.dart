import 'package:flutter/material.dart';

/// Состояние вьюпорта холста (зум, смещение)
@immutable
class CanvasViewport {
  /// Текущий масштаб (1.0 = 100%)
  final double zoom;

  /// Смещение вьюпорта в пикселях (центр мира в экранных координатах)
  final Offset offset;

  const CanvasViewport({
    this.zoom = 1.0,
    this.offset = Offset.zero,
  });

  /// Создать копию с изменёнными полями
  CanvasViewport copyWith({double? zoom, Offset? offset}) {
    return CanvasViewport(
      zoom: zoom ?? this.zoom,
      offset: offset ?? this.offset,
    );
  }

  /// Преобразовать мировые координаты (метры) в экранные (пиксели)
  Offset worldToScreen(Offset worldPoint, Size screenSize) {
    final cx = screenSize.width / 2 + offset.dx;
    final cy = screenSize.height / 2 + offset.dy;
    return Offset(
      cx + worldPoint.dx * zoom * _pixelsPerMeter,
      cy - worldPoint.dy * zoom * _pixelsPerMeter, // Y инвертирован
    );
  }

  /// Преобразовать экранные координаты (пиксели) в мировые (метры)
  Offset screenToWorld(Offset screenPoint, Size screenSize) {
    final cx = screenSize.width / 2 + offset.dx;
    final cy = screenSize.height / 2 + offset.dy;
    return Offset(
      (screenPoint.dx - cx) / (zoom * _pixelsPerMeter),
      -(screenPoint.dy - cy) / (zoom * _pixelsPerMeter),
    );
  }

  /// Пикселей на метр при zoom = 1.0 (100 px/m = 1 px/cm)
  static const double _pixelsPerMeter = 100.0;

  /// Текущий масштаб: пикселей на метр
  double get pixelsPerMeter => zoom * _pixelsPerMeter;

  @override
  String toString() =>
      'CanvasViewport(zoom: ${zoom.toStringAsFixed(2)}, offset: $offset)';
}
