import 'package:flutter/foundation.dart';

/// Тарифы аренды оборудования.
///
/// Хранит дневные ставки для каждой единицы оборудования
/// и выбранную валюту.
///
/// Реализует требования 65.1–65.5.
@immutable
class RentalRates {
  /// Ставки аренды: equipmentId → дневная ставка.
  final Map<String, double> rates;

  /// Код валюты (например, "USD", "EUR", "RUB").
  final String currency;

  const RentalRates({
    this.rates = const {},
    this.currency = 'USD',
  });

  /// Получить ставку для конкретного оборудования.
  /// Возвращает 0.0, если ставка не задана.
  double rateFor(String equipmentId) => rates[equipmentId] ?? 0.0;

  /// Вернуть копию с изменёнными полями.
  RentalRates copyWith({
    Map<String, double>? rates,
    String? currency,
  }) =>
      RentalRates(
        rates: rates ?? this.rates,
        currency: currency ?? this.currency,
      );

  /// Вернуть копию с обновлённой ставкой для одного оборудования.
  RentalRates withRate(String equipmentId, double rate) => copyWith(
        rates: {...rates, equipmentId: rate},
      );

  /// Создать из JSON.
  factory RentalRates.fromJson(Map<String, dynamic> json) => RentalRates(
        rates: (json['rates'] as Map<String, dynamic>? ?? {}).map(
          (key, value) => MapEntry(key, (value as num).toDouble()),
        ),
        currency: json['currency'] as String? ?? 'USD',
      );

  /// Сериализовать в JSON.
  Map<String, dynamic> toJson() => {
        'rates': rates,
        'currency': currency,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RentalRates &&
          runtimeType == other.runtimeType &&
          currency == other.currency &&
          _mapsEqual(rates, other.rates);

  @override
  int get hashCode => Object.hash(currency, Object.hashAll(rates.entries));

  @override
  String toString() =>
      'RentalRates(${rates.length} entries, currency: $currency)';

  static bool _mapsEqual(Map<String, double> a, Map<String, double> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }
}
