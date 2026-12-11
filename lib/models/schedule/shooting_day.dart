import 'package:flutter/foundation.dart';

/// Съёмочный день производственного расписания.
///
/// Реализует требования 61.1, 61.2, 61.3.
@immutable
class ShootingDay {
  /// Дата съёмочного дня
  final DateTime date;

  /// Название локации
  final String location;

  /// Список идентификаторов кадров (shot IDs)
  final List<String> shotIds;

  /// Ожидаемая продолжительность в часах
  final double estimatedDuration;

  const ShootingDay({
    required this.date,
    required this.location,
    required this.shotIds,
    required this.estimatedDuration,
  });

  /// Вернуть копию с изменёнными полями
  ShootingDay copyWith({
    DateTime? date,
    String? location,
    List<String>? shotIds,
    double? estimatedDuration,
  }) =>
      ShootingDay(
        date: date ?? this.date,
        location: location ?? this.location,
        shotIds: shotIds ?? this.shotIds,
        estimatedDuration: estimatedDuration ?? this.estimatedDuration,
      );

  /// Создать из JSON
  factory ShootingDay.fromJson(Map<String, dynamic> json) => ShootingDay(
        date: DateTime.parse(json['date'] as String),
        location: json['location'] as String,
        shotIds: (json['shotIds'] as List<dynamic>? ?? [])
            .map((e) => e as String)
            .toList(),
        estimatedDuration:
            (json['estimatedDuration'] as num? ?? 0.0).toDouble(),
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'location': location,
        'shotIds': shotIds,
        'estimatedDuration': estimatedDuration,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShootingDay &&
          runtimeType == other.runtimeType &&
          date == other.date &&
          location == other.location &&
          shotIds == other.shotIds &&
          estimatedDuration == other.estimatedDuration;

  @override
  int get hashCode => Object.hash(date, location, shotIds, estimatedDuration);

  @override
  String toString() =>
      'ShootingDay($location, ${date.toIso8601String()}, ${shotIds.length} shots)';
}
