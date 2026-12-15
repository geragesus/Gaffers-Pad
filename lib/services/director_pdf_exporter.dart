/// Режиссёрский PDF (Фаза 2, шаг 2.7): альбомная раскадровка по кадрам —
/// миниатюра из камеры, план-схема (CanvasPainter по снимку кадра),
/// крупность, камера/объектив, способ съёмки и движение, действия и
/// реплики кадра. Шрифт — Roboto (Apache-2.0) из assets/fonts:
/// встроенный Helvetica пакета pdf кириллицу не поддерживает.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/project/shot.dart';
import '../models/scene_state.dart';
import '../views/canvas/canvas_painter.dart';
import '../views/canvas/canvas_state.dart';
import 'shot_controller.dart';

/// Строка одного кадра в режиссёрском PDF (чистые данные для рендера).
class DirectorShotRow {
  final String sceneHeading;
  final Shot shot;
  final String headline;
  final String cameraLine;
  final List<String> actionTexts;
  final List<({String character, String text})> replicaLines;
  final Uint8List? thumbnailPng;
  final Uint8List? planPng;

  const DirectorShotRow({
    required this.sceneHeading,
    required this.shot,
    required this.headline,
    required this.cameraLine,
    required this.actionTexts,
    required this.replicaLines,
    this.thumbnailPng,
    this.planPng,
  });
}

String _fmtDuration(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);

String _supportLabel(String support) => switch (support) {
      shotSupportTripod => 'Штатив',
      shotSupportStabilizer => 'Стабилизатор',
      shotSupportSlider => 'Слайдер',
      shotSupportDolly => 'Долли',
      shotSupportCrane => 'Кран',
      _ => 'С рук',
    };

/// Собрать строки PDF из структуры проекта (без IO и рендера).
List<DirectorShotRow> buildDirectorRows(
  ProjectStructure structure, {
  Map<String, Uint8List> thumbnails = const {},
  Map<String, Uint8List> plans = const {},
}) {
  final rows = <DirectorShotRow>[];

  String? blockText(String blockId) {
    for (final scene in structure.scriptScenes) {
      for (final block in scene.blocks) {
        if (block.id == blockId) return block.text;
      }
    }
    return null;
  }

  for (final scene in structure.scenes) {
    final heading =
        structure.scriptSceneById(scene.id)?.heading ?? scene.name;
    for (final shot in scene.shots) {
      final points = shot.cameraPoints;
      final focal = points.isNotEmpty
          ? points.first.focalLength
          : shot.sceneState.cameras.firstOrNull?.effectiveFocalLength;
      final movement = points.length > 1
          ? 'движение камеры (${points.length} точек)'
          : points.length == 1
              ? 'статичная камера'
              : shot.sceneState.cameras.isEmpty
                  ? 'камера не задана'
                  : 'статичная камера';
      final cameraLine = [
        if (focal != null) '${focal.toStringAsFixed(0)} мм',
        _supportLabel(shot.support),
        movement,
      ].join(' · ');

      final actions = <String>{
        if (shot.description.trim().isNotEmpty) shot.description.trim(),
        for (final blockId in shot.linkedBlockIds)
          if (blockText(blockId) case final text?) text.trim(),
      }.where((t) => t.isNotEmpty).toList();

      final start = shot.miseStart;
      final end = start + shot.durationSeconds;
      final replicas = [
        for (final r in shot.sceneState.replicas)
          if (r.end > start && r.start < end)
            (character: r.characterName.trim(), text: r.text.trim()),
      ];

      rows.add(DirectorShotRow(
        sceneHeading: heading,
        shot: shot,
        headline: 'Кадр ${shot.number} · ${shot.type.labelRu} · '
            '${_fmtDuration(shot.durationSeconds)} с · ${shot.format}',
        cameraLine: cameraLine,
        actionTexts: actions,
        replicaLines: replicas,
        thumbnailPng: thumbnails[shot.id],
        planPng: plans[shot.id],
      ));
    }
  }
  return rows;
}

/// Границы сцены по стенам, объектам и точкам камеры (для вписывания плана).
({double cx, double cy, double w, double h}) _sceneBounds(SceneState scene,
    List<dynamic> cameraPoints) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  void eat(double x, double y) {
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }

  for (final wall in scene.walls) {
    eat(wall.start.x, wall.start.y);
    eat(wall.end.x, wall.end.y);
  }
  for (final a in scene.actors) {
    eat(a.position.x, a.position.y);
  }
  for (final f in scene.fixtures) {
    eat(f.position.x, f.position.y);
  }
  for (final s in scene.stands) {
    eat(s.position.x, s.position.y);
  }
  for (final f in scene.furniture) {
    eat(f.position.x, f.position.y);
  }
  for (final p in cameraPoints) {
    eat((p.x as num).toDouble(), (p.y as num).toDouble());
  }

  if (!minX.isFinite) return (cx: 0.0, cy: 0.0, w: 6.0, h: 6.0);
  var w = maxX - minX;
  var h = maxY - minY;
  if (w < 2) w = 2;
  if (h < 2) h = 2;
  return (cx: (minX + maxX) / 2, cy: (minY + maxY) / 2, w: w + 1.6, h: h + 1.6);
}

/// PNG план-схемы кадра: CanvasPainter по снимку кадра с траекторией камеры.
/// Ошибка рендера (нет шрифтов в окружении и т.п.) — null, PDF покажет заглушку.
Future<Uint8List?> renderShotPlanPng(Shot shot,
    {int width = 640, int height = 420}) async {
  try {
    final bounds = _sceneBounds(shot.sceneState, shot.cameraPoints);
    final ppm = math.min(width / bounds.w, height / bounds.h) * 0.92;
    final viewport = CanvasViewport(
      zoom: ppm / 100,
      offset: ui.Offset(-bounds.cx * ppm, bounds.cy * ppm),
    );
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    CanvasPainter(
      viewport: viewport,
      scene: shot.sceneState,
      cameraPathPoints: shot.cameraPoints,
      showGrid: false,
    ).paint(canvas, ui.Size(width.toDouble(), height.toDouble()));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}

/// Загрузить встраиваемые шрифты Roboto из assets.
Future<(pw.Font, pw.Font)> loadDirectorFonts() async {
  final regular =
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
  return (pw.Font.ttf(regular), pw.Font.ttf(bold));
}

/// Рендер PDF: альбомный A4, шапка и номера страниц, блоки кадров по сценам.
Future<List<int>> renderDirectorPdf(
  List<DirectorShotRow> rows, {
  required String projectTitle,
  required pw.Font regular,
  required pw.Font bold,
}) async {
  final doc = pw.Document(
      title: 'Режиссёрский PDF — $projectTitle', author: "Gaffer's Spark");
  final base = pw.TextStyle(font: regular, fontSize: 10);
  final boldStyle = pw.TextStyle(font: bold, fontSize: 10);
  final smallGrey = pw.TextStyle(
      font: regular, fontSize: 8.5, color: PdfColors.grey700);

  pw.Widget imageOrPlaceholder(Uint8List? png, String fallback) {
    if (png != null) {
      return pw.Container(
        width: 160,
        height: 92,
        child: pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.cover),
      );
    }
    return pw.Container(
      width: 160,
      height: 92,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: PdfColors.grey200,
        border: pw.Border.all(color: PdfColors.grey400),
      ),
      child: pw.Text(fallback,
          style: pw.TextStyle(
              font: bold, fontSize: 11, color: PdfColors.grey700)),
    );
  }

  final blocks = <pw.Widget>[];
  String? lastScene;
  for (final row in rows) {
    if (row.sceneHeading != lastScene) {
      lastScene = row.sceneHeading;
      blocks.add(pw.Container(
        margin: const pw.EdgeInsets.only(top: 10, bottom: 8),
        child: pw.Text(row.sceneHeading,
            style: pw.TextStyle(font: bold, fontSize: 15)),
      ));
    }
    blocks.add(pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey300),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          imageOrPlaceholder(row.thumbnailPng, 'Кадр ${row.shot.number}'),
          pw.SizedBox(width: 8),
          imageOrPlaceholder(row.planPng, 'План'),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(row.headline,
                    style: pw.TextStyle(font: bold, fontSize: 11.5)),
                pw.SizedBox(height: 2),
                pw.Text('Камера: ${row.cameraLine}', style: smallGrey),
                for (final action in row.actionTexts) ...[
                  pw.SizedBox(height: 4),
                  pw.Text(action, style: base),
                ],
                for (final replica in row.replicaLines) ...[
                  pw.SizedBox(height: 3),
                  pw.RichText(
                    text: pw.TextSpan(children: [
                      if (replica.character.isNotEmpty)
                        pw.TextSpan(
                            text: '${replica.character}: ', style: boldStyle),
                      pw.TextSpan(text: replica.text, style: base),
                    ]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ));
  }

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    header: (context) => pw.Column(children: [
      pw.Row(children: [
        pw.Text(projectTitle,
            style: pw.TextStyle(font: bold, fontSize: 14)),
        pw.Spacer(),
        pw.Text('Режиссёрский PDF',
            style: pw.TextStyle(font: bold, fontSize: 14)),
      ]),
      pw.SizedBox(height: 4),
      pw.Divider(),
    ]),
    footer: (context) => pw.Row(children: [
      pw.Text("Gaffer's Spark",
          style:
              pw.TextStyle(font: regular, fontSize: 8, color: PdfColors.grey600)),
      pw.Spacer(),
      pw.Text('${context.pageNumber} / ${context.pagesCount}',
          style:
              pw.TextStyle(font: regular, fontSize: 8, color: PdfColors.grey600)),
    ]),
    build: (context) => blocks,
  ));

  return doc.save();
}
