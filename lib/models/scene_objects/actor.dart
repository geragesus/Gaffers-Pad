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
  /// Вариант 3D-модели: 'm' (мужчина) или 'f' (женщина); старые файлы — 'm'.
  final String modelVariant;
  /// Связанный персонаж (R5, C1), null — без персонажа.
  final String? characterId;
  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;
  /// Stem модели каталога пака (актёр из каталога; 3D — GLB вместо манекена).
  final String? catalogStem;
  /// Гардероб из каталога (stems): вещи надеваются на модель в 3D (Фаза F).
  final List<String> wardrobeStems;

  const Actor({
    required this.id,
    this.name = 'Актёр',
    required this.position,
    this.rotation = 0.0,
    this.height = 1.75,
    this.modelVariant = 'm',
    this.characterId,
    this.floorId,
    this.catalogStem,
    this.wardrobeStems = const [],
  });

  Actor copyWith({
    String? id,
    String? name,
    Point? position,
    double? rotation,
    double? height,
    String? modelVariant,
    String? characterId,
    bool clearCharacterId = false,
    String? floorId,
    String? catalogStem,
    List<String>? wardrobeStems,
    bool clearFloorId = false,
  }) =>
      Actor(
        id: id ?? this.id,
        name: name ?? this.name,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        height: height ?? this.height,
        modelVariant: modelVariant ?? this.modelVariant,
        characterId:
            clearCharacterId ? null : characterId ?? this.characterId,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        catalogStem: catalogStem ?? this.catalogStem,
        wardrobeStems: wardrobeStems ?? this.wardrobeStems,
      );

  factory Actor.fromJson(Map<String, dynamic> json) => Actor(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Актёр',
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        modelVariant: json['model'] as String? ?? 'm',
        characterId: json['characterId'] as String?,
        floorId: json['floorId'] as String?,
        catalogStem: json['catalogStem'] as String?,
        wardrobeStems: ((json['wardrobeStems'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'position': position.toJson(),
        'rotation': rotation,
        'height': height,
        if (modelVariant != 'm') 'model': modelVariant,
        if (characterId != null) 'characterId': characterId,
        if (floorId != null) 'floorId': floorId,
        if (catalogStem != null) 'catalogStem': catalogStem,
        if (wardrobeStems.isNotEmpty) 'wardrobeStems': wardrobeStems,
      };

  @override
  bool operator ==(Object other) => other is Actor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Actor($id, $name)';
}
