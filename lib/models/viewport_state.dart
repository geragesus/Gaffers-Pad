import 'package:flutter/foundation.dart';

/// Состояние вьюпорта холста: масштаб и смещение
@immutable
class ViewportState {
  /// Текущий масштаб (1.0 = 100%). Диапазон: 0.1 – 5.0
  final double zoom;

  /// Смещение вьюпорта в пикселях (pan offset)
  final double offsetX;
  final double offsetY;

  const ViewportState({
    this.zoom = 1.0,
    this.offsetX = 0.0,
    this.offsetY = 0.0,
  });

  /// Минимальный масштаб (10%)
  static const double minZoom = 0.1;

  /// Максимальный масштаб (500%)
  static const double maxZoom = 5.0;

  /// Пикселей на метр при текущем масштабе (базовый масштаб: 100 px/m)
  double get pixelsPerMeter => 100.0 * zoom;

  ViewportState copyWith({
    double? zoom,
    double? offsetX,
    double? offsetY,
  }) {
    return ViewportState(
      zoom: zoom != null ? zoom.clamp(minZoom, maxZoom) : this.zoom,
      offsetX: offsetX ?? this.offsetX,
      offsetY: offsetY ?? this.offsetY,
    );
  }

  /// Применить зум с фиксацией точки focalX/focalY (в пикселях экрана)
  ViewportState zoomAt(double newZoom, double focalX, double focalY) {
    final clampedZoom = newZoom.clamp(minZoom, maxZoom);
    final scale = clampedZoom / zoom;
    // Сохраняем мировую точку под курсором неподвижной
    final newOffsetX = focalX - (focalX - offsetX) * scale;
    final newOffsetY = focalY - (focalY - offsetY) * scale;
    return ViewportState(
      zoom: clampedZoom,
      offsetX: newOffsetX,
      offsetY: newOffsetY,
    );
  }

  /// Перевести экранные координаты в мировые (метры)
  (double worldX, double worldY) screenToWorld(double screenX, double screenY) {
    final worldX = (screenX - offsetX) / pixelsPerMeter;
    final worldY = (screenY - offsetY) / pixelsPerMeter;
    return (worldX, worldY);
  }

  /// Перевести мировые координаты (метры) в экранные (пиксели)
  (double screenX, double screenY) worldToScreen(double worldX, double worldY) {
    final screenX = worldX * pixelsPerMeter + offsetX;
    final screenY = worldY * pixelsPerMeter + offsetY;
    return (screenX, screenY);
  }

  @override
  bool operator ==(Object other) =>
      other is ViewportState &&
      other.zoom == zoom &&
      other.offsetX == offsetX &&
      other.offsetY == offsetY;

  @override
  int get hashCode => Object.hash(zoom, offsetX, offsetY);

  @override
  String toString() =>
      'ViewportState(zoom: ${(zoom * 100).toStringAsFixed(0)}%, '
      'offset: ($offsetX, $offsetY))';
}
