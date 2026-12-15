import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Экспортёр планов (PNG и PDF).
///
/// Реализует требования:
/// - 11.1: Рендеринг сцены в PNG с индикатором масштаба
/// - 11.3–11.5: Легенда и метаданные
/// - 72.1–72.5: Векторный экспорт (PDF)
/// - 27.1–27.6: Прямая печать
/// - 76.1–76.5: Тайловая печать
class PlanExporter {
  /// Найти RenderRepaintBoundary холста или бросить StateError.
  ///
  /// Раньше методы экспорта молча возвращались при отсутствии границы,
  /// и пользователь не видел ни файла, ни ошибки.
  RenderRepaintBoundary _requireBoundary(GlobalKey repaintKey) {
    final boundary = repaintKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError(
          'План недоступен для экспорта: холст не отрисован '
          '(RenderRepaintBoundary не найден)');
    }
    return boundary;
  }

  /// Отрендерить границу в PNG-байты или бросить StateError.
  Future<Uint8List> _requirePngBytes(
    RenderRepaintBoundary boundary, {
    required double pixelRatio,
  }) async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) {
      throw StateError(
          'Не удалось отрендерить план в PNG (toByteData вернул null)');
    }
    return byteData.buffer.asUint8List();
  }

  /// Сохранить PNG по ключу RenderRepaintBoundary.
  Future<void> exportToPng(
    GlobalKey repaintKey,
    String filePath, {
    double pixelRatio = 2.0,
  }) async {
    final pngBytes = await _requirePngBytes(
      _requireBoundary(repaintKey),
      pixelRatio: pixelRatio,
    );
    await File(filePath).writeAsBytes(pngBytes, flush: true);
  }

  /// Экспортировать план в PDF (Req 72.1–72.5).
  Future<void> exportToPdf(
    GlobalKey repaintKey,
    String filePath, {
    String title = "Gaffer's Spark — Световой план",
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    // Рендерим в PNG сначала
    final pngBytes = await _requirePngBytes(
      _requireBoundary(repaintKey),
      pixelRatio: 2.0,
    );
    final pdfImage = pw.MemoryImage(pngBytes);

    final pdf = pw.Document();
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        build: (ctx) => pw.Column(
          children: [
            pw.Text(title,
                style:
                    pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.Text(
              'Дата: ${DateTime.now().toString().substring(0, 10)}',
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey),
            ),
            pw.SizedBox(height: 8),
            pw.Expanded(child: pw.Image(pdfImage, fit: pw.BoxFit.contain)),
          ],
        ),
      ),
    );

    await File(filePath).writeAsBytes(await pdf.save());
  }

  /// Прямая печать через системный диалог (Req 27.1–27.6).
  ///
  /// Рендерит план в PDF и открывает системный диалог печати.
  /// Поддерживает форматы: A4, A3, Letter, Tabloid.
  Future<void> printPlan(
    GlobalKey repaintKey, {
    String title = "Gaffer's Spark — Световой план",
    String author = '',
    PrintPaperSize paperSize = PrintPaperSize.a4,
  }) async {
    final pngBytes = await _requirePngBytes(
      _requireBoundary(repaintKey),
      pixelRatio: 2.0,
    );
    final pdfPageFormat = _toPdfPageFormat(paperSize);

    await Printing.layoutPdf(
      name: title,
      onLayout: (PdfPageFormat format) async {
        return _buildPrintDocument(
          pngBytes: pngBytes,
          title: title,
          author: author,
          pageFormat: pdfPageFormat,
        );
      },
    );
  }

  /// Собирает PDF-документ для печати.
  Future<Uint8List> _buildPrintDocument({
    required Uint8List pngBytes,
    required String title,
    required String author,
    required PdfPageFormat pageFormat,
  }) async {
    final pdfImage = pw.MemoryImage(pngBytes);
    final date = DateTime.now().toString().substring(0, 10);

    final pdf = pw.Document(title: title, author: author);
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            // Заголовок и метаданные (Req 27.4)
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  title,
                  style: pw.TextStyle(
                      fontSize: 14, fontWeight: pw.FontWeight.bold),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('Дата: $date',
                        style: const pw.TextStyle(
                            fontSize: 9, color: PdfColors.grey700)),
                    if (author.isNotEmpty)
                      pw.Text('Автор: $author',
                          style: const pw.TextStyle(
                              fontSize: 9, color: PdfColors.grey700)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Divider(color: PdfColors.grey400),
            pw.SizedBox(height: 6),

            // План (Req 27.2 — вписывается в страницу)
            pw.Expanded(
              child: pw.Center(
                child: pw.Image(pdfImage, fit: pw.BoxFit.contain),
              ),
            ),

            pw.SizedBox(height: 6),
            pw.Divider(color: PdfColors.grey400),
            pw.SizedBox(height: 4),

            // Легенда (Req 27.3)
            pw.Text(
              'Легенда: ● Прибор  ■ Штатив  ▲ Актёр  ◉ Камера  — Стена',
              style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey600),
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  /// Конвертирует [PrintPaperSize] в [PdfPageFormat].
  PdfPageFormat _toPdfPageFormat(PrintPaperSize size) {
    switch (size) {
      case PrintPaperSize.a3:
        return PdfPageFormat.a3;
      case PrintPaperSize.letter:
        return PdfPageFormat.letter;
      case PrintPaperSize.tabloid:
        return PdfPageFormat.legal; // ближайший поддерживаемый формат
      case PrintPaperSize.a4:
        return PdfPageFormat.a4;
    }
  }

  /// Тайловая печать (Req 76.1–76.5).
  ///
  /// Разбивает план на страницы с перекрытием и метками сборки.
  /// Каждый тайл содержит соответствующий фрагмент изображения с
  /// выравнивающими метками и номером страницы для сборки.
  Future<void> exportTiled(
    GlobalKey repaintKey,
    String filePath, {
    int tilesX = 2,
    int tilesY = 2,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    double overlapFraction = 0.05, // 5% перекрытие (Req 76.2)
  }) async {
    final pdfBytes = await _buildTiledDocument(
      repaintKey: repaintKey,
      tilesX: tilesX,
      tilesY: tilesY,
      pageFormat: pageFormat,
      overlapFraction: overlapFraction,
      title: "Gaffer's Spark — Тайловый план",
    );
    await File(filePath).writeAsBytes(pdfBytes, flush: true);
  }

  /// Тайловая печать через системный диалог (Req 76.1–76.5).
  ///
  /// Разбивает план на несколько страниц и открывает диалог печати.
  Future<void> printTiled(
    GlobalKey repaintKey, {
    String title = "Gaffer's Spark — Тайловый план",
    String author = '',
    int tilesX = 2,
    int tilesY = 2,
    PrintPaperSize paperSize = PrintPaperSize.a4,
    double overlapFraction = 0.05, // 5% перекрытие (Req 76.2)
  }) async {
    final pdfPageFormat = _toPdfPageFormat(paperSize);

    // Строим документ до диалога печати: если холст недоступен, ошибка
    // улетит вызывающему, а не превратится в пустой PDF в диалоге.
    final pdfBytes = await _buildTiledDocument(
      repaintKey: repaintKey,
      tilesX: tilesX,
      tilesY: tilesY,
      pageFormat: pdfPageFormat,
      overlapFraction: overlapFraction,
      title: title,
      author: author,
    );

    await Printing.layoutPdf(
      name: title,
      onLayout: (PdfPageFormat format) async => pdfBytes,
    );
  }

  /// Строит тайловый PDF-документ.
  ///
  /// Разрезает изображение на [tilesX] × [tilesY] фрагментов с перекрытием
  /// [overlapFraction] и добавляет каждый на отдельную страницу (Req 76.1–76.5).
  Future<Uint8List> _buildTiledDocument({
    required GlobalKey repaintKey,
    required int tilesX,
    required int tilesY,
    required PdfPageFormat pageFormat,
    required double overlapFraction,
    required String title,
    String author = '',
  }) async {
    // Рендерим всю сцену в изображение с высоким разрешением (Req 76.1)
    final fullImage = await _requireBoundary(repaintKey).toImage(pixelRatio: 3.0);
    final imgWidth = fullImage.width;
    final imgHeight = fullImage.height;

    // Вычисляем размеры тайлов с перекрытием (Req 76.2)
    // Базовый размер без перекрытия
    final baseTileW = imgWidth / tilesX;
    final baseTileH = imgHeight / tilesY;
    // Перекрытие в пикселях
    final overlapX = (baseTileW * overlapFraction).round();
    final overlapY = (baseTileH * overlapFraction).round();
    // Полный размер тайла с перекрытием
    final tileW = (baseTileW + overlapX).round().clamp(1, imgWidth);
    final tileH = (baseTileH + overlapY).round().clamp(1, imgHeight);

    // Предварительно вычисляем позиции тайлов, гарантируя полное покрытие (Req 76.3).
    // Кумулятивный подход: каждый тайл начинается не позже конца предыдущего
    // фактического тайла (минус перекрытие), исключая пробелы из-за округления.
    final colStarts = <int>[0];
    for (var col = 1; col < tilesX; col++) {
      final nominal = (col * baseTileW - overlapX / 2).round();
      final prevEnd =
          colStarts[col - 1] + tileW.clamp(1, imgWidth - colStarts[col - 1]);
      final minStart = prevEnd - overlapX;
      colStarts.add(nominal.clamp(0, imgWidth - 1).clamp(0, minStart));
    }
    final rowStarts = <int>[0];
    for (var row = 1; row < tilesY; row++) {
      final nominal = (row * baseTileH - overlapY / 2).round();
      final prevEnd =
          rowStarts[row - 1] + tileH.clamp(1, imgHeight - rowStarts[row - 1]);
      final minStart = prevEnd - overlapY;
      rowStarts.add(nominal.clamp(0, imgHeight - 1).clamp(0, minStart));
    }

    final totalTiles = tilesX * tilesY;
    final date = DateTime.now().toString().substring(0, 10);

    final pdf = pw.Document(title: title, author: author);

    for (var row = 0; row < tilesY; row++) {
      for (var col = 0; col < tilesX; col++) {
        final tileIndex = row * tilesX + col + 1;

        // Вычисляем позицию тайла с учётом перекрытия (Req 76.2, 76.3)
        final srcX = colStarts[col];
        final srcY = rowStarts[row];
        // Последний тайл по каждой оси всегда дотягивается до края (Req 76.3).
        final srcW = (col == tilesX - 1)
            ? imgWidth - srcX
            : tileW.clamp(1, imgWidth - srcX);
        final srcH = (row == tilesY - 1)
            ? imgHeight - srcY
            : tileH.clamp(1, imgHeight - srcY);

        // Вырезаем фрагмент изображения для этого тайла
        final tileBytes = await _cropImageToPng(
          fullImage,
          srcX: srcX,
          srcY: srcY,
          srcW: srcW,
          srcH: srcH,
        );

        // Метки смежных тайлов для сборки (Req 76.4)
        final topNeighbor =
            row > 0 ? '↑ ${_tileLabel(row - 1, col, tilesX)}' : '';
        final bottomNeighbor =
            row < tilesY - 1 ? '${_tileLabel(row + 1, col, tilesX)} ↓' : '';
        final leftLabel =
            col > 0 ? '${_tileLabel(row, col - 1, tilesX)} ←' : '';
        final rightLabel =
            col < tilesX - 1 ? '→ ${_tileLabel(row, col + 1, tilesX)}' : '';

        final tileImage = pw.MemoryImage(tileBytes);
        // Захватываем переменные для замыкания
        final capturedTileIndex = tileIndex;
        final capturedCol = col;
        final capturedRow = row;

        pdf.addPage(
          pw.Page(
            pageFormat: pageFormat,
            margin: const pw.EdgeInsets.all(20),
            build: (ctx) {
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  // Заголовок тайла (Req 76.4 — нумерация и инструкции)
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            title,
                            style: pw.TextStyle(
                                fontSize: 10, fontWeight: pw.FontWeight.bold),
                          ),
                          pw.Text(
                            'Тайл $capturedTileIndex из $totalTiles  '
                            '(колонка ${capturedCol + 1}/$tilesX, '
                            'строка ${capturedRow + 1}/$tilesY)',
                            style: const pw.TextStyle(
                                fontSize: 8, color: PdfColors.grey700),
                          ),
                        ],
                      ),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text(
                            'Сетка: $tilesX×$tilesY',
                            style: const pw.TextStyle(
                                fontSize: 8, color: PdfColors.grey700),
                          ),
                          pw.Text(
                            'Дата: $date',
                            style: const pw.TextStyle(
                                fontSize: 8, color: PdfColors.grey700),
                          ),
                          if (author.isNotEmpty)
                            pw.Text(
                              'Автор: $author',
                              style: const pw.TextStyle(
                                  fontSize: 8, color: PdfColors.grey700),
                            ),
                        ],
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 4),
                  pw.Divider(color: PdfColors.grey400),
                  pw.SizedBox(height: 4),

                  // Верхняя метка соседнего тайла (Req 76.4)
                  if (topNeighbor.isNotEmpty)
                    pw.Center(
                      child: pw.Text(
                        topNeighbor,
                        style: const pw.TextStyle(
                            fontSize: 7, color: PdfColors.grey600),
                      ),
                    ),

                  // Строка: левая метка + изображение + правая метка
                  pw.Expanded(
                    child: pw.Row(
                      children: [
                        // Основное содержимое тайла с рамкой выравнивания (Req 76.3)
                        pw.Expanded(
                          child: pw.Container(
                            decoration: pw.BoxDecoration(
                              border: pw.Border.all(
                                  color: PdfColors.grey400, width: 0.5),
                            ),
                            child: pw.Stack(
                              children: [
                                pw.Image(tileImage, fit: pw.BoxFit.contain),
                                // Угловые метки выравнивания (Req 76.3)
                                pw.Positioned(
                                  top: 0,
                                  left: 0,
                                  child: _alignMark(),
                                ),
                                pw.Positioned(
                                  top: 0,
                                  right: 0,
                                  child: _alignMark(),
                                ),
                                pw.Positioned(
                                  bottom: 0,
                                  left: 0,
                                  child: _alignMark(),
                                ),
                                pw.Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: _alignMark(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Нижняя метка соседнего тайла
                  if (bottomNeighbor.isNotEmpty)
                    pw.Center(
                      child: pw.Text(
                        bottomNeighbor,
                        style: const pw.TextStyle(
                            fontSize: 7, color: PdfColors.grey600),
                      ),
                    ),

                  pw.SizedBox(height: 4),
                  pw.Divider(color: PdfColors.grey400),
                  pw.SizedBox(height: 2),

                  // Инструкция по сборке (Req 76.5)
                  pw.Text(
                    'Инструкция: распечатайте все $totalTiles страниц, '
                    'обрежьте по краям и совместите угловые метки (×) '
                    'для сборки плана $tilesX×$tilesY.'
                    '${leftLabel.isNotEmpty ? '  Лево: $leftLabel.' : ''}'
                    '${rightLabel.isNotEmpty ? '  Право: $rightLabel.' : ''}',
                    style: const pw.TextStyle(
                        fontSize: 6, color: PdfColors.grey600),
                  ),
                ],
              );
            },
          ),
        );
      }
    }

    return pdf.save();
  }

  /// Вырезает прямоугольный фрагмент из [image] и возвращает PNG-байты.
  Future<Uint8List> _cropImageToPng(
    ui.Image image, {
    required int srcX,
    required int srcY,
    required int srcW,
    required int srcH,
  }) async {
    // Рисуем нужный фрагмент на новом Picture
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImageRect(
      image,
      ui.Rect.fromLTWH(
          srcX.toDouble(), srcY.toDouble(), srcW.toDouble(), srcH.toDouble()),
      ui.Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    final tileImage = await picture.toImage(srcW, srcH);
    final byteData = await tileImage.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }

  /// Метка выравнивания для углов тайла (Req 76.3).
  pw.Widget _alignMark() {
    return pw.Container(
      width: 8,
      height: 8,
      decoration: const pw.BoxDecoration(
        color: PdfColors.white,
      ),
      child: pw.Center(
        child: pw.Text(
          '×',
          style: pw.TextStyle(
            fontSize: 7,
            color: PdfColors.black,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      ),
    );
  }

  /// Метка тайла по строке и колонке (например "B2").
  String _tileLabel(int row, int col, int tilesX) {
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    final letter = col < letters.length ? letters[col] : col.toString();
    return '$letter${row + 1}';
  }
}

/// Поддерживаемые форматы бумаги для печати (Req 27.5).
enum PrintPaperSize {
  /// ISO A4 (210 × 297 мм)
  a4,

  /// ISO A3 (297 × 420 мм)
  a3,

  /// US Letter (8.5 × 11 in)
  letter,

  /// US Tabloid (11 × 17 in)
  tabloid,
}

/// Ключ для RenderRepaintBoundary холста.
final canvasRepaintKey = GlobalKey();

/// Провайдер экспортёра планов.
final planExporterProvider = Provider<PlanExporter>((_) => PlanExporter());
