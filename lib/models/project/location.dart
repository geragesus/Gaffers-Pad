import 'package:flutter/foundation.dart';

import '../scene_objects/wall.dart';
import '../scene_objects/opening.dart';
import '../scene_objects/furniture.dart';

/// Локация — шаблон геометрии помещения.
///
/// Хранит стены, проёмы и мебель без осветительного оборудования.
/// Реализует требования 30.1–30.5.
@immutable
class Location {
  final String id;
  final String name;
  final String description;
  final List<String> tags;
  final List<Wall> walls;
  final List<Opening> openings;
  final List<Furniture> furniture;
  final DateTime createdAt;

  const Location({
    required this.id,
    required this.name,
    this.description = '',
    this.tags = const [],
    this.walls = const [],
    this.openings = const [],
    this.furniture = const [],
    required this.createdAt,
  });

  Location copyWith({
    String? id,
    String? name,
    String? description,
    List<String>? tags,
    List<Wall>? walls,
    List<Opening>? openings,
    List<Furniture>? furniture,
    DateTime? createdAt,
  }) =>
      Location(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        tags: tags ?? this.tags,
        walls: walls ?? this.walls,
        openings: openings ?? this.openings,
        furniture: furniture ?? this.furniture,
        createdAt: createdAt ?? this.createdAt,
      );

  factory Location.fromJson(Map<String, dynamic> json) => Location(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        tags: (json['tags'] as List<dynamic>? ?? [])
            .map((e) => e as String)
            .toList(),
        walls: (json['walls'] as List<dynamic>? ?? [])
            .map((e) => Wall.fromJson(e as Map<String, dynamic>))
            .toList(),
        openings: (json['openings'] as List<dynamic>? ?? [])
            .map((e) => Opening.fromJson(e as Map<String, dynamic>))
            .toList(),
        furniture: (json['furniture'] as List<dynamic>? ?? [])
            .map((e) => Furniture.fromJson(e as Map<String, dynamic>))
            .toList(),
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'tags': tags,
        'walls': walls.map((w) => w.toJson()).toList(),
        'openings': openings.map((o) => o.toJson()).toList(),
        'furniture': furniture.map((f) => f.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  @override
  bool operator ==(Object other) => other is Location && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
