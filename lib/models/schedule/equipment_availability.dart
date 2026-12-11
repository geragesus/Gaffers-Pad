import 'package:flutter/foundation.dart';

/// Доступность единицы оборудования в указанный период.
///
/// Используется в [ProductionSchedule] для отслеживания конфликтов.
@immutable
class EquipmentAvailability {
  /// Идентификатор оборудования
  final String equipmentId;

  /// Список дат, когда оборудование недоступно (ISO 8601)
  final List<DateTime> unavailableDates;

  /// Максимальное доступное количество единиц
  final int maxQuantity;

  const EquipmentAvailability({
    required this.equipmentId,
    this.unavailableDates = const [],
    this.maxQuantity = 1,
  });

  /// Вернуть копию с изменёнными полями
  EquipmentAvailability copyWith({
    String? equipmentId,
    List<DateTime>? unavailableDates,
    int? maxQuantity,
  }) =>
      EquipmentAvailability(
        equipmentId: equipmentId ?? this.equipmentId,
        unavailableDates: unavailableDates ?? this.unavailableDates,
        maxQuantity: maxQuantity ?? this.maxQuantity,
      );

  /// Создать из JSON
  factory EquipmentAvailability.fromJson(Map<String, dynamic> json) =>
      EquipmentAvailability(
        equipmentId: json['equipmentId'] as String,
        unavailableDates: (json['unavailableDates'] as List<dynamic>? ?? [])
            .map((e) => DateTime.parse(e as String))
            .toList(),
        maxQuantity: (json['maxQuantity'] as num? ?? 1).toInt(),
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'equipmentId': equipmentId,
        'unavailableDates':
            unavailableDates.map((d) => d.toIso8601String()).toList(),
        'maxQuantity': maxQuantity,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EquipmentAvailability &&
          runtimeType == other.runtimeType &&
          equipmentId == other.equipmentId &&
          unavailableDates == other.unavailableDates &&
          maxQuantity == other.maxQuantity;

  @override
  int get hashCode => Object.hash(equipmentId, unavailableDates, maxQuantity);

  @override
  String toString() => 'EquipmentAvailability($equipmentId, max=$maxQuantity)';
}
