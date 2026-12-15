import 'package:flutter/foundation.dart';
import '../geometry/point.dart';
import '../geometry/dimensions.dart';

/// Стойка для осветительного оборудования (Requirement 26)
@immutable
class Stand {
  final String id;
  final String type; // c-stand, combo, baby, junior и т.д.
  final Point position;
  final double currentHeight; // метры
  final double maxHeight; // метры
  final double minHeight; // метры
  final Dimensions footprint; // размер основания
  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;
  /// Stem модели каталога пака, если стойка поставлена из каталога.
  final String? catalogStem;

  const Stand({
    required this.id,
    required this.type,
    required this.position,
    required this.currentHeight,
    required this.maxHeight,
    required this.minHeight,
    required this.footprint,
    this.floorId,
    this.catalogStem,
  });

  Stand copyWith({
    String? id,
    String? type,
    Point? position,
    double? currentHeight,
    double? maxHeight,
    double? minHeight,
    Dimensions? footprint,
    String? floorId,
    String? catalogStem,
    bool clearFloorId = false,
  }) =>
      Stand(
        id: id ?? this.id,
        type: type ?? this.type,
        position: position ?? this.position,
        currentHeight: currentHeight ?? this.currentHeight,
        maxHeight: maxHeight ?? this.maxHeight,
        minHeight: minHeight ?? this.minHeight,
        footprint: footprint ?? this.footprint,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        catalogStem: catalogStem ?? this.catalogStem,
      );

  factory Stand.fromJson(Map<String, dynamic> json) => Stand(
        id: json['id'] as String,
        type: json['type'] as String,
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        currentHeight: (json['currentHeight'] as num).toDouble(),
        maxHeight: (json['maxHeight'] as num).toDouble(),
        minHeight: (json['minHeight'] as num).toDouble(),
        footprint:
            Dimensions.fromJson(json['footprint'] as Map<String, dynamic>),
        floorId: json['floorId'] as String?,
        catalogStem: json['catalogStem'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'position': position.toJson(),
        'currentHeight': currentHeight,
        'maxHeight': maxHeight,
        'minHeight': minHeight,
        'footprint': footprint.toJson(),
        if (floorId != null) 'floorId': floorId,
        if (catalogStem != null) 'catalogStem': catalogStem,
      };

  @override
  bool operator ==(Object other) => other is Stand && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Stand($id, $type, $currentHeightм)';
}
