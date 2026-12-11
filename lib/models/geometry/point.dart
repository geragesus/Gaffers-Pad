import 'dart:math' as math;
import 'package:flutter/foundation.dart';

/// Точка в 2D пространстве (координаты в метрах)
@immutable
class Point {
  final double x;
  final double y;

  const Point(this.x, this.y);

  const Point.zero() : x = 0, y = 0;

  factory Point.fromJson(Map<String, dynamic> json) =>
      Point((json['x'] as num).toDouble(), (json['y'] as num).toDouble());

  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  Point copyWith({double? x, double? y}) => Point(x ?? this.x, y ?? this.y);

  Point operator +(Point other) => Point(x + other.x, y + other.y);
  Point operator -(Point other) => Point(x - other.x, y - other.y);
  Point operator *(double factor) => Point(x * factor, y * factor);

  double distanceTo(Point other) {
    final dx = other.x - x;
    final dy = other.y - y;
    return math.sqrt(dx * dx + dy * dy);
  }

  double angleTo(Point other) =>
      math.atan2(other.y - y, other.x - x) * 180 / math.pi;

  /// Округление до заданной точности (по умолчанию 1 см = 0.01 м)
  Point rounded([double precision = 0.01]) => Point(
        (x / precision).round() * precision,
        (y / precision).round() * precision,
      );

  @override
  bool operator ==(Object other) =>
      other is Point && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Point($x, $y)';
}
