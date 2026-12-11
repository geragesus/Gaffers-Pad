import 'package:flutter/material.dart';
import '../geometry/point.dart';

/// Wall with exact dimensions (Requirement 2)
@immutable
class Wall {
  /// Unique wall identifier.
  final String id;

  /// Start point (meters).
  final Point start;

  /// End point (meters).
  final Point end;

  /// Wall height (meters, default 2.7m).
  final double height;

  /// Wall thickness (meters, default 0.1m).
  final double thickness;

  /// Surface reflectance coefficient (0.0=black, 1.0=mirror).
  ///
  /// Used by the photometric engine for reflected light calculation
  /// (Requirement 57.1-57.4).
  final double reflectance; // 0.0 - 1.0

  /// Wall color.
  final Color color;

  /// Material presets: name -> reflectance coefficient (Requirement 57.3).
  static const Map<String, double> materialPresets = {
    'white paint': 0.85,
    'light grey': 0.65,
    'mid grey': 0.50,
    'dark grey': 0.30,
    'black': 0.05,
    'wood': 0.40,
    'brick': 0.25,
    'concrete': 0.35,
    'mirror': 0.95,
  };

  /// Floor ID (null = visible on all floors).
  final String? floorId;

  /// Заблокирована от перетаскивания/редактирования на холсте (Этап 2).
  final bool locked;

  const Wall({
    required this.id,
    required this.start,
    required this.end,
    this.height = 2.7,
    this.thickness = 0.1,
    this.reflectance = 0.5,
    this.color = const Color(0xFF757575),
    this.floorId,
    this.locked = false,
  });

  /// Wall length in meters.
  double get length => start.distanceTo(end);

  /// Wall angle in degrees.
  double get angle => start.angleTo(end);

  /// Wall midpoint.
  Point get midpoint => Point((start.x + end.x) / 2, (start.y + end.y) / 2);

  /// Unit direction vector.
  Point get direction {
    final len = length;
    if (len == 0) return const Point(1, 0);
    return Point((end.x - start.x) / len, (end.y - start.y) / len);
  }

  /// Normal to the wall (perpendicular).
  Point get normal {
    final d = direction;
    return Point(-d.y, d.x);
  }

  /// Point on wall at given position along its length (0..length).
  Point pointAtPosition(double position) {
    final d = direction;
    return Point(start.x + d.x * position, start.y + d.y * position);
  }

  /// Return copy with modified fields.
  Wall copyWith({
    String? id,
    Point? start,
    Point? end,
    double? height,
    double? thickness,
    double? reflectance,
    Color? color,
    String? floorId,
    bool? locked,
    bool clearFloorId = false,
  }) =>
      Wall(
        id: id ?? this.id,
        start: start ?? this.start,
        end: end ?? this.end,
        height: height ?? this.height,
        thickness: thickness ?? this.thickness,
        reflectance: reflectance ?? this.reflectance,
        color: color ?? this.color,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        locked: locked ?? this.locked,
      );

  /// Deserialize from JSON.
  factory Wall.fromJson(Map<String, dynamic> json) => Wall(
        id: json['id'] as String,
        start: Point.fromJson(json['start'] as Map<String, dynamic>),
        end: Point.fromJson(json['end'] as Map<String, dynamic>),
        height: (json['height'] as num).toDouble(),
        thickness: (json['thickness'] as num).toDouble(),
        reflectance: (json['reflectance'] as num? ?? 0.5).toDouble(),
        color: Color(json['color'] as int? ?? 0xFF757575),
        floorId: json['floorId'] as String?,
        locked: json['locked'] as bool? ?? false,
      );

  /// Serialize to JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toJson(),
        'end': end.toJson(),
        'height': height,
        'thickness': thickness,
        'reflectance': reflectance,
        'color': color.toARGB32(),
        if (floorId != null) 'floorId': floorId,
        if (locked) 'locked': true,
      };

  @override
  bool operator ==(Object other) => other is Wall && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Wall($id, ${length.toStringAsFixed(2)}m)';
}