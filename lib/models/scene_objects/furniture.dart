import 'package:flutter/foundation.dart';
import '../geometry/point.dart';
import '../geometry/dimensions.dart';

/// Мебель на сцене (Requirement 32)
@immutable
class Furniture {
  final String id;
  final String type; // стол, стул, диван и т.д.
  final String name;
  final Point position;
  final double rotation; // градусы
  final Dimensions size; // ширина x глубина в метрах
  /// Высота объекта в метрах (Этап 2; 0 = не задана, старые файлы).
  final double objectHeight;
  /// Заблокирована от перетаскивания на холсте (Этап 2).
  final bool locked;
  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;
  /// Stem модели каталога пака (см. CatalogEntry.id), если поставлена из каталога.
  final String? catalogStem;

  const Furniture({
    required this.id,
    required this.type,
    required this.name,
    required this.position,
    this.rotation = 0.0,
    required this.size,
    this.objectHeight = 0.0,
    this.locked = false,
    this.floorId,
    this.catalogStem,
  });

  Furniture copyWith({
    String? id,
    String? type,
    String? name,
    Point? position,
    double? rotation,
    Dimensions? size,
    double? objectHeight,
    bool? locked,
    String? floorId,
    String? catalogStem,
    bool clearFloorId = false,
  }) =>
      Furniture(
        id: id ?? this.id,
        type: type ?? this.type,
        name: name ?? this.name,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        size: size ?? this.size,
        objectHeight: objectHeight ?? this.objectHeight,
        locked: locked ?? this.locked,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        catalogStem: catalogStem ?? this.catalogStem,
      );

  factory Furniture.fromJson(Map<String, dynamic> json) => Furniture(
        id: json['id'] as String,
        type: json['type'] as String,
        name: json['name'] as String,
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num? ?? 0.0).toDouble(),
        size: Dimensions.fromJson(json['size'] as Map<String, dynamic>),
        objectHeight: (json['objectHeight'] as num? ?? 0.0).toDouble(),
        locked: json['locked'] as bool? ?? false,
        floorId: json['floorId'] as String?,
        catalogStem: json['catalogStem'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'name': name,
        'position': position.toJson(),
        'rotation': rotation,
        'size': size.toJson(),
        if (objectHeight != 0) 'objectHeight': objectHeight,
        if (locked) 'locked': true,
        if (floorId != null) 'floorId': floorId,
        if (catalogStem != null) 'catalogStem': catalogStem,
      };

  @override
  bool operator ==(Object other) => other is Furniture && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Furniture($id, $name)';
}
