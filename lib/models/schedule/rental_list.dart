import 'package:flutter/foundation.dart';

import 'equipment_category.dart';
import 'rental_item.dart';

/// Список аренды оборудования для категории.
///
/// Реализует требования 61.4, 61.5.
@immutable
class RentalList {
  /// Категория оборудования
  final EquipmentCategory category;

  /// Позиции списка аренды
  final List<RentalItem> items;

  /// Количество дней подготовки
  final int prepDays;

  /// Количество съёмочных дней
  final int shootDays;

  /// Количество дней сворачивания
  final int wrapDays;

  /// Итоговая стоимость аренды
  final double totalCost;

  const RentalList({
    required this.category,
    required this.items,
    required this.prepDays,
    required this.shootDays,
    required this.wrapDays,
    required this.totalCost,
  });

  /// Вернуть копию с изменёнными полями
  RentalList copyWith({
    EquipmentCategory? category,
    List<RentalItem>? items,
    int? prepDays,
    int? shootDays,
    int? wrapDays,
    double? totalCost,
  }) =>
      RentalList(
        category: category ?? this.category,
        items: items ?? this.items,
        prepDays: prepDays ?? this.prepDays,
        shootDays: shootDays ?? this.shootDays,
        wrapDays: wrapDays ?? this.wrapDays,
        totalCost: totalCost ?? this.totalCost,
      );

  /// Создать из JSON
  factory RentalList.fromJson(Map<String, dynamic> json) => RentalList(
        category: EquipmentCategory.values.firstWhere(
          (e) => e.name == json['category'] as String,
          orElse: () => EquipmentCategory.other,
        ),
        items: (json['items'] as List<dynamic>? ?? [])
            .map((e) => RentalItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        prepDays: (json['prepDays'] as num? ?? 0).toInt(),
        shootDays: (json['shootDays'] as num? ?? 0).toInt(),
        wrapDays: (json['wrapDays'] as num? ?? 0).toInt(),
        totalCost: (json['totalCost'] as num? ?? 0.0).toDouble(),
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'category': category.name,
        'items': items.map((e) => e.toJson()).toList(),
        'prepDays': prepDays,
        'shootDays': shootDays,
        'wrapDays': wrapDays,
        'totalCost': totalCost,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RentalList &&
          runtimeType == other.runtimeType &&
          category == other.category &&
          items == other.items &&
          prepDays == other.prepDays &&
          shootDays == other.shootDays &&
          wrapDays == other.wrapDays &&
          totalCost == other.totalCost;

  @override
  int get hashCode =>
      Object.hash(category, items, prepDays, shootDays, wrapDays, totalCost);

  @override
  String toString() =>
      'RentalList(${category.name}, ${items.length} items, \$$totalCost)';
}
