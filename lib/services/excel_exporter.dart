import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'scene_controller.dart';

/// Записать байты Excel в файл, громко падая при неудаче сериализации.
///
/// `Excel.save()` может вернуть null — раньше экспорты в этом случае тихо
/// ничего не писали, а UI сообщал об успехе. Теперь это StateError.
Future<void> writeExcelBytesOrThrow(List<int>? bytes, String filePath) async {
  if (bytes == null) {
    throw StateError(
        'Excel export failed: workbook serialization returned null ($filePath)');
  }
  await File(filePath).writeAsBytes(bytes, flush: true);
}

/// Экспорт данных в Excel.
///
/// Реализует требования 10.4–10.5.
class ExcelExporter {
  final Ref _ref;

  ExcelExporter(this._ref);

  /// Экспортировать список приборов в Excel.
  Future<void> exportFixtureList(String filePath) async {
    final scene = _ref.read(sceneControllerProvider);
    final excel = Excel.createExcel();

    final sheet = excel['Приборы'];

    // Заголовки
    final headers = [
      '№',
      'Модель',
      'Производитель',
      'Лм',
      'Угол пучка',
      'Цв. темп.',
      'CRI',
      'Мощность %',
      'DMX Юниверс',
      'DMX Адрес',
      'X',
      'Y',
      'Z',
    ];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    // Данные
    for (var i = 0; i < scene.fixtures.length; i++) {
      final f = scene.fixtures[i];
      final row = i + 1;
      final values = [
        IntCellValue(i + 1),
        TextCellValue(f.model),
        TextCellValue(f.manufacturer),
        DoubleCellValue(f.photometricData.lumens),
        DoubleCellValue(f.photometricData.beamAngle),
        IntCellValue(f.photometricData.colorTemperature),
        DoubleCellValue(f.photometricData.cri),
        IntCellValue((f.power * 100).round()),
        f.dmxUniverse != null
            ? IntCellValue(f.dmxUniverse!)
            : TextCellValue('-'),
        f.dmxAddress != null ? IntCellValue(f.dmxAddress!) : TextCellValue('-'),
        DoubleCellValue(f.position.x),
        DoubleCellValue(f.position.y),
        DoubleCellValue(f.position.z),
      ];
      for (var j = 0; j < values.length; j++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: j, rowIndex: row))
            .value = values[j];
      }
    }

    // Итоговая строка
    final summaryRow = scene.fixtures.length + 2;
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: summaryRow))
        .value = TextCellValue('Итого: ${scene.fixtures.length} приборов');

    await writeExcelBytesOrThrow(excel.save(), filePath);
  }

  /// Экспортировать DMX-патч в Excel.
  Future<void> exportDmxPatch(String filePath) async {
    final scene = _ref.read(sceneControllerProvider);
    final excel = Excel.createExcel();
    final sheet = excel['DMX Патч'];

    final headers = ['ID', 'Модель', 'Юниверс', 'Адрес', 'Каналы'];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    for (var i = 0; i < scene.fixtures.length; i++) {
      final f = scene.fixtures[i];
      final row = i + 1;
      final values = [
        TextCellValue(f.id.substring(0, 8)),
        TextCellValue(f.model),
        f.dmxUniverse != null
            ? IntCellValue(f.dmxUniverse!)
            : TextCellValue('-'),
        f.dmxAddress != null ? IntCellValue(f.dmxAddress!) : TextCellValue('-'),
        const IntCellValue(1),
      ];
      for (var j = 0; j < values.length; j++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: j, rowIndex: row))
            .value = values[j];
      }
    }

    await writeExcelBytesOrThrow(excel.save(), filePath);
  }

  /// Экспортировать список аренды оборудования в Excel (Req 62.1–62.6).
  ///
  /// [rentalList] — карта { название оборудования → количество }.
  /// [rentalDays] — количество дней аренды (Req 62.4).
  Future<void> exportRentalList(
    String filePath,
    Map<String, int> rentalList, {
    int rentalDays = 1,
    Map<String, double> pricePerDay = const {},
  }) async {
    final excel = Excel.createExcel();
    final sheet = excel['Список аренды'];

    // Заголовки
    final headers = ['Оборудование', 'Кол-во', 'Дней', 'Цена/день', 'Итого'];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    double grandTotal = 0;
    var row = 1;
    for (final entry in rentalList.entries) {
      final price = pricePerDay[entry.key] ?? 0.0;
      final lineTotal = price * entry.value * rentalDays;
      grandTotal += lineTotal;

      final values = [
        TextCellValue(entry.key),
        IntCellValue(entry.value),
        IntCellValue(rentalDays),
        DoubleCellValue(price),
        DoubleCellValue(lineTotal),
      ];
      for (var j = 0; j < values.length; j++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: j, rowIndex: row))
            .value = values[j];
      }
      row++;
    }

    // Итоговая строка
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row + 1))
        .value = TextCellValue('ИТОГО:');
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: row + 1))
        .value = DoubleCellValue(grandTotal);

    await writeExcelBytesOrThrow(excel.save(), filePath);
  }
}

/// Провайдер Excel-экспортёра.
final excelExporterProvider = Provider<ExcelExporter>(
  (ref) => ExcelExporter(ref),
);
