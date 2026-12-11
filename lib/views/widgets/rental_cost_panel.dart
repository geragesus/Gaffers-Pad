import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/rental_list_generator.dart';
import '../../theme/app_theme.dart';

/// Провайдер цен аренды (название оборудования → цена в день).
final _rentalPricesProvider = StateProvider<Map<String, double>>((ref) => {});

/// Панель оценки стоимости аренды оборудования.
///
/// Реализует требования:
/// - 65.1–65.6: Ввод ставок аренды, расчёт итоговой стоимости,
///   поддержка нескольких валют, экспорт в Excel/PDF
class RentalCostPanel extends ConsumerStatefulWidget {
  const RentalCostPanel({super.key});

  @override
  ConsumerState<RentalCostPanel> createState() => _RentalCostPanelState();
}

class _RentalCostPanelState extends ConsumerState<RentalCostPanel> {
  String _currency = '₽';
  static const _currencies = ['₽', '\$', '€', '£'];

  @override
  Widget build(BuildContext context) {
    final prices = ref.watch(_rentalPricesProvider);
    final generator = ref.read(rentalListGeneratorProvider);
    final entries = generator.buildRentalList(pricePerDay: prices);

    final totalCost = entries.fold(0.0, (sum, e) => sum + e.totalPrice);
    final hasEntries = entries.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Заголовок и валюта ────────────────────────────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Оценка стоимости аренды',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            // Выбор валюты (Req 65.5)
            DropdownButton<String>(
              value: _currency,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: _currencies
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _currency = v);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (!hasEntries)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Нет оборудования в расписании.\n'
              'Добавьте шоты с приборами в производственный план.',
              style: TextStyle(fontSize: 11, color: Colors.white38),
              textAlign: TextAlign.center,
            ),
          )
        else ...[
          // ── Таблица оборудования с полями цены ───────────────────
          ...entries.map((entry) => _RentalRow(
                entry: entry,
                currency: _currency,
                currentPrice: prices[entry.name] ?? 0,
                onPriceChanged: (price) {
                  ref.read(_rentalPricesProvider.notifier).update(
                        (map) => {...map, entry.name: price},
                      );
                },
              )),

          const Divider(height: 16),

          // ── Итог ──────────────────────────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Итого:',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              Text(
                '${totalCost.toStringAsFixed(0)} $_currency',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // ── Кнопки экспорта (Req 65.4) ────────────────────────────
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _exportExcel(context, prices),
                  icon: const Icon(Icons.table_chart_outlined, size: 14),
                  label: const Text('Excel'),
                  style: OutlinedButton.styleFrom(
                    textStyle: const TextStyle(fontSize: 11),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _exportPdf(context, prices),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 14),
                  label: const Text('PDF'),
                  style: OutlinedButton.styleFrom(
                    textStyle: const TextStyle(fontSize: 11),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _exportExcel(
      BuildContext context, Map<String, double> prices) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Сохранить арендный список (Excel)',
      fileName: 'rental_list.xlsx',
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
    );
    if (path == null) return;

    try {
      await ref.read(rentalListGeneratorProvider).exportToExcel(
            path,
            pricePerDay: prices,
            currency: _currency,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Арендный список экспортирован в Excel'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
    }
  }

  Future<void> _exportPdf(
      BuildContext context, Map<String, double> prices) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Сохранить арендный список (PDF)',
      fileName: 'rental_list.pdf',
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (path == null) return;

    try {
      await ref.read(rentalListGeneratorProvider).exportToPdf(
            path,
            pricePerDay: prices,
            currency: _currency,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Арендный список экспортирован в PDF'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
    }
  }
}

/// Строка оборудования с полем ввода цены (Req 65.1–65.2).
class _RentalRow extends StatefulWidget {
  final RentalEntry entry;
  final String currency;
  final double currentPrice;
  final ValueChanged<double> onPriceChanged;

  const _RentalRow({
    required this.entry,
    required this.currency,
    required this.currentPrice,
    required this.onPriceChanged,
  });

  @override
  State<_RentalRow> createState() => _RentalRowState();
}

class _RentalRowState extends State<_RentalRow> {
  late final TextEditingController _priceCtrl;

  @override
  void initState() {
    super.initState();
    _priceCtrl = TextEditingController(
      text:
          widget.currentPrice > 0 ? widget.currentPrice.toStringAsFixed(0) : '',
    );
  }

  @override
  void dispose() {
    _priceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.entry.totalPrice;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Название оборудования
          Text(
            widget.entry.name,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              // Количество × дней
              Text(
                '${widget.entry.quantity} шт × ${widget.entry.rentalDays} дн',
                style: const TextStyle(fontSize: 10, color: Colors.white54),
              ),
              const Spacer(),
              // Поле ввода цены (Req 65.2)
              SizedBox(
                width: 80,
                child: TextField(
                  controller: _priceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    hintText: 'Цена',
                    suffixText: widget.currency,
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  style: const TextStyle(fontSize: 11),
                  onChanged: (v) {
                    final parsed = double.tryParse(v) ?? 0;
                    widget.onPriceChanged(parsed);
                  },
                ),
              ),
              const SizedBox(width: 8),
              // Итоговая стоимость строки
              SizedBox(
                width: 72,
                child: Text(
                  total > 0
                      ? '${total.toStringAsFixed(0)} ${widget.currency}'
                      : '—',
                  style: TextStyle(
                    fontSize: 11,
                    color: total > 0 ? AppTheme.info : AppTheme.textDisabled,
                    fontWeight: FontWeight.w500,
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
