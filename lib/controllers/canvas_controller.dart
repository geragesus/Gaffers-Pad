import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../views/canvas/canvas_state.dart';

/// Notifier, управляющий состоянием вьюпорта холста.
///
/// Хранит зум и смещение, обеспечивает зум с фиксацией точки курсора.
class CanvasController extends StateNotifier<CanvasViewport> {
  CanvasController() : super(const CanvasViewport());

  /// Минимальный зум (10%)
  static const double minZoom = 0.1;

  /// Максимальный зум (500%)
  static const double maxZoom = 5.0;

  /// Шаг зума за одно деление колёсика
  static const double _zoomStep = 0.1;

  /// Зум с фиксацией точки [focalPoint] (экранные координаты).
  ///
  /// [scrollDelta] — вертикальная дельта скролла:
  /// отрицательная = вверх = приближение, положительная = отдаление.
  void zoomAtPoint(double scrollDelta, Offset focalPoint) {
    final oldZoom = state.zoom;
    final factor = scrollDelta < 0 ? (1.0 + _zoomStep) : (1.0 - _zoomStep);
    final newZoom = (oldZoom * factor).clamp(minZoom, maxZoom);

    if (newZoom == oldZoom) return;

    // Сохраняем мировую точку под курсором неподвижной
    final worldX = (focalPoint.dx - state.offset.dx) / oldZoom;
    final worldY = (focalPoint.dy - state.offset.dy) / oldZoom;
    final newOffset = Offset(
      focalPoint.dx - worldX * newZoom,
      focalPoint.dy - worldY * newZoom,
    );

    state = state.copyWith(zoom: newZoom, offset: newOffset);
  }

  /// Сдвинуть вьюпорт на [delta] пикселей.
  void pan(Offset delta) {
    state = state.copyWith(offset: state.offset + delta);
  }

  /// Сбросить зум и смещение к начальным значениям.
  void resetZoom() {
    state = const CanvasViewport();
  }

  /// Установить зум явно (будет зажат в допустимый диапазон).
  void setZoom(double zoom) {
    state = state.copyWith(zoom: zoom.clamp(minZoom, maxZoom));
  }

  /// Текущий зум в процентах, например «100%».
  String get zoomPercent => '${(state.zoom * 100).round()}%';
}

/// Глобальный провайдер состояния вьюпорта холста.
final canvasControllerProvider =
    StateNotifierProvider<CanvasController, CanvasViewport>(
  (ref) => CanvasController(),
);
