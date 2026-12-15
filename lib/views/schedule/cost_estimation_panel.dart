import 'package:flutter/material.dart';

import '../../models/schedule/equipment_category.dart';
import '../../models/schedule/rental_item.dart';
import '../../models/schedule/rental_list.dart';
import '../../models/schedule/rental_rates.dart';
import '../../services/cost_estimator.dart';

/// Поддерживаемые валюты.
const _kCurrencies = ['USD', 'EUR', 'GBP', 'RUB', 'JPY', 'CNY', 'CAD'];

/// Символы валют для отображения.
const _kCurrencySymbols = {
  'USD': '\$',
  'EUR': '€',
  'GBP': '£',
  'RUB': '₽',
  'JPY': '¥',
  'CNY': '¥',
  'CAD': 'CA\$',
};

/// Панель оценки стоимости аренды оборудования.
///
/// Отображает таблицу позиций аренды с редактируемыми полями суточной
/// ставки, рассчитывает стоимость по каждой позиции и итоговые суммы.
///
/// Реализует требования 65.1–65.6.
class CostEstimationPanel extends StatefulWidget {
  /// Списки аренды по категориям.
  final List<RentalList> rentalLists;

  /// Текущие тарифы аренды.
  final RentalRates rates;

  /// Вызывается при изменении ставки для конкретного оборудования.
  final void Function(String equipmentId, double rate)? onRateChanged;

  /// Вызывается при смене валюты.
  final void Function(String currency)? onCurrencyChanged;

  const CostEstimationPanel({
    super.key,
    required this.rentalLists,
    required this.rates,
    this.onRateChanged,
    this.onCurrencyChanged,
  });

  @override
  State<CostEstimationPanel> createState() => _CostEstimationPanelState();
}

class _CostEstimationPanelState extends State<CostEstimationPanel> {
  late CostEstimator _estimator;

  /// Controllers for rate text fields, keyed by equipmentId.
  final Map<String, TextEditingController> _rateControllers = {};

  @override
  void initState() {
    super.initState();
    _estimator = const CostEstimator();
    _initControllers();
  }

  @override
  void didUpdateWidget(CostEstimationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rates != widget.rates ||
        oldWidget.rentalLists != widget.rentalLists) {
      _syncControllers();
    }
  }

  void _initControllers() {
    for (final list in widget.rentalLists) {
      for (final item in list.items) {
        if (!_rateControllers.containsKey(item.equipmentId)) {
          final rate = widget.rates.rateFor(item.equipmentId);
          _rateControllers[item.equipmentId] = TextEditingController(
            text: rate > 0 ? rate.toStringAsFixed(2) : '',
          );
        }
      }
    }
  }

  void _syncControllers() {
    // Add missing controllers for new items.
    for (final list in widget.rentalLists) {
      for (final item in list.items) {
        final existingCtrl = _rateControllers[item.equipmentId];
        final rate = widget.rates.rateFor(item.equipmentId);
        final rateText = rate > 0 ? rate.toStringAsFixed(2) : '';
        if (existingCtrl == null) {
          _rateControllers[item.equipmentId] =
              TextEditingController(text: rateText);
        } else if (existingCtrl.text != rateText) {
          // Only update if focus is not on this field.
          existingCtrl.text = rateText;
        }
      }
    }
    // Remove stale controllers.
    final allIds = widget.rentalLists
        .expand((l) => l.items)
        .map((i) => i.equipmentId)
        .toSet();
    final staleKeys =
        _rateControllers.keys.where((k) => !allIds.contains(k)).toList();
    for (final key in staleKeys) {
      _rateControllers.remove(key)?.dispose();
    }
  }

  @override
  void dispose() {
    for (final ctrl in _rateControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String _symbol(String currency) => _kCurrencySymbols[currency] ?? currency;

  @override
  Widget build(BuildContext context) {
    final totals = _estimator.calculateTotals(widget.rentalLists, widget.rates);
    final grandTotal = totals.values.fold(0.0, (sum, v) => sum + v);
    final sym = _symbol(widget.rates.currency);

    return Container(
      color: const Color(0xFF1E1E1E),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(sym, grandTotal),
          const Divider(height: 1, color: Color(0xFF3C3C3C)),
          Expanded(
            child: widget.rentalLists.isEmpty
                ? _buildEmptyState()
                : _buildListsContent(totals, sym),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(String sym, double grandTotal) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.calculate_outlined,
              size: 18, color: Color(0xFFFFB454)),
          const SizedBox(width: 8),
          const Text(
            'Оценка стоимости',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFFE0E0E0),
            ),
          ),
          const Spacer(),
          // Currency selector
          _CurrencyDropdown(
            value: widget.rates.currency,
            currencies: _kCurrencies,
            onChanged: widget.onCurrencyChanged,
          ),
          const SizedBox(width: 16),
          // Grand total
          _TotalChip(label: 'Итого', amount: grandTotal, symbol: sym),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.list_alt_outlined, size: 48, color: Color(0xFF555555)),
          SizedBox(height: 8),
          Text(
            'Нет позиций аренды',
            style: TextStyle(color: Color(0xFF666666), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildListsContent(Map<EquipmentCategory, double> totals, String sym) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final list in widget.rentalLists)
          _buildCategorySection(list, totals[list.category] ?? 0.0, sym),
      ],
    );
  }

  Widget _buildCategorySection(
      RentalList list, double categoryTotal, String sym) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CategoryHeader(
          category: list.category,
          total: categoryTotal,
          symbol: sym,
        ),
        _buildTableHeader(),
        ...list.items.map(
          (item) => _buildItemRow(item, sym),
        ),
        _buildCategoryFooter(categoryTotal, sym),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _buildTableHeader() {
    const headerStyle = TextStyle(
      fontSize: 10,
      color: Color(0xFF888888),
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
    );
    return Container(
      color: const Color(0xFF252525),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: const Row(
        children: [
          Expanded(flex: 4, child: Text('ОБОРУДОВАНИЕ', style: headerStyle)),
          SizedBox(
            width: 50,
            child: Text('КОЛ.', style: headerStyle, textAlign: TextAlign.right),
          ),
          SizedBox(
            width: 50,
            child: Text('ДНЕЙ', style: headerStyle, textAlign: TextAlign.right),
          ),
          SizedBox(
            width: 90,
            child: Text('СТАВКА/ДЕНЬ',
                style: headerStyle, textAlign: TextAlign.right),
          ),
          SizedBox(
            width: 80,
            child:
                Text('ИТОГО', style: headerStyle, textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }

  Widget _buildItemRow(RentalItem item, String sym) {
    final rate = widget.rates.rateFor(item.equipmentId);
    final itemCost = rate * item.quantity * item.rentalDays;
    final ctrl = _rateControllers[item.equipmentId];

    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Color(0xFF2C2C2C), width: 0.5),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              item.name,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFFD0D0D0),
              ),
            ),
          ),
          SizedBox(
            width: 50,
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Color(0xFF999999)),
            ),
          ),
          SizedBox(
            width: 50,
            child: Text(
              '${item.rentalDays}',
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, color: Color(0xFF999999)),
            ),
          ),
          SizedBox(
            width: 90,
            child: ctrl != null
                ? _RateField(
                    controller: ctrl,
                    symbol: sym,
                    onSubmitted: (value) {
                      final parsed = double.tryParse(value) ?? 0.0;
                      widget.onRateChanged?.call(item.equipmentId, parsed);
                    },
                  )
                : const SizedBox.shrink(),
          ),
          SizedBox(
            width: 80,
            child: Text(
              itemCost > 0 ? '$sym ${itemCost.toStringAsFixed(0)}' : '—',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                color: itemCost > 0
                    ? const Color(0xFFFFB454)
                    : const Color(0xFF555555),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFooter(double total, String sym) {
    return Container(
      color: const Color(0xFF252525),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Text(
            'Итого по категории: ',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFF888888),
            ),
          ),
          Text(
            total > 0 ? '$sym ${total.toStringAsFixed(2)}' : '—',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFFE0E0E0),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Helper widgets ────────────────────────────────────────────────────────────

/// Заголовок категории оборудования.
class _CategoryHeader extends StatelessWidget {
  final EquipmentCategory category;
  final double total;
  final String symbol;

  const _CategoryHeader({
    required this.category,
    required this.total,
    required this.symbol,
  });

  String get _categoryName {
    switch (category) {
      case EquipmentCategory.lighting:
        return 'Освещение';
      case EquipmentCategory.camera:
        return 'Камерное оборудование';
      case EquipmentCategory.grip:
        return 'Грипп';
      case EquipmentCategory.other:
        return 'Прочее';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF2A2A2A),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(_categoryIcon(), size: 16, color: const Color(0xFFFFB454)),
          const SizedBox(width: 8),
          Text(
            _categoryName,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFFE0E0E0),
            ),
          ),
        ],
      ),
    );
  }

  IconData _categoryIcon() {
    switch (category) {
      case EquipmentCategory.lighting:
        return Icons.light_mode_outlined;
      case EquipmentCategory.camera:
        return Icons.videocam_outlined;
      case EquipmentCategory.grip:
        return Icons.build_outlined;
      case EquipmentCategory.other:
        return Icons.devices_other_outlined;
    }
  }
}

/// Поле ввода суточной ставки аренды.
class _RateField extends StatelessWidget {
  final TextEditingController controller;
  final String symbol;
  final ValueChanged<String> onSubmitted;

  const _RateField({
    required this.controller,
    required this.symbol,
    required this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      onEditingComplete: () {
        onSubmitted(controller.text);
        FocusScope.of(context).unfocus();
      },
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.right,
      style: const TextStyle(
        fontSize: 12,
        color: Color(0xFFE0E0E0),
      ),
      decoration: InputDecoration(
        prefixText: '$symbol ',
        prefixStyle: const TextStyle(
          fontSize: 11,
          color: Color(0xFF888888),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFF3C3C3C)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFF3C3C3C)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFFFFB454)),
        ),
        filled: true,
        fillColor: const Color(0xFF1A1A1A),
      ),
    );
  }
}

/// Выпадающий список выбора валюты.
class _CurrencyDropdown extends StatelessWidget {
  final String value;
  final List<String> currencies;
  final ValueChanged<String>? onChanged;

  const _CurrencyDropdown({
    required this.value,
    required this.currencies,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButton<String>(
      value: currencies.contains(value) ? value : currencies.first,
      items: currencies
          .map((c) => DropdownMenuItem(
                value: c,
                child: Text(
                  c,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFE0E0E0),
                  ),
                ),
              ))
          .toList(),
      onChanged: onChanged != null ? (v) => onChanged!(v!) : null,
      dropdownColor: const Color(0xFF2C2C2C),
      underline: Container(height: 1, color: const Color(0xFF3C3C3C)),
      icon:
          const Icon(Icons.arrow_drop_down, size: 16, color: Color(0xFF888888)),
      style: const TextStyle(fontSize: 12, color: Color(0xFFE0E0E0)),
      isDense: true,
    );
  }
}

/// Чип отображения итоговой суммы.
class _TotalChip extends StatelessWidget {
  final String label;
  final double amount;
  final String symbol;

  const _TotalChip({
    required this.label,
    required this.amount,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1A3A5C),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFFFB454), width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(
              fontSize: 11,
              color: Color(0xFF888888),
            ),
          ),
          Text(
            amount > 0 ? '$symbol ${amount.toStringAsFixed(2)}' : '—',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFFFD9A0),
            ),
          ),
        ],
      ),
    );
  }
}
