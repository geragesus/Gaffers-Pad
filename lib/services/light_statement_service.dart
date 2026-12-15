/// Световая ведомость по кадрам (Фаза 4, шаг 12): строка на каждый прибор
/// каждого кадра — эффективная схема кадра (снимок после дельты/базы):
/// модель, мощность, CCT, гель, DMX, позиция. Экспорт Excel и PDF (Roboto).
library;

import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'director_pdf_exporter.dart' show loadDirectorFonts;
import 'excel_exporter.dart';
import 'gel_service.dart';
import 'shot_controller.dart';

/// Строка световой ведомости: один прибор одного кадра.
class LightStatementRow {
  final String sceneHeading;
  final String shotNumber;
  final String fixtureModel;
  final String manufacturer;
  final int powerPercent;
  final int cctK;
  final String gelLabel;
  final String dmxUniverse;
  final String dmxAddress;
  final String positionText;

  const LightStatementRow({
    required this.sceneHeading,
    required this.shotNumber,
    required this.fixtureModel,
    required this.manufacturer,
    required this.powerPercent,
    required this.cctK,
    required this.gelLabel,
    required this.dmxUniverse,
    required this.dmxAddress,
    required this.positionText,
  });
}

/// Собрать строки ведомости из структуры проекта (чистая функция).
/// Гели резолвятся по библиотеке [gelsById] (см. gelsLibraryProvider);
/// неизвестный id показывается как есть.
List<LightStatementRow> buildLightStatementRows(
  ProjectStructure structure, {
  Map<String, GelEntry> gelsById = const {},
}) {
  final rows = <LightStatementRow>[];
  for (final scene in structure.scenes) {
    final heading = structure.scriptSceneById(scene.id)?.heading ?? scene.name;
    for (final shot in scene.shots) {
      for (final f in shot.sceneState.fixtures) {
        final gel = f.gelId == null ? null : gelsById[f.gelId];
        rows.add(LightStatementRow(
          sceneHeading: heading,
          shotNumber: shot.number,
          fixtureModel: f.model,
          manufacturer: f.manufacturer,
          powerPercent: (f.power.clamp(0, 1) * 100).round(),
          cctK: f.photometricData.colorTemperature,
          gelLabel: gel != null
              ? '${gel.manufacturer} ${gel.code} ${gel.name}'.trim()
              : (f.gelId ?? '—'),
          dmxUniverse: f.dmxUniverse?.toString() ?? '—',
          dmxAddress: f.dmxAddress?.toString() ?? '—',
          positionText: '(${f.position.x.toStringAsFixed(1)}, '
              '${f.position.y.toStringAsFixed(1)}, '
              '${f.position.z.toStringAsFixed(1)})',
        ));
      }
    }
  }
  return rows;
}

const _headers = [
  'Сцена',
  'Кадр',
  'Прибор',
  'Производитель',
  'Мощность, %',
  'CCT, K',
  'Гель',
  'DMX вселенная',
  'DMX адрес',
  'Позиция, м',
];

/// Ведомость в Excel по пути [filePath] (ошибка записи — исключение).
Future<void> exportLightStatementToExcel(
    List<LightStatementRow> rows, String filePath) async {
  final excel = Excel.createExcel();
  final sheet = excel['Свет по кадрам'];
  for (var i = 0; i < _headers.length; i++) {
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
        .value = TextCellValue(_headers[i]);
  }
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    final values = <CellValue>[
      TextCellValue(r.sceneHeading),
      TextCellValue(r.shotNumber),
      TextCellValue(r.fixtureModel),
      TextCellValue(r.manufacturer),
      IntCellValue(r.powerPercent),
      IntCellValue(r.cctK),
      TextCellValue(r.gelLabel),
      TextCellValue(r.dmxUniverse),
      TextCellValue(r.dmxAddress),
      TextCellValue(r.positionText),
    ];
    for (var j = 0; j < values.length; j++) {
      sheet
          .cell(
              CellIndex.indexByColumnRow(columnIndex: j, rowIndex: i + 1))
          .value = values[j];
    }
  }
  await writeExcelBytesOrThrow(excel.save(), filePath);
}

/// Ведомость в PDF (альбомный A4, таблица; шрифт — Roboto из assets).
Future<List<int>> buildLightStatementPdf(
  List<LightStatementRow> rows, {
  required String projectTitle,
}) async {
  final (regular, bold) = await loadDirectorFonts();
  final doc = pw.Document(
      title: 'Световая ведомость — $projectTitle',
      author: "Gaffer's Spark");
  final cellStyle = pw.TextStyle(font: regular, fontSize: 8.5);
  final headerStyle = pw.TextStyle(
      font: bold, fontSize: 8.5, color: PdfColors.white);

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    header: (context) => pw.Column(children: [
      pw.Row(children: [
        pw.Text(projectTitle,
            style: pw.TextStyle(font: bold, fontSize: 14)),
        pw.Spacer(),
        pw.Text('Световая ведомость по кадрам',
            style: pw.TextStyle(font: bold, fontSize: 14)),
      ]),
      pw.SizedBox(height: 4),
      pw.Divider(),
    ]),
    footer: (context) => pw.Row(children: [
      pw.Text("Gaffer's Spark",
          style: pw.TextStyle(
              font: regular, fontSize: 8, color: PdfColors.grey600)),
      pw.Spacer(),
      pw.Text('${context.pageNumber} / ${context.pagesCount}',
          style: pw.TextStyle(
              font: regular, fontSize: 8, color: PdfColors.grey600)),
    ]),
    build: (context) => [
      pw.TableHelper.fromTextArray(
        headers: _headers,
        data: [
          for (final r in rows)
            [
              r.sceneHeading,
              r.shotNumber,
              r.fixtureModel,
              r.manufacturer,
              '${r.powerPercent}',
              '${r.cctK}',
              r.gelLabel,
              r.dmxUniverse,
              r.dmxAddress,
              r.positionText,
            ],
        ],
        headerStyle: headerStyle,
        headerDecoration:
            const pw.BoxDecoration(color: PdfColors.grey800),
        cellStyle: cellStyle,
        cellHeight: 18,
        cellAlignments: {
          4: pw.Alignment.centerRight,
          5: pw.Alignment.centerRight,
        },
      ),
    ],
  ));
  return doc.save();
}
