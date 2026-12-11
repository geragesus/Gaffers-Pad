import 'package:flutter/foundation.dart';

import 'equipment_availability.dart';
import 'shooting_day.dart';

/// Производственное расписание проекта.
///
/// Реализует требования 61.1–61.5.
@immutable
class ProductionSchedule {
  /// Список съёмочных дней
  final List<ShootingDay> days;

  /// Доступность оборудования по идентификатору
  final Map<String, EquipmentAvailability> availability;

  const ProductionSchedule({
    this.days = const [],
    this.availability = const {},
  });

  /// Создать пустое расписание
  factory ProductionSchedule.empty() => const ProductionSchedule();

  /// Вернуть копию с изменёнными полями
  ProductionSchedule copyWith({
    List<ShootingDay>? days,
    Map<String, EquipmentAvailability>? availability,
  }) =>
      ProductionSchedule(
        days: days ?? this.days,
        availability: availability ?? this.availability,
      );

  /// Создать из JSON
  factory ProductionSchedule.fromJson(Map<String, dynamic> json) =>
      ProductionSchedule(
        days: (json['days'] as List<dynamic>? ?? [])
            .map((e) => ShootingDay.fromJson(e as Map<String, dynamic>))
            .toList(),
        availability: (json['availability'] as Map<String, dynamic>? ?? {}).map(
          (key, value) => MapEntry(
            key,
            EquipmentAvailability.fromJson(
              value as Map<String, dynamic>,
            ),
          ),
        ),
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'days': days.map((d) => d.toJson()).toList(),
        'availability':
            availability.map((key, value) => MapEntry(key, value.toJson())),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductionSchedule &&
          runtimeType == other.runtimeType &&
          days == other.days &&
          availability == other.availability;

  @override
  int get hashCode => Object.hash(days, availability);

  @override
  String toString() => 'ProductionSchedule(${days.length} days)';
}
