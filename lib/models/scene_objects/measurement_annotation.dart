import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../geometry/point.dart';

/// Постоянная аннотация измерения на холсте.
///
/// Хранит два конца измерения и предоставляет вычисляемые геттеры
/// для расстояния и угла. Реализует требования 58.1, 58.2, 58.4.
@immutable
class MeasurementAnnotation {
  /// Уникальный идентификатор аннотации.
  final String id;

  /// Начальная точка измерения (в метрах).
  final Point startPoint;

  /// Конечная точка измерения (в метрах).
  final Point endPoint;

  /// Необязательная переопределяющая подпись; если null — формируется автоматически.
  final String? label;

  const MeasurementAnnotation({
    required this.id,
    required this.startPoint,
    required this.endPoint,
    this.label,
  });

  /// Евклидово расстояние между точками, в метрах (2 десятичных знака).
  double get distance {
    final dx = endPoint.x - startPoint.x;
    final dy = endPoint.y - startPoint.y;
    final raw = math.sqrt(dx * dx + dy * dy);
    return double.parse(raw.toStringAsFixed(2));
  }

  /// Угол от начальной до конечной точки в градусах (1 десятичный знак).
  ///
  /// Отсчитывается от положительного направления оси X, против часовой стрелки.
  double get angle {
    final dx = endPoint.x - startPoint.x;
    final dy = endPoint.y - startPoint.y;
    final raw = math.atan2(dy, dx) * 180 / math.pi;
    return double.parse(raw.toStringAsFixed(1));
  }

  /// Автоматически сформированная строка подписи: «X.XXm / Y.Y°».
  String get displayLabel =>
      label ?? '${distance.toStringAsFixed(2)}m / ${angle.toStringAsFixed(1)}°';

  /// Создать копию с изменёнными полями.
  MeasurementAnnotation copyWith({
    String? id,
    Point? startPoint,
    Point? endPoint,
    String? label,
    bool clearLabel = false,
  }) =>
      MeasurementAnnotation(
        id: id ?? this.id,
        startPoint: startPoint ?? this.startPoint,
        endPoint: endPoint ?? this.endPoint,
        label: clearLabel ? null : label ?? this.label,
      );

  /// Сериализовать в JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'startPoint': startPoint.toJson(),
        'endPoint': endPoint.toJson(),
        if (label != null) 'label': label,
      };

  /// Десериализовать из JSON.
  factory MeasurementAnnotation.fromJson(Map<String, dynamic> json) =>
      MeasurementAnnotation(
        id: json['id'] as String,
        startPoint: Point.fromJson(json['startPoint'] as Map<String, dynamic>),
        endPoint: Point.fromJson(json['endPoint'] as Map<String, dynamic>),
        label: json['label'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      other is MeasurementAnnotation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'MeasurementAnnotation($id, ${distance.toStringAsFixed(2)}m)';
}
