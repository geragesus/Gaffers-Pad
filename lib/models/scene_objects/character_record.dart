import 'package:flutter/material.dart';

/// Запись персонажа (R5, C1): параметры внешности на базе единой модели.
/// Связь с актёром сцены — по [actorId].
class CharacterRecord {
  final String id;
  final String name;
  final String gender; // 'm' | 'f'
  final String ageGroup; // child | teen | adult | elderly
  final double height; // метры
  final String build; // slim | normal | muscular | full
  final int skinColor; // ARGB
  final int hairColor;
  final int topColor;
  final int bottomColor;
  final int shoeColor;
  final String? actorId;

  const CharacterRecord({
    required this.id,
    required this.name,
    this.gender = 'f',
    this.ageGroup = 'adult',
    this.height = 1.7,
    this.build = 'normal',
    this.skinColor = 0xFFD9A986,
    this.hairColor = 0xFF4A3423,
    this.topColor = 0xFF3355AA,
    this.bottomColor = 0xFF2B2E33,
    this.shoeColor = 0xFF1A1A1A,
    this.actorId,
  });

  CharacterRecord copyWith({
    String? name,
    String? gender,
    String? ageGroup,
    double? height,
    String? build,
    int? skinColor,
    int? hairColor,
    int? topColor,
    int? bottomColor,
    int? shoeColor,
    String? actorId,
    bool clearActorId = false,
  }) =>
      CharacterRecord(
        id: id,
        name: name ?? this.name,
        gender: gender ?? this.gender,
        ageGroup: ageGroup ?? this.ageGroup,
        height: height ?? this.height,
        build: build ?? this.build,
        skinColor: skinColor ?? this.skinColor,
        hairColor: hairColor ?? this.hairColor,
        topColor: topColor ?? this.topColor,
        bottomColor: bottomColor ?? this.bottomColor,
        shoeColor: shoeColor ?? this.shoeColor,
        actorId: clearActorId ? null : actorId ?? this.actorId,
      );

  /// Тон для 3D (C1: единая модель — общий оттенок от цвета верха).
  Color get tintColor => Color(topColor);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'gender': gender,
        'ageGroup': ageGroup,
        'height': height,
        'build': build,
        'skinColor': skinColor,
        'hairColor': hairColor,
        'topColor': topColor,
        'bottomColor': bottomColor,
        'shoeColor': shoeColor,
        if (actorId != null) 'actorId': actorId,
      };

  factory CharacterRecord.fromJson(Map<String, dynamic> json) =>
      CharacterRecord(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Персонаж',
        gender: json['gender'] as String? ?? 'f',
        ageGroup: json['ageGroup'] as String? ?? 'adult',
        height: (json['height'] as num? ?? 1.7).toDouble(),
        build: json['build'] as String? ?? 'normal',
        skinColor: (json['skinColor'] as num? ?? 0xFFD9A986).toInt(),
        hairColor: (json['hairColor'] as num? ?? 0xFF4A3423).toInt(),
        topColor: (json['topColor'] as num? ?? 0xFF3355AA).toInt(),
        bottomColor: (json['bottomColor'] as num? ?? 0xFF2B2E33).toInt(),
        shoeColor: (json['shoeColor'] as num? ?? 0xFF1A1A1A).toInt(),
        actorId: json['actorId'] as String?,
      );

  @override
  bool operator ==(Object other) =>
      other is CharacterRecord &&
      id == other.id &&
      name == other.name &&
      gender == other.gender &&
      ageGroup == other.ageGroup &&
      height == other.height &&
      build == other.build &&
      skinColor == other.skinColor &&
      hairColor == other.hairColor &&
      topColor == other.topColor &&
      bottomColor == other.bottomColor &&
      shoeColor == other.shoeColor &&
      actorId == other.actorId;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        gender,
        ageGroup,
        height,
        build,
        skinColor,
        hairColor,
        topColor,
        bottomColor,
        shoeColor,
        actorId,
      );
}
