import 'package:flutter/foundation.dart';
import 'point.dart';

/// Точка в 3D пространстве (координаты в метрах)
@immutable
class Point3D {
  final double x;
  final double y;
  final double z;

  const Point3D(this.x, this.y, this.z);

  const Point3D.zero() : x = 0, y = 0, z = 0;

  factory Point3D.fromPoint(Point p, {double z = 0}) => Point3D(p.x, p.y, z);

  factory Point3D.fromJson(Map<String, dynamic> json) => Point3D(
        (json['x'] as num).toDouble(),
        (json['y'] as num).toDouble(),
        (json['z'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z};

  Point3D copyWith({double? x, double? y, double? z}) =>
      Point3D(x ?? this.x, y ?? this.y, z ?? this.z);

  /// Проекция на 2D плоскость (вид сверху)
  Point toPoint2D() => Point(x, y);

  Point3D rounded([double precision = 0.01]) => Point3D(
        (x / precision).round() * precision,
        (y / precision).round() * precision,
        (z / precision).round() * precision,
      );

  @override
  bool operator ==(Object other) =>
      other is Point3D && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'Point3D($x, $y, $z)';
}
