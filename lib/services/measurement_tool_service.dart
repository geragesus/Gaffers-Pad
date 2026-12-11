import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/point.dart';

/// Результат измерения.
@immutable
class Measurement {
  final String id;
  final Point start;
  final Point end;
  final double distance; // метры
  final double angle; // градусы

  const Measurement({
    required this.id,
    required this.start,
    required this.end,
    required this.distance,
    required this.angle,
  });
}

/// Сервис инструмента измерения.
///
/// Реализует требования 58.1–58.5.
class MeasurementState {
  final List<Measurement> measurements;
  final Point? pendingStart;

  const MeasurementState({
    this.measurements = const [],
    this.pendingStart,
  });

  MeasurementState copyWith({
    List<Measurement>? measurements,
    Point? pendingStart,
    bool clearPending = false,
  }) =>
      MeasurementState(
        measurements: measurements ?? this.measurements,
        pendingStart: clearPending ? null : pendingStart ?? this.pendingStart,
      );
}

class MeasurementController extends StateNotifier<MeasurementState> {
  static const _uuid = Uuid();

  MeasurementController() : super(const MeasurementState());

  /// Кликнуть на точку (58.1).
  void tapAt(Point point) {
    final pending = state.pendingStart;

    if (pending == null) {
      // Первая точка
      state = state.copyWith(pendingStart: point);
    } else {
      // Вторая точка — создаём измерение (58.2)
      final dx = point.x - pending.x;
      final dy = point.y - pending.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      final angle = math.atan2(dy, dx) * 180 / math.pi;

      final measurement = Measurement(
        id: _uuid.v4(),
        start: pending,
        end: point,
        distance: distance,
        angle: angle,
      );

      state = state.copyWith(
        measurements: [...state.measurements, measurement],
        clearPending: true,
      );
    }
  }

  /// Удалить измерение по ID.
  void removeMeasurement(String id) {
    state = state.copyWith(
      measurements: state.measurements.where((m) => m.id != id).toList(),
    );
  }

  /// Очистить все измерения.
  void clearAll() {
    state = const MeasurementState();
  }

  /// Отменить незаконченное измерение.
  void cancel() {
    state = state.copyWith(clearPending: true);
  }
}

/// Провайдер контроллера измерений.
final measurementControllerProvider =
    StateNotifierProvider<MeasurementController, MeasurementState>(
  (ref) => MeasurementController(),
);
