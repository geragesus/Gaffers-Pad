import 'package:flutter/foundation.dart';

/// Уровень серьёзности конфликта оборудования.
///
/// Реализует требования 66.4, 71.3.
enum ConflictSeverity {
  /// Предупреждение: требуемое количество превышает доступное, но не более чем в 2 раза.
  warning,

  /// Критический: требуемое количество превышает доступное более чем в 2 раза.
  critical,
}

/// Конфликт оборудования — ситуация, когда суммарное требуемое количество
/// единицы оборудования на съёмочный день превышает доступное.
///
/// Реализует требования 66.1–66.4, 71.1–71.5.
@immutable
class EquipmentConflict {
  /// Идентификатор оборудования.
  final String equipmentId;

  /// Название оборудования.
  final String equipmentName;

  /// Дата съёмочного дня, в который возникает конфликт.
  final DateTime date;

  /// Идентификаторы шотов, которым требуется данное оборудование одновременно.
  final List<String> conflictingShotIds;

  /// Суммарное требуемое количество единиц оборудования.
  final int requiredQuantity;

  /// Максимально доступное количество единиц оборудования.
  final int availableQuantity;

  /// Уровень серьёзности конфликта.
  final ConflictSeverity severity;

  const EquipmentConflict({
    required this.equipmentId,
    required this.equipmentName,
    required this.date,
    required this.conflictingShotIds,
    required this.requiredQuantity,
    required this.availableQuantity,
    required this.severity,
  });

  /// Вернуть копию с изменёнными полями.
  EquipmentConflict copyWith({
    String? equipmentId,
    String? equipmentName,
    DateTime? date,
    List<String>? conflictingShotIds,
    int? requiredQuantity,
    int? availableQuantity,
    ConflictSeverity? severity,
  }) =>
      EquipmentConflict(
        equipmentId: equipmentId ?? this.equipmentId,
        equipmentName: equipmentName ?? this.equipmentName,
        date: date ?? this.date,
        conflictingShotIds: conflictingShotIds ?? this.conflictingShotIds,
        requiredQuantity: requiredQuantity ?? this.requiredQuantity,
        availableQuantity: availableQuantity ?? this.availableQuantity,
        severity: severity ?? this.severity,
      );

  /// Создать из JSON.
  factory EquipmentConflict.fromJson(Map<String, dynamic> json) =>
      EquipmentConflict(
        equipmentId: json['equipmentId'] as String,
        equipmentName: json['equipmentName'] as String,
        date: DateTime.parse(json['date'] as String),
        conflictingShotIds: (json['conflictingShotIds'] as List<dynamic>)
            .map((e) => e as String)
            .toList(),
        requiredQuantity: (json['requiredQuantity'] as num).toInt(),
        availableQuantity: (json['availableQuantity'] as num).toInt(),
        severity: ConflictSeverity.values.firstWhere(
          (e) => e.name == json['severity'],
          orElse: () => ConflictSeverity.warning,
        ),
      );

  /// Сериализовать в JSON.
  Map<String, dynamic> toJson() => {
        'equipmentId': equipmentId,
        'equipmentName': equipmentName,
        'date': date.toIso8601String(),
        'conflictingShotIds': conflictingShotIds,
        'requiredQuantity': requiredQuantity,
        'availableQuantity': availableQuantity,
        'severity': severity.name,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EquipmentConflict &&
          runtimeType == other.runtimeType &&
          equipmentId == other.equipmentId &&
          date == other.date;

  @override
  int get hashCode => Object.hash(equipmentId, date);

  @override
  String toString() =>
      'EquipmentConflict($equipmentName, ${date.toString().substring(0, 10)}, '
      'req=$requiredQuantity, avail=$availableQuantity, $severity)';
}
