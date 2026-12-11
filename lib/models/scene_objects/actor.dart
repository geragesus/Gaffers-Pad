import 'package:flutter/foundation.dart';
import '../geometry/point.dart';

/// Актёр на сцене (Requirement 5)
@immutable
class Actor {
  final String id;
  final String name;
  final Point position; // метры
  final double rotation; // градусы (0-360), направление взгляда
  final double height; // метры, по умолчанию 1.75
  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;

  const Actor({
    required this.id,
    this.name = 'Актёр',
    required this.position,
    this.rotation = 0.0,
    this.height = 1.75,
    this.floorId,
  });

  Actor copyWith({
    String? id,
    String? name,
    Point? position,
    double? rotation,
    double? height,
    String? floorId,
    bool clearFloorId = false,
  }) =>
      Actor(
        id: id ?? this.id,
        name: name ?? this.name,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        height: height ?? this.height,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
      );

  factory Actor.fromJson(Map<String, dynamic> json) => Actor(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Актёр',
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        floorId: json['floorId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'position': position.toJson(),
        'rotation': rotation,
        'height': height,
        if (floorId != null) 'floorId': floorId,
      };

  @override
  bool operator ==(Object other) => other is Actor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Actor($id, $name)';
}
