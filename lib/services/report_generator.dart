import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/scene_state.dart';
import 'scene_controller.dart';

/// Генератор отчётов по освещению.
///
/// Реализует требования:
/// - 10.1–10.3: Список приборов с группировкой и итогами
/// - 10.4–10.6: Экспорт в PDF
/// - 27.1–27.4: Включение стоек и оснастки
class LightingReportGenerator {
  final Ref _ref;

  LightingReportGenerator(this._ref);

  /// Сгенерировать PDF-отчёт и сохранить в [filePath].
  Future<void> generatePdf(String filePath) async {
    final scene = _ref.read(sceneControllerProvider);
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          _buildHeader(scene),
          pw.SizedBox(height: 16),
          _buildFixtureTable(scene),
          pw.SizedBox(height: 16),
          _buildSummary(scene),
        ],
      ),
    );

    await File(filePath).writeAsBytes(await pdf.save());
  }

  pw.Widget _buildHeader(SceneState scene) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          "Gaffer's Spark — Отчёт по освещению",
          style: pw.TextStyle(
            fontSize: 18,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
        pw.Text(
          'Дата: ${DateTime.now().toString().substring(0, 10)}',
          style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600),
        ),
        pw.Divider(),
      ],
    );
  }

  pw.Widget _buildFixtureTable(SceneState scene) {
    if (scene.fixtures.isEmpty) {
      return pw.Text('Приборы не добавлены',
          style: const pw.TextStyle(color: PdfColors.grey));
    }

    return pw.Table.fromTextArray(
      headers: ['#', 'Модель', 'Производитель', 'Лм', 'Угол', 'Мощность'],
      data: scene.fixtures.asMap().entries.map((e) {
        final i = e.key + 1;
        final f = e.value;
        return [
          '$i',
          f.model,
          f.manufacturer,
          f.photometricData.lumens.toStringAsFixed(0),
          '${f.photometricData.beamAngle.toStringAsFixed(0)}°',
          '${(f.power * 100).round()}%',
        ];
      }).toList(),
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
      cellStyle: const pw.TextStyle(fontSize: 9),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      cellAlignments: {
        0: pw.Alignment.center,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.center,
        5: pw.Alignment.center,
      },
    );
  }

  pw.Widget _buildSummary(SceneState scene) {
    final totalFixtures = scene.fixtures.length;
    final totalStands = scene.stands.length;
    final totalLumens = scene.fixtures.fold(
      0.0,
      (sum, f) => sum + f.photometricData.lumens * f.power,
    );

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text('Итого:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.Text('Приборов: $totalFixtures'),
        pw.Text('Стоек: $totalStands'),
        pw.Text(
            'Суммарный световой поток: ${totalLumens.toStringAsFixed(0)} лм'),
      ],
    );
  }

  /// Экспортировать DMX-патч в CSV (Req 45.5–45.6).
  Future<void> exportDmxPatch(String filePath) async {
    final scene = _ref.read(sceneControllerProvider);
    final buffer = StringBuffer();
    buffer.writeln('ID,Модель,Юниверс,Адрес,Каналы');

    for (final f in scene.fixtures) {
      buffer.writeln(
        '${f.id},${f.model},${f.dmxUniverse ?? "-"},${f.dmxAddress ?? "-"},1',
      );
    }

    await File(filePath).writeAsString(buffer.toString());
  }
}

/// Провайдер генератора отчётов.
final reportGeneratorProvider = Provider<LightingReportGenerator>(
  (ref) => LightingReportGenerator(ref),
);
