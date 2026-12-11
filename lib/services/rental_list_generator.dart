import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'excel_exporter.dart';
import 'production_schedule.dart';

/// Запись арендного списка с расчётом стоимости.
class RentalEntry {
  /// Название оборудования.
  final String name;

  /// Количество единиц.
  final int quantity;

  /// Количество дней аренды (Req 62.4).
  final int rentalDays;

  /// Цена за единицу в день.
  final double pricePerDay;

  /// Итоговая стоимость (quantity × rentalDays × pricePerDay).
  double get totalPrice => quantity * rentalDays * pricePerDay;

  const RentalEntry({
    required this.name,
    required this.quantity,
    required this.rentalDays,
    this.pricePerDay = 0,
  });
}

/// Генератор арендного списка оборудования.
///
/// Реализует требования:
/// - 62.1–62.6: Генерация списка уникального оборудования
/// - 63.1–63.6: Отдельные списки для освещения и камер
/// - 64.1–64.6: Расчёт суммарных потребностей
/// - 65.1–65.6: Оценка стоимости аренды
class RentalListGenerator {
  final Ref _ref;

  RentalListGenerator(this._ref);

  /// Построить арендный список из производственного расписания (Req 62.1–62.6).
  ///
  /// Анализирует все шоты расписания, собирает уникальное оборудование
  /// с максимальным одновременным количеством по дням.
  List<RentalEntry> buildRentalList({
    Map<String, double> pricePerDay = const {},
  }) {
    final schedule = _ref.read(productionScheduleProvider);

    // Считаем максимальное одновременное использование (Req 62.2, 64.1)
    final maxQuantity = <String, int>{};
    final rentalDaysMap = <String, int>{};

    for (final day in schedule.days) {
      // Количество каждого оборудования в этот день
      final dayCount = <String, int>{};
      for (final shot in day.shots) {
        for (final fixture in shot.sceneState.fixtures) {
          final key = '${fixture.manufacturer} ${fixture.model}'.trim();
          dayCount[key] = (dayCount[key] ?? 0) + 1;
        }
        for (final stand in shot.sceneState.stands) {
          final key = stand.type;
          dayCount[key] = (dayCount[key] ?? 0) + 1;
        }
      }
      // Обновляем максимумы и дни использования
      for (final entry in dayCount.entries) {
        if ((maxQuantity[entry.key] ?? 0) < entry.value) {
          maxQuantity[entry.key] = entry.value;
        }
        rentalDaysMap[entry.key] = (rentalDaysMap[entry.key] ?? 0) + 1;
      }
    }

    // Общий диапазон дней расписания (Req 62.4)
    final totalDays = schedule.days.isEmpty ? 1 : schedule.days.length;

    return maxQuantity.entries.map((e) {
      return RentalEntry(
        name: e.key,
        quantity: e.value,
        rentalDays: rentalDaysMap[e.key] ?? totalDays,
        pricePerDay: pricePerDay[e.key] ?? 0,
      );
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Экспортировать арендный список в PDF (Req 65.3).
  Future<void> exportToPdf(
    String filePath, {
    Map<String, double> pricePerDay = const {},
    String currency = '₽',
  }) async {
    final entries = buildRentalList(pricePerDay: pricePerDay);
    final schedule = _ref.read(productionScheduleProvider);
    final date = DateTime.now().toString().substring(0, 10);

    final totalCost = entries.fold(0.0, (sum, e) => sum + e.totalPrice);

    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Заголовок
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Арендный список оборудования',
                  style: pw.TextStyle(
                      fontSize: 16, fontWeight: pw.FontWeight.bold),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(schedule.projectName,
                        style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('Дата: $date',
                        style: const pw.TextStyle(
                            fontSize: 9, color: PdfColors.grey700)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 4),
            pw.Divider(),
            pw.SizedBox(height: 8),

            // Таблица оборудования
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: {
                0: const pw.FlexColumnWidth(3),
                1: const pw.FlexColumnWidth(1),
                2: const pw.FlexColumnWidth(1),
                3: const pw.FlexColumnWidth(1.5),
                4: const pw.FlexColumnWidth(1.5),
              },
              children: [
                // Заголовки таблицы
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                  children: [
                    'Оборудование',
                    'Кол-во',
                    'Дней',
                    'Цена/день',
                    'Итого',
                  ]
                      .map((h) => pw.Padding(
                            padding: const pw.EdgeInsets.all(5),
                            child: pw.Text(
                              h,
                              style: pw.TextStyle(
                                  fontSize: 9, fontWeight: pw.FontWeight.bold),
                            ),
                          ))
                      .toList(),
                ),
                // Строки данных
                ...entries.map((e) => pw.TableRow(
                      children: [
                        e.name,
                        '${e.quantity}',
                        '${e.rentalDays}',
                        e.pricePerDay > 0
                            ? '${e.pricePerDay.toStringAsFixed(0)} $currency'
                            : '—',
                        e.totalPrice > 0
                            ? '${e.totalPrice.toStringAsFixed(0)} $currency'
                            : '—',
                      ]
                          .map((v) => pw.Padding(
                                padding: const pw.EdgeInsets.all(5),
                                child: pw.Text(v,
                                    style: const pw.TextStyle(fontSize: 9)),
                              ))
                          .toList(),
                    )),
              ],
            ),

            pw.SizedBox(height: 12),

            // Итог
            if (totalCost > 0)
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Text(
                  'Итого: ${totalCost.toStringAsFixed(0)} $currency',
                  style: pw.TextStyle(
                      fontSize: 12, fontWeight: pw.FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );

    await File(filePath).writeAsBytes(await pdf.save());
  }

  /// Экспортировать арендный список в Excel (Req 65.4).
  Future<void> exportToExcel(
    String filePath, {
    Map<String, double> pricePerDay = const {},
    String currency = '₽',
  }) async {
    final entries = buildRentalList(pricePerDay: pricePerDay);
    final rentalMap = {for (final e in entries) e.name: e.quantity};
    final maxDays = entries.isEmpty
        ? 1
        : entries.map((e) => e.rentalDays).reduce((a, b) => a > b ? a : b);

    await _ref.read(excelExporterProvider).exportRentalList(
          filePath,
          rentalMap,
          rentalDays: maxDays,
          pricePerDay: pricePerDay,
        );
  }
}

/// Провайдер генератора арендного списка.
final rentalListGeneratorProvider = Provider<RentalListGenerator>(
  (ref) => RentalListGenerator(ref),
);
