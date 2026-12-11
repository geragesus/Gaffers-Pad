import 'package:flutter/foundation.dart';

/// Тип проёма
enum OpeningType {
  window, // Окно
  door,   // Дверь
}

/// Проём в стене (окно или дверь) (Requirement 3)
@immutable
class Opening {
  final String id;
  final String wallId;
  final double position;    // метры вдоль стены от начала
  final double width;       // метры
  final double height;      // метры
  final double sillHeight;  // метры (высота подоконника, для окон)
  final OpeningType type;
  /// Заблокирован от перетаскивания вдоль стены (Этап 2).
  final bool locked;

  const Opening({
    required this.id,
    required this.wallId,
    required this.position,
    required this.width,
    this.height = 2.0,
    this.sillHeight = 0.0,
    this.type = OpeningType.door,
    this.locked = false,
  });

  Opening copyWith({
    String? id,
    String? wallId,
    double? position,
    double? width,
    double? height,
    double? sillHeight,
    OpeningType? type,
    bool? locked,
  }) =>
      Opening(
        id: id ?? this.id,
        wallId: wallId ?? this.wallId,
        position: position ?? this.position,
        width: width ?? this.width,
        height: height ?? this.height,
        sillHeight: sillHeight ?? this.sillHeight,
        type: type ?? this.type,
        locked: locked ?? this.locked,
      );

  factory Opening.fromJson(Map<String, dynamic> json) => Opening(
        id: json['id'] as String,
        wallId: json['wallId'] as String,
        position: (json['position'] as num).toDouble(),
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        sillHeight: (json['sillHeight'] as num? ?? 0.0).toDouble(),
        type: OpeningType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => OpeningType.door,
        ),
        locked: json['locked'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'wallId': wallId,
        'position': position,
        'width': width,
        'height': height,
        'sillHeight': sillHeight,
        'type': type.name,
        if (locked) 'locked': true,
      };

  @override
  bool operator ==(Object other) => other is Opening && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'Opening($id, ${type.name}, ${width.toStringAsFixed(2)}м)';
}
