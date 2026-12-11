import 'package:flutter/foundation.dart';
import '../geometry/point.dart';

/// Тип флага/сетки
enum FlagType {
  solidFlag, // Сплошной флаг (блокирует свет полностью)
  singleNet, // Одинарная сетка (1 стоп)
  doubleNet, // Двойная сетка (2 стопа)
  silkDiff, // Шёлковый диффузор
}

extension FlagTypeExtension on FlagType {
  /// Коэффициент пропускания (0 = полная блокировка, 1 = без изменений)
  double get transmission {
    switch (this) {
      case FlagType.solidFlag:
        return 0.0;
      case FlagType.singleNet:
        return 0.5;
      case FlagType.doubleNet:
        return 0.25;
      case FlagType.silkDiff:
        return 0.7;
    }
  }

  String get displayName {
    switch (this) {
      case FlagType.solidFlag:
        return 'Флаг';
      case FlagType.singleNet:
        return 'Сетка 1x';
      case FlagType.doubleNet:
        return 'Сетка 2x';
      case FlagType.silkDiff:
        return 'Шёлк';
    }
  }
}

/// Флаг или сетка для управления светом (Requirement 42).
@immutable
class Flag {
  final String id;
  final Point position;
  final double rotation; // градусы
  final double width; // метры
  final double height; // метры
  final FlagType type;

  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;

  const Flag({
    required this.id,
    required this.position,
    this.rotation = 0.0,
    this.width = 1.2,
    this.height = 1.2,
    this.type = FlagType.solidFlag,
    this.floorId,
  });

  Flag copyWith({
    String? id,
    Point? position,
    double? rotation,
    double? width,
    double? height,
    FlagType? type,
    String? floorId,
    bool clearFloorId = false,
  }) =>
      Flag(
        id: id ?? this.id,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        width: width ?? this.width,
        height: height ?? this.height,
        type: type ?? this.type,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
      );

  factory Flag.fromJson(Map<String, dynamic> json) => Flag(
        id: json['id'] as String,
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        type: FlagType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => FlagType.solidFlag,
        ),
        floorId: json['floorId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'position': position.toJson(),
        'rotation': rotation,
        'width': width,
        'height': height,
        'type': type.name,
        if (floorId != null) 'floorId': floorId,
      };

  @override
  bool operator ==(Object other) => other is Flag && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
