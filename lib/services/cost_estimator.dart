import '../models/schedule/equipment_category.dart';
import '../models/schedule/rental_list.dart';
import '../models/schedule/rental_rates.dart';

/// Сервис оценки стоимости аренды оборудования.
///
/// Реализует требования 65.1–65.6.
class CostEstimator {
  const CostEstimator();

  /// Рассчитать стоимость аренды для одного списка.
  ///
  /// Стоимость позиции = dailyRate × quantity × rentalDays (Req 65.2).
  /// Итог = сумма стоимостей всех позиций (Req 65.3).
  /// Возвращает обновлённый [RentalList] с заполненным [RentalList.totalCost].
  RentalList calculateCost(RentalList list, RentalRates rates) {
    double total = 0.0;
    final updatedItems = list.items.map((item) {
      final rate = rates.rateFor(item.equipmentId);
      final itemCost = rate * item.quantity * item.rentalDays;
      total += itemCost;
      // Persist the resolved rate on the item so the UI can display it.
      return item.copyWith(dailyRate: rate);
    }).toList();

    return list.copyWith(
      items: updatedItems,
      totalCost: total,
    );
  }

  /// Рассчитать суммарные стоимости для всех списков аренды.
  ///
  /// Возвращает Map<EquipmentCategory, double> — итог по каждой категории
  /// (Req 65.3).
  Map<EquipmentCategory, double> calculateTotals(
    List<RentalList> lists,
    RentalRates rates,
  ) {
    final totals = <EquipmentCategory, double>{};
    for (final list in lists) {
      final calculated = calculateCost(list, rates);
      totals[list.category] =
          (totals[list.category] ?? 0.0) + calculated.totalCost;
    }
    return totals;
  }

  /// Конвертировать сумму из одной валюты в другую.
  ///
  /// [exchangeRates] — курсы относительно базовой валюты (USD).
  /// Например: {'EUR': 0.92, 'RUB': 90.0, 'USD': 1.0}.
  ///
  /// Реализует требование 65.5.
  double convertCurrency(
    double amount,
    String fromCurrency,
    String toCurrency,
    Map<String, double> exchangeRates,
  ) {
    if (fromCurrency == toCurrency) return amount;

    final fromRate = exchangeRates[fromCurrency] ?? 1.0;
    final toRate = exchangeRates[toCurrency] ?? 1.0;

    // Конвертируем через базовую валюту (USD): amount / fromRate * toRate
    if (fromRate == 0) return 0.0;
    return amount / fromRate * toRate;
  }
}
