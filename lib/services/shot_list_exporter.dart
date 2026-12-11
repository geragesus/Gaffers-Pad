import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/project/shot.dart';
import 'shot_list_generator.dart';

/// Экспортёр списка шотов в Excel и PDF.
///
/// Реализует требования:
/// - 38.3: Форматирование таблицы шотов
/// - 38.4: Включение миниатюр в PDF
/// - 38.5: Экспорт в Excel и PDF форматы
/// - 54.1–54.4: Пакетный PDF-альбом с обложкой и оглавлением
class ShotListExporter {
  // ── Excel (Req 38.3, 38.5) ─────────────────────────────────────────────────

  /// Экспортировать [document] в Excel-файл по пути [filePath].
  ///
  /// Создаёт форматированную таблицу с заголовками и строкой на каждый шот.
  /// Миниатюры в Excel не включаются (только в PDF — Req 38.4).
  Future<void> exportToExcel(
    ShotListDocument document,
    String filePath,
  ) async {
    final excel = Excel.createExcel();
    final sheet = excel['Список шотов'];

    // Заголовки (Req 38.3)
    final headers = [
      '№ сцены',
      '№ шота',
      'Тип',
      'Описание',
      'Камера',
      'Световая схема',
    ];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    // Строки шотов
    for (var i = 0; i < document.rows.length; i++) {
      final row = document.rows[i];
      final excelRow = i + 1;
      final values = <CellValue>[
        TextCellValue(row.sceneNumber),
        TextCellValue(row.shotNumber),
        TextCellValue(_shotTypeLabel(row.shotType)),
        TextCellValue(row.description),
        TextCellValue(row.cameraSettings?.toString() ?? '—'),
        TextCellValue(row.lightingSetupName),
      ];
      for (var j = 0; j < values.length; j++) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(columnIndex: j, rowIndex: excelRow),
            )
            .value = values[j];
      }
    }

    // Итоговая строка
    final summaryRow = document.rows.length + 2;
    sheet
        .cell(
          CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: summaryRow),
        )
        .value = TextCellValue('Итого: ${document.shotCount} шотов');

    final bytes = excel.save();
    if (bytes != null) {
      await File(filePath).writeAsBytes(bytes);
    }
  }

  // ── PDF (Req 38.4, 38.5) ──────────────────────────────────────────────────

  /// Экспортировать [document] в PDF-файл по пути [filePath].
  ///
  /// Каждая строка таблицы содержит все метаданные шота.
  /// Если для шота доступна миниатюра [ShotListRow.thumbnailPng], она
  /// включается в столбец таблицы (Req 38.4).
  Future<void> exportToPdf(
    ShotListDocument document,
    String filePath, {
    String title = "Gaffer's Pad — Список шотов",
    String author = '',
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final pdfBytes = await _buildPdf(
      document,
      title: title,
      author: author,
      pageFormat: pageFormat,
    );
    await File(filePath).writeAsBytes(pdfBytes);
  }

  /// Открыть системный диалог печати для списка шотов.
  Future<void> printShotList(
    ShotListDocument document, {
    String title = "Gaffer's Pad — Список шотов",
    String author = '',
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    await Printing.layoutPdf(
      name: title,
      onLayout: (_) => _buildPdf(
        document,
        title: title,
        author: author,
        pageFormat: pageFormat,
      ),
    );
  }

  // ── Пакетный PDF-альбом (Req 54.1–54.4) ──────────────────────────────────

  /// Генерирует многостраничный PDF-альбом со всеми шотами.
  ///
  /// Структура документа:
  /// - Обложка с названием проекта и датой (Req 54.2)
  /// - Оглавление с номерами страниц (Req 54.3)
  /// - По одной странице на каждый шот с миниатюрой и метаданными (Req 54.1)
  ///
  /// Реализует требования 54.1–54.4.
  Future<void> exportBatchAlbum(
    ShotListDocument document,
    String filePath, {
    String projectTitle = "Gaffer's Pad — Альбом шотов",
    String author = '',
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final pdfBytes = await _buildBatchAlbum(
      document,
      projectTitle: projectTitle,
      author: author,
      pageFormat: pageFormat,
    );
    await File(filePath).writeAsBytes(pdfBytes);
  }

  /// Открыть диалог печати для пакетного альбома.
  Future<void> printBatchAlbum(
    ShotListDocument document, {
    String projectTitle = "Gaffer's Pad — Альбом шотов",
    String author = '',
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    await Printing.layoutPdf(
      name: projectTitle,
      onLayout: (_) => _buildBatchAlbum(
        document,
        projectTitle: projectTitle,
        author: author,
        pageFormat: pageFormat,
      ),
    );
  }

  // ── Внутренние методы ─────────────────────────────────────────────────────

  /// Строит PDF-документ со списком шотов (табличный формат).
  Future<Uint8List> _buildPdf(
    ShotListDocument document, {
    required String title,
    required String author,
    required PdfPageFormat pageFormat,
  }) async {
    final date = document.generatedAt.toString().substring(0, 10);

    final pdf = pw.Document(title: title, author: author);

    // Подготавливаем pw.MemoryImage для каждого шота с миниатюрой
    final thumbnails = <int, pw.MemoryImage>{};
    for (var i = 0; i < document.rows.length; i++) {
      final png = document.rows[i].thumbnailPng;
      if (png != null) {
        thumbnails[i] = pw.MemoryImage(png);
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => _buildHeader(title, author, date, ctx.pageNumber),
        footer: (ctx) => _buildFooter(ctx.pageNumber, ctx.pagesCount),
        build: (ctx) => [
          _buildShotTable(document, thumbnails),
        ],
      ),
    );

    return pdf.save();
  }

  /// Строит пакетный PDF-альбом (одна страница на шот).
  Future<Uint8List> _buildBatchAlbum(
    ShotListDocument document, {
    required String projectTitle,
    required String author,
    required PdfPageFormat pageFormat,
  }) async {
    final date = document.generatedAt.toString().substring(0, 10);
    final pdf = pw.Document(title: projectTitle, author: author);

    // Подготавливаем миниатюры
    final thumbnails = <int, pw.MemoryImage>{};
    for (var i = 0; i < document.rows.length; i++) {
      final png = document.rows[i].thumbnailPng;
      if (png != null) {
        thumbnails[i] = pw.MemoryImage(png);
      }
    }

    // ── Обложка (Req 54.2) ─────────────────────────────────────────────────
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(48),
        build: (ctx) => _buildCoverPage(
          projectTitle,
          author,
          date,
          document.shotCount,
        ),
      ),
    );

    // ── Оглавление (Req 54.3) ──────────────────────────────────────────────
    // Страница шота i = (3 + i): страница 1 — обложка, 2 — оглавление, 3+ — шоты.
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => _buildTocPage(document, startPage: 3),
      ),
    );

    // ── Страница на каждый шот (Req 54.1) ─────────────────────────────────
    for (var i = 0; i < document.rows.length; i++) {
      final row = document.rows[i];
      final thumb = thumbnails[i];
      final pageNumber = 3 + i;
      final totalPages = document.rows.length + 2;

      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(24),
          build: (ctx) => _buildShotPage(row, thumb, pageNumber, totalPages),
        ),
      );
    }

    return pdf.save();
  }

  // ── Виджеты PDF ───────────────────────────────────────────────────────────

  /// Заголовок страницы (Req 38.3).
  pw.Widget _buildHeader(
    String title,
    String author,
    String date,
    int pageNumber,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              title,
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Дата: $date',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey700,
                  ),
                ),
                if (author.isNotEmpty)
                  pw.Text(
                    'Автор: $author',
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey700,
                    ),
                  ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Divider(color: PdfColors.grey400),
        pw.SizedBox(height: 4),
      ],
    );
  }

  /// Нижний колонтитул страницы.
  pw.Widget _buildFooter(int pageNumber, int totalPages) {
    return pw.Column(
      children: [
        pw.Divider(color: PdfColors.grey400),
        pw.SizedBox(height: 2),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Страница $pageNumber из $totalPages',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
      ],
    );
  }

  /// Таблица шотов с миниатюрами (Req 38.3, 38.4).
  pw.Widget _buildShotTable(
    ShotListDocument document,
    Map<int, pw.MemoryImage> thumbnails,
  ) {
    if (document.rows.isEmpty) {
      return pw.Text(
        'Шоты не добавлены',
        style: const pw.TextStyle(color: PdfColors.grey),
      );
    }

    const cellStyle = pw.TextStyle(fontSize: 8);
    const thumbWidth = 60.0;
    const thumbHeight = 45.0;

    // Строка заголовков
    final headerRow = pw.TableRow(
      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
      children: [
        _cell('Миниатюра',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: thumbWidth),
        _cell('Сцена',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: 30),
        _cell('Шот',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: 30),
        _cell('Тип',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: 45),
        _cell('Описание',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
        _cell('Камера',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: 90),
        _cell('Световая схема',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            width: 80),
      ],
    );

    // Строки шотов
    final dataRows = document.rows.asMap().entries.map((entry) {
      final i = entry.key;
      final row = entry.value;
      final thumb = thumbnails[i];

      return pw.TableRow(
        children: [
          // Миниатюра (Req 38.4)
          pw.Padding(
            padding: const pw.EdgeInsets.all(2),
            child: thumb != null
                ? pw.Image(thumb,
                    width: thumbWidth,
                    height: thumbHeight,
                    fit: pw.BoxFit.contain)
                : pw.SizedBox(width: thumbWidth, height: thumbHeight),
          ),
          _cell(row.sceneNumber, style: cellStyle, width: 30),
          _cell(row.shotNumber, style: cellStyle, width: 30),
          _cell(_shotTypeLabel(row.shotType), style: cellStyle, width: 45),
          _cell(row.description, style: cellStyle),
          _cell(row.cameraSettings?.toString() ?? '—',
              style: cellStyle, width: 90),
          _cell(row.lightingSetupName, style: cellStyle, width: 80),
        ],
      );
    }).toList();

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
      defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
      columnWidths: {
        0: const pw.FixedColumnWidth(thumbWidth),
        1: const pw.FixedColumnWidth(30),
        2: const pw.FixedColumnWidth(30),
        3: const pw.FixedColumnWidth(45),
        4: const pw.FlexColumnWidth(),
        5: const pw.FixedColumnWidth(90),
        6: const pw.FixedColumnWidth(80),
      },
      children: [headerRow, ...dataRows],
    );
  }

  /// Ячейка таблицы.
  pw.Widget _cell(
    String text, {
    pw.TextStyle? style,
    double? width,
  }) {
    final content = pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: pw.Text(text, style: style ?? const pw.TextStyle(fontSize: 8)),
    );
    return width != null ? pw.SizedBox(width: width, child: content) : content;
  }

  /// Обложка альбома (Req 54.2).
  pw.Widget _buildCoverPage(
    String title,
    String author,
    String date,
    int shotCount,
  ) {
    return pw.Center(
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 24,
              fontWeight: pw.FontWeight.bold,
            ),
            textAlign: pw.TextAlign.center,
          ),
          pw.SizedBox(height: 16),
          pw.Divider(color: PdfColors.grey400, thickness: 1),
          pw.SizedBox(height: 16),
          if (author.isNotEmpty) ...[
            pw.Text(
              'Автор: $author',
              style: const pw.TextStyle(fontSize: 14, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 8),
          ],
          pw.Text(
            'Дата создания: $date',
            style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Количество шотов: $shotCount',
            style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 32),
          pw.Text(
            "Gaffer's Pad",
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey500),
          ),
        ],
      ),
    );
  }

  /// Страница оглавления (Req 54.3).
  pw.Widget _buildTocPage(
    ShotListDocument document, {
    required int startPage,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Оглавление',
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 8),
        pw.Divider(color: PdfColors.grey400),
        pw.SizedBox(height: 8),
        ...document.rows.asMap().entries.map((entry) {
          final i = entry.key;
          final row = entry.value;
          final page = startPage + i;
          final label = 'Сцена ${row.sceneNumber} / Шот ${row.shotNumber}'
              '  —  ${_shotTypeLabel(row.shotType)}';
          final text =
              row.description.isEmpty ? label : '$label: ${row.description}';

          return pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Text(
                    text,
                    style: const pw.TextStyle(fontSize: 9),
                    maxLines: 1,
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  '$page',
                  style: const pw.TextStyle(
                    fontSize: 9,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  /// Страница одного шота (Req 54.1).
  pw.Widget _buildShotPage(
    ShotListRow row,
    pw.MemoryImage? thumb,
    int pageNumber,
    int totalPages,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        // Заголовок шота
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'Сцена ${row.sceneNumber}  /  Шот ${row.shotNumber}',
              style: pw.TextStyle(
                fontSize: 14,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.Text(
              'Стр. $pageNumber / $totalPages',
              style: const pw.TextStyle(
                fontSize: 9,
                color: PdfColors.grey600,
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Divider(color: PdfColors.grey400),
        pw.SizedBox(height: 8),

        // Миниатюра (Req 54.1, 38.4)
        if (thumb != null) ...[
          pw.Center(
            child: pw.Image(
              thumb,
              height: 200,
              fit: pw.BoxFit.contain,
            ),
          ),
          pw.SizedBox(height: 12),
        ],

        // Метаданные шота
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          columnWidths: {
            0: const pw.FixedColumnWidth(100),
            1: const pw.FlexColumnWidth(),
          },
          children: [
            _metaRow('Тип', _shotTypeLabel(row.shotType)),
            if (row.description.isNotEmpty)
              _metaRow('Описание', row.description),
            if (row.cameraSettings != null)
              _metaRow('Камера', row.cameraSettings!.toString()),
            _metaRow('Световая схема', row.lightingSetupName),
          ],
        ),
      ],
    );
  }

  /// Строка таблицы метаданных шота.
  pw.TableRow _metaRow(String label, String value) {
    return pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: pw.Text(
            value,
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
      ],
    );
  }

  // ── Утилиты ───────────────────────────────────────────────────────────────

  /// Возвращает русское название типа шота.
  String _shotTypeLabel(ShotType type) {
    switch (type) {
      case ShotType.wide:
        return 'Общий';
      case ShotType.medium:
        return 'Средний';
      case ShotType.closeUp:
        return 'Крупный';
      case ShotType.insert:
        return 'Вставка';
      case ShotType.cutaway:
        return 'Отрезок';
      case ShotType.establishing:
        return 'Установочный';
    }
  }
}

/// Провайдер экспортёра списка шотов.
final shotListExporterProvider = Provider<ShotListExporter>(
  (_) => ShotListExporter(),
);
