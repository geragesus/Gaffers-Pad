import 'package:flutter/foundation.dart';

/// Позиция в списке аренды оборудования.
///
/// Реализует требования 61.4, 61.5.
@immutable
class RentalItem {
  /// Идентификатор единицы оборудования
  final String equipmentId;

  /// Название оборудования
  final String name;

  /// Количество единиц
  final int quantity;

  /// Количество дней аренды
  final int rentalDays;

  /// Стоимость аренды за день (необязательно)
  final double? dailyRate;

  const RentalItem({
    required this.equipmentId,
    required this.name,
    required this.quantity,
    required this.rentalDays,
    this.dailyRate,
  });

  /// Вернуть копию с изменёнными полями
  RentalItem copyWith({
    String? equipmentId,
    String? name,
    int? quantity,
    int? rentalDays,
    double? dailyRate,
    bool clearDailyRate = false,
  }) =>
      RentalItem(
        equipmentId: equipmentId ?? this.equipmentId,
        name: name ?? this.name,
        quantity: quantity ?? this.quantity,
        rentalDays: rentalDays ?? this.rentalDays,
        dailyRate: clearDailyRate ? null : dailyRate ?? this.dailyRate,
      );

  /// Создать из JSON
  factory RentalItem.fromJson(Map<String, dynamic> json) => RentalItem(
        equipmentId: json['equipmentId'] as String,
        name: json['name'] as String,
        quantity: (json['quantity'] as num).toInt(),
        rentalDays: (json['rentalDays'] as num).toInt(),
        dailyRate: (json['dailyRate'] as num?)?.toDouble(),
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'equipmentId': equipmentId,
        'name': name,
        'quantity': quantity,
        'rentalDays': rentalDays,
        'dailyRate': dailyRate,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RentalItem &&
          runtimeType == other.runtimeType &&
          equipmentId == other.equipmentId &&
          name == other.name &&
          quantity == other.quantity &&
          rentalDays == other.rentalDays &&
          dailyRate == other.dailyRate;

  @override
  int get hashCode =>
      Object.hash(equipmentId, name, quantity, rentalDays, dailyRate);

  @override
  String toString() => 'RentalItem($name x$quantity, $rentalDays days)';
}
