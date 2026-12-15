import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/project/camera_point.dart';
import '../../models/scene_objects/actor.dart';
import '../../models/scene_objects/actor_path.dart';
import '../../models/scene_objects/camera.dart';
import '../../models/scene_objects/fixture.dart';
import '../../models/scene_objects/flag.dart';
import '../../models/scene_objects/furniture.dart';
import '../../models/scene_objects/measurement_annotation.dart';
import '../../models/scene_objects/note.dart';
import '../../models/scene_objects/opening.dart';
import '../../models/scene_objects/stand.dart';
import '../../models/scene_objects/wall.dart';
import '../../models/scene_state.dart';
import '../../services/camera_path.dart';
import '../../services/tools/measurement_tool.dart';
import '../../theme/app_theme.dart';
import 'canvas_state.dart';
// ignore: unused_import — sketch path rendering (Req 74.1)
import '../../services/tools/sketch_tool.dart';

/// CustomPainter для рендеринга холста с сеткой и объектами сцены.
///
/// Реализует требования 1.1 (сетка 10 см), 1.4 (сохранение сетки при зуме),
/// 2.7 (рендеринг стен).
class CanvasPainter extends CustomPainter {
  /// Состояние вьюпорта (зум, смещение)
  final CanvasViewport viewport;

  /// Состояние сцены (стены, объекты)
  final SceneState? scene;

  /// Выбранные объекты (по ID)
  final Set<String> selectedIds;

  /// Фоновое изображение (загруженное)
  final ui.Image? backgroundImage;

  /// Позиция курсора в мировых координатах (метры), null если курсор вне холста
  final Offset? cursorWorldPosition;

  /// Активный этаж для фильтрации (null = показывать все, Req 55.4)
  final String? activeFloorId;

  /// Активный инструмент измерения для предпросмотра живой линии (Req 58.1)
  final MeasurementTool? activeMeasurementTool;

  /// Текущий путь наброска (Quick Sketch Mode, Req 74.1).
  ///
  /// Если список не пустой, рисуется пунктирная линия пути.
  final List<Offset> sketchPath;

  /// ID заметки, над которой находится курсор (null = нет hover, Req 34.3)
  final String? hoveredNoteId;

  /// Текущий ввод точной длины стены у курсора (Этап 2), null — не вводим.
  final String? wallLengthInput;

  /// Точки калибровки подложки, уже поставленные (мировые), Этап 2.
  final List<Offset> calibrationPoints;

  /// Рисовать маршруты актёров (Мизансцена, Этап 4).
  final bool showActorPaths;

  /// Позы проигрывания: actorId → (x, y, rotation для холста).
  final Map<String, ({double x, double y, double rotation})> actorPoses;

  /// Точки камеры текущего кадра (Шаг 5): траектория в плане.
  final List<CameraPoint> cameraPathPoints;

  /// Свободная камера полёта (Шаг 4): позиция/поворот из WebView в реальном времени.
  final Camera? flyCamera;

  /// Активные реплики актёров на плане (R5): actorId → текст реплики.
  final Map<String, String> actorReplicaLabels;

  /// Показывать сетку (R7, настройка сцены).
  final bool showGrid;

  /// Шаг мелкой сетки, м (R7, настройка сцены).
  final double gridStepM;

  /// Эффективная мощность приборов по LightKey текущего кадра (Фаза 4):
  /// id прибора → мощность 0..1. Нет ключа — статичная мощность прибора.
  final Map<String, double> lightLevels;

  const CanvasPainter({
    required this.viewport,
    this.scene,
    this.selectedIds = const {},
    this.backgroundImage,
    this.cursorWorldPosition,
    this.activeFloorId,
    this.activeMeasurementTool,
    this.sketchPath = const [],
    this.hoveredNoteId,
    this.wallLengthInput,
    this.calibrationPoints = const [],
    this.showActorPaths = false,
    this.actorPoses = const {},
    this.cameraPathPoints = const [],
    this.flyCamera,
    this.actorReplicaLabels = const {},
    this.showGrid = true,
    this.gridStepM = 0.1,
    this.lightLevels = const {},
  });

  // ── Цвета ──────────────────────────────────────────────────────────────────

  static const Color _backgroundColor = AppTheme.canvasBackground;
  static const Color _gridMinorColor = AppTheme.gridMinor;
  static const Color _gridMajorColor = AppTheme.gridMajor;
  static const Color _gridOriginColor = AppTheme.gridOrigin;
  static const Color _labelColor = AppTheme.gridLabel;
  static const Color _scaleBarColor = AppTheme.scaleBar;
  static const Color _zoomTextColor = AppTheme.hudText;

  // ── Параметры сетки ────────────────────────────────────────────────────────

  /// Шаг крупной сетки в метрах (1 м)
  static const double _majorGridStep = 1.0;

  /// Минимальное расстояние между линиями в пикселях, при котором они рисуются
  static const double _minPixelSpacing = 4.0;

  // ── Параметры шрифта ───────────────────────────────────────────────────────

  static const double _labelFontSize = 10.0;
  static const double _zoomFontSize = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    // Clip all rendering to canvas bounds — prevents objects from drawing outside
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));

    // 1. Фон
    _paintBackground(canvas, size);

    // 2. Фоновое изображение (ниже всех объектов, Req 4.6)
    if (backgroundImage != null && scene != null) {
      _paintBackgroundImage(canvas, size, backgroundImage!, scene!);
    }

    // 3. Сетка
    if (showGrid) _paintGrid(canvas, size);

    // 4. Объекты сцены
    if (scene != null) {
      // Фильтрация по активному этажу (Req 55.4).
      // Объекты без floorId видны на всех этажах.
      // Объекты с floorId видны только если floorId совпадает с активным.
      final fid = activeFloorId ?? scene!.activeFloorId;

      // Если activeFloorId задан через параметр — применяем вручную,
      // иначе используем методы SceneState (они учитывают scene!.activeFloorId).
      final effectiveScene = (fid == scene!.activeFloorId)
          ? scene!
          : scene!.copyWith(activeFloorId: fid);

      final walls = effectiveScene.visibleWalls();
      final flags = effectiveScene.visibleFlags();
      final fixtures = effectiveScene.visibleFixtures();
      final actors = effectiveScene.visibleActors();
      final cameras = effectiveScene.visibleCameras();

      _paintWalls(canvas, size, walls);
      _paintOpenings(canvas, size, walls, scene!.openings);
      final furniture = scene!.furniture
          .where((f) => f.floorId == null || fid == null || f.floorId == fid)
          .toList();
      _paintFurniture(canvas, size, furniture);
      _paintStands(
        canvas,
        size,
        scene!.stands
            .where((s) => s.floorId == null || fid == null || s.floorId == fid)
            .toList(),
      );
      if (showActorPaths) _paintActorPaths(canvas, size, scene!.actorPaths);
      _paintFlags(canvas, size, flags);
      _paintFixtures(canvas, size, fixtures);
      _paintActors(canvas, size, actors);
      if (cameraPathPoints.isNotEmpty) {
        _paintCameraPath(canvas, size, cameraPathPoints);
      }
      _paintCameras(canvas, size, cameras);
      if (flyCamera != null) {
        _paintCamera(canvas, size, flyCamera!, true);
      }

      // Аннотации измерений (Req 58.4)
      _paintMeasurementAnnotations(canvas, size, scene!.measurementAnnotations);

      // Заметки поверх всех объектов (Req 34.3, 50.4)
      _paintNotes(canvas, size, scene!.notes);
    }

    // 4.5 Предпросмотр активного измерения (Req 58.1)
    if (activeMeasurementTool != null) {
      _paintMeasurementPreview(canvas, size, activeMeasurementTool!);
    }

    // 4.6 Путь наброска Quick Sketch (Req 74.1)
    if (sketchPath.length >= 2) {
      _paintSketchPath(canvas, size, sketchPath);
    }

    // 4.7 Подсказка точной длины стены и точки калибровки подложки (Этап 2)
    if (wallLengthInput != null && cursorWorldPosition != null) {
      final at = viewport.worldToScreen(cursorWorldPosition!, size);
      _drawLabel(canvas, 'Длина: $wallLengthInput м ⏎',
          at + const Offset(12, -18),
          color: AppTheme.primaryBright);
    }
    for (final p in calibrationPoints) {
      _paintSnapPoint(canvas, viewport.worldToScreen(p, size));
    }

    // 5. Индикатор масштаба
    _paintScaleBar(canvas, size);

    // 6. HUD
    _paintHUD(canvas, size);

    // Restore clip
    canvas.restore();
  }

  // ── Стены (Requirement 2.7) ───────────────────────────────────────────────

  static const Color _wallColor = AppTheme.wall;
  static const Color _wallSelectedColor = AppTheme.wallSelected;
  static const Color _wallPreviewColor = AppTheme.wallPreview;
  static const Color _snapPointColor = AppTheme.snapPoint;

  /// Рисует все стены сцены.
  void _paintWalls(Canvas canvas, Size size, List<Wall> walls) {
    for (final wall in walls) {
      final isPreview = wall.id == '__preview__';
      final isSelected = selectedIds.contains(wall.id);

      final color = isPreview
          ? _wallPreviewColor
          : isSelected
              ? _wallSelectedColor
              : _wallColor;

      // Толщина линии: минимум 2px, масштабируется с зумом
      final strokeWidth = (wall.thickness * viewport.pixelsPerMeter)
          .clamp(2.0, 20.0)
          .toDouble();

      final paint = Paint()
        ..color = color
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.square
        ..style = PaintingStyle.stroke;

      final screenStart = viewport.worldToScreen(
        Offset(wall.start.x, wall.start.y),
        size,
      );
      final screenEnd = viewport.worldToScreen(
        Offset(wall.end.x, wall.end.y),
        size,
      );

      canvas.drawLine(screenStart, screenEnd, paint);

      // Точки привязки на концах стены
      if (isSelected || isPreview) {
        _paintSnapPoint(canvas, screenStart);
        _paintSnapPoint(canvas, screenEnd);
      }

      // Подпись длины стены (при зуме > 50%)
      if (viewport.zoom > 0.5 && wall.length > 0.05) {
        _paintWallLabel(canvas, wall, screenStart, screenEnd);
      }
    }
  }

  /// Рисует точку привязки (зелёный кружок)
  void _paintSnapPoint(Canvas canvas, Offset position) {
    canvas.drawCircle(
      position,
      4.0,
      Paint()
        ..color = _snapPointColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      position,
      4.0,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  /// Рисует подпись длины стены по центру
  void _paintWallLabel(
    Canvas canvas,
    Wall wall,
    Offset screenStart,
    Offset screenEnd,
  ) {
    final mid = Offset(
      (screenStart.dx + screenEnd.dx) / 2,
      (screenStart.dy + screenEnd.dy) / 2,
    );
    final label = '${wall.length.toStringAsFixed(2)} м';
    _drawLabel(canvas, label, mid + const Offset(4, -14),
        color: const Color(0xFFBDBDBD));
  }

  /// Рисует мебель: повёрнутый прямоугольник по размерам, подпись — имя (Этап 2).
  void _paintFurniture(Canvas canvas, Size size, List<Furniture> items) {
    for (final item in items) {
      final isSelected = selectedIds.contains(item.id);
      final rad = item.rotation * math.pi / 180;
      final cosR = math.cos(rad);
      final sinR = math.sin(rad);
      final hw = item.size.width / 2;
      final hd = item.size.height / 2;
      final corners = <Offset>[];
      for (final (lx, ly) in [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]) {
        final wx = item.position.x + lx * cosR - ly * sinR;
        final wy = item.position.y + lx * sinR + ly * cosR;
        corners.add(viewport.worldToScreen(Offset(wx, wy), size));
      }
      final path = Path()..moveTo(corners[0].dx, corners[0].dy);
      for (var i = 1; i < corners.length; i++) {
        path.lineTo(corners[i].dx, corners[i].dy);
      }
      path.close();

      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected
              ? AppTheme.primary.withValues(alpha: 0.28)
              : const Color(0xFF6B543A).withValues(alpha: 0.5)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = isSelected
              ? AppTheme.primaryBright
              : const Color(0xFFC9A877)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 2.0 : 1.2,
      );

      // Пиктограмма типа мебели (архитектурный вид сверху): детали внутри
      // габаритов, когда предмет читается на экране (иначе — просто контур).
      final minSidePx =
          (item.size.width < item.size.height ? item.size.width : item.size.height) *
              viewport.pixelsPerMeter;
      if (minSidePx > 24 && viewport.zoom > 0.3) {
        Offset lp(double lx, double ly) => viewport.worldToScreen(
              Offset(
                item.position.x + lx * cosR - ly * sinR,
                item.position.y + lx * sinR + ly * cosR,
              ),
              size,
            );
        final ink = Paint()
          ..color = isSelected
              ? AppTheme.primaryBright
              : const Color(0xFFE3CBA0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..strokeCap = StrokeCap.round;
        void line(double x1, double y1, double x2, double y2) =>
            canvas.drawLine(lp(x1, y1), lp(x2, y2), ink);
        void rectAt(double cx, double cy, double w, double h) {
          final p = Path()..moveTo(lp(cx - w / 2, cy - h / 2).dx, lp(cx - w / 2, cy - h / 2).dy);
          p.lineTo(lp(cx + w / 2, cy - h / 2).dx, lp(cx + w / 2, cy - h / 2).dy);
          p.lineTo(lp(cx + w / 2, cy + h / 2).dx, lp(cx + w / 2, cy + h / 2).dy);
          p.lineTo(lp(cx - w / 2, cy + h / 2).dx, lp(cx - w / 2, cy + h / 2).dy);
          p.close();
          canvas.drawPath(p, ink);
        }

        final kind = '${item.type} ${item.name}'.toLowerCase();
        final iw = hw * 2 - 0.16, ih = hd * 2 - 0.16;
        if (kind.contains('стол') || kind.contains('table') || kind.contains('desk')) {
          rectAt(0, 0, iw, ih);
          for (final sx in const [-1.0, 1.0]) {
            rectAt(sx * (hw + 0.14), 0, 0.26, 0.26);
          }
          for (final sy in const [-1.0, 1.0]) {
            rectAt(0, sy * (hd + 0.14), 0.26, 0.26);
          }
        } else if (kind.contains('шкаф') ||
            kind.contains('wardrobe') ||
            kind.contains('closet') ||
            kind.contains('гардероб')) {
          line(0, -hd + 0.04, 0, hd - 0.04);
          canvas.drawCircle(lp(-0.07, 0), 2.2, ink..style = PaintingStyle.fill);
          canvas.drawCircle(lp(0.07, 0), 2.2, ink);
          ink.style = PaintingStyle.stroke;
        } else if (kind.contains('диван') ||
            kind.contains('sofa') ||
            kind.contains('couch')) {
          line(-hw + 0.08, -hd + 0.22, hw - 0.08, -hd + 0.22);
          line(-hw / 3, -hd + 0.22, -hw / 3, hd - 0.08);
          line(hw / 3, -hd + 0.22, hw / 3, hd - 0.08);
          line(-hw + 0.14, -hd + 0.08, -hw + 0.14, hd - 0.08);
          line(hw - 0.14, -hd + 0.08, hw - 0.14, hd - 0.08);
        } else if (kind.contains('кровать') || kind.contains('bed')) {
          rectAt(0, -hd + 0.32, iw - 0.1, 0.42);
          line(-hw + 0.08, -hd * 0.15, hw - 0.08, -hd * 0.15);
        } else if (kind.contains('стул') || kind.contains('chair')) {
          rectAt(0, 0, iw, ih);
          final back = Paint()
            ..color = ink.color
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round;
          canvas.drawLine(lp(-hw + 0.08, -hd + 0.07), lp(hw - 0.08, -hd + 0.07), back);
        } else if (kind.contains('полк') || kind.contains('shelf') || kind.contains('стеллаж')) {
          line(-hw + 0.08, -hd / 3, hw - 0.08, -hd / 3);
          line(-hw + 0.08, hd / 3, hw - 0.08, hd / 3);
        } else if (kind.contains('тумба') ||
            kind.contains('комод') ||
            kind.contains('dresser')) {
          line(-hw + 0.08, 0, hw - 0.08, 0);
          canvas.drawCircle(lp(0, -hd / 2), 2.2, ink..style = PaintingStyle.fill);
          canvas.drawCircle(lp(0, hd / 2), 2.2, ink);
          ink.style = PaintingStyle.stroke;
        } else {
          rectAt(0, 0, iw, ih);
        }
      }

      if (viewport.zoom > 0.5 && item.name.isNotEmpty) {
        final center = viewport.worldToScreen(
            Offset(item.position.x, item.position.y), size);
        _drawLabel(
            canvas,
            item.locked ? '${item.name} · лок' : item.name,
            center + const Offset(0, -6),
            color: const Color(0xFFE8D8B8));
      }
    }
  }

  // ── Quick Sketch Path (Requirement 74.1) ─────────────────────────────────

  static const Color _sketchPathColor = AppTheme.sketchPath;

  /// Рисует текущий путь наброска в виде тонкой пунктирной линии.
  ///
  /// Путь отображается в реальном времени пока пользователь рисует (Req 74.1).
  void _paintSketchPath(Canvas canvas, Size size, List<Offset> worldPath) {
    if (worldPath.length < 2) return;

    final screenPoints =
        worldPath.map((p) => viewport.worldToScreen(p, size)).toList();

    final path = Path()..moveTo(screenPoints[0].dx, screenPoints[0].dy);
    for (int i = 1; i < screenPoints.length; i++) {
      path.lineTo(screenPoints[i].dx, screenPoints[i].dy);
    }

    // Пунктирная линия через PathMetrics
    final dashPaint = Paint()
      ..color = _sketchPathColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    _drawDashedPath(canvas, path, dashPaint, dashLen: 6, gapLen: 4);

    // Точки пути — маленькие кружки для наглядности
    final dotPaint = Paint()
      ..color = _sketchPathColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.fill;

    for (final pt in screenPoints) {
      canvas.drawCircle(pt, 2.0, dotPaint);
    }
  }

  /// Рисует пунктирный путь.
  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dashLen = 8,
    double gapLen = 4,
  }) {
    final metrics = path.computeMetrics();
    for (final metric in metrics) {
      double distance = 0;
      bool drawing = true;
      while (distance < metric.length) {
        final next = distance + (drawing ? dashLen : gapLen);
        if (drawing) {
          canvas.drawPath(
            metric.extractPath(distance, next.clamp(0, metric.length)),
            paint,
          );
        }
        distance = next;
        drawing = !drawing;
      }
    }
  }

  // ── Фоновое изображение (Requirement 4.6) ────────────────────────────────

  /// Рисует фоновое изображение ниже всех объектов сцены.
  void _paintBackgroundImage(
    Canvas canvas,
    Size size,
    ui.Image image,
    SceneState scene,
  ) {
    // Ширина изображения в метрах → пикселях
    final widthPx = scene.backgroundImageScale * viewport.pixelsPerMeter;
    final aspectRatio = image.width / image.height;
    final heightPx = widthPx / aspectRatio;

    // Позиция центра изображения в мировых координатах
    final centerWorld = Offset(
      scene.backgroundImageOffsetX,
      scene.backgroundImageOffsetY,
    );
    final centerScreen = viewport.worldToScreen(centerWorld, size);

    final destRect = Rect.fromCenter(
      center: centerScreen,
      width: widthPx,
      height: heightPx,
    );

    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Color.fromRGBO(
          255, 255, 255, scene.backgroundImageOpacity.clamp(0.0, 1.0));

    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      destRect,
      paint,
    );
  }

  // ── Флаги и сетки (Requirement 42.2–42.5) ────────────────────────────────

  static const Color _flagSolidColor = AppTheme.flagSolid;
  static const Color _flagNetColor = AppTheme.flagNet;
  static const Color _flagSilkColor = AppTheme.flagSilk;
  static const Color _flagSelectedColor = AppTheme.flagSelected;
  static const Color _flagBorderColor = AppTheme.flagBorder;

  /// Рисует все флаги и сетки сцены.
  void _paintFlags(Canvas canvas, Size size, List<Flag> flags) {
    for (final flag in flags) {
      final isSelected = selectedIds.contains(flag.id);
      _paintFlag(canvas, size, flag, isSelected);
    }
  }

  void _paintFlag(Canvas canvas, Size size, Flag flag, bool isSelected) {
    final screenPos = viewport.worldToScreen(
      Offset(flag.position.x, flag.position.y),
      size,
    );

    final widthPx = flag.width * viewport.pixelsPerMeter;
    final heightPx = flag.height * viewport.pixelsPerMeter;
    final rotRad = flag.rotation * math.pi / 180;

    // Цвет заливки по типу флага
    final Color fillColor;
    switch (flag.type) {
      case FlagType.solidFlag:
        fillColor = _flagSolidColor;
      case FlagType.singleNet:
      case FlagType.doubleNet:
        fillColor = _flagNetColor;
      case FlagType.silkDiff:
        fillColor = _flagSilkColor;
    }

    final borderColor = isSelected ? _flagSelectedColor : _flagBorderColor;

    // Рисуем прямоугольник с поворотом
    canvas.save();
    canvas.translate(screenPos.dx, screenPos.dy);
    canvas.rotate(-rotRad); // Y инвертирован, поэтому отрицательный угол

    final rect =
        Rect.fromCenter(center: Offset.zero, width: widthPx, height: heightPx);

    // Заливка
    canvas.drawRect(
        rect,
        Paint()
          ..color = fillColor
          ..style = PaintingStyle.fill);

    // Штриховка для сеток
    if (flag.type == FlagType.singleNet || flag.type == FlagType.doubleNet) {
      _drawNetPattern(canvas, rect, flag.type);
    }

    // Рамка
    canvas.drawRect(
      rect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.0 : 1.0,
    );

    canvas.restore();

    // Подпись типа флага
    if (viewport.zoom > 0.4) {
      _drawLabel(
        canvas,
        flag.type.displayName,
        screenPos + Offset(-widthPx / 2, heightPx / 2 + 4),
        color: borderColor,
      );
    }
  }

  /// Рисует паттерн сетки внутри прямоугольника.
  void _drawNetPattern(Canvas canvas, Rect rect, FlagType type) {
    final spacing = type == FlagType.doubleNet ? 6.0 : 10.0;
    final patternPaint = Paint()
      ..color = const Color(0x88AAAAAA)
      ..strokeWidth = 0.5;

    // Диагональная штриховка
    var x = rect.left;
    while (x <= rect.right + rect.height) {
      canvas.drawLine(
        Offset(x, rect.top),
        Offset(x - rect.height, rect.bottom),
        patternPaint,
      );
      x += spacing;
    }
  }

  // ── Приборы (Requirement 7.6, 8.1–8.5) ───────────────────────────────────

  static const Color _fixtureColor = AppTheme.fixture;
  static const Color _fixtureSelectedColor = AppTheme.fixtureSelected;

  /// Конвертирует цветовую температуру в цвет луча.
  ///
  /// 1800–3200K → тёплый оранжево-жёлтый (вольфрам)
  /// 3200–5600K → нейтральный белый → желтоватый
  /// 5600–6500K → дневной белый
  /// >6500K → голубоватый (HMI, небо)
  Color _cctToRayColor(int kelvin) {
    final t = kelvin.clamp(1000, 40000).toDouble();
    double r, g, b;
    if (t <= 6600) {
      r = 255;
      g = (99.47 * math.log(t / 100) - 161.12).clamp(0, 255);
      b = t <= 1900
          ? 0
          : (138.52 * math.log(t / 100 - 10) - 305.04).clamp(0, 255);
    } else {
      r = (329.70 * math.pow((t / 100) - 60, -0.1332)).clamp(0, 255);
      g = (288.12 * math.pow((t / 100) - 60, -0.0755)).clamp(0, 255);
      b = 255;
    }
    return Color.fromRGBO(r.round(), g.round(), b.round(), 1.0);
  }

  /// Рисует все осветительные приборы.
  /// Стойки на плане: тренога сверху (ступица + три ноги на 120°) —
  /// отдельный символ, не путать с квадратным прибором и актёром-эллипсом.
  void _paintStands(Canvas canvas, Size size, List<Stand> stands) {
    final ppm = viewport.pixelsPerMeter;
    for (final stand in stands) {
      final pos = viewport.worldToScreen(
          Offset(stand.position.x, stand.position.y), size);
      final isSelected = selectedIds.contains(stand.id);
      final color =
          isSelected ? AppTheme.primaryBright : const Color(0xFFC9A877);
      final legLen = (0.42 * ppm).clamp(10.0, 30.0);
      final paint = Paint()
        ..color = color
        ..strokeWidth = isSelected ? 2.0 : 1.5
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 3; i++) {
        final a = -math.pi / 2 + i * 2 * math.pi / 3;
        final end = Offset(
            pos.dx + legLen * math.cos(a), pos.dy + legLen * math.sin(a));
        canvas.drawLine(pos, end, paint);
        canvas.drawCircle(
            end, 1.8, Paint()..color = color..style = PaintingStyle.fill);
      }
      final hubR = (0.05 * ppm).clamp(3.0, 7.0);
      canvas.drawCircle(
          pos, hubR, Paint()..color = color..style = PaintingStyle.fill);
      if (isSelected) {
        canvas.drawCircle(
          pos,
          hubR + 4,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
      if (viewport.zoom > 0.7) {
        _drawLabel(canvas, stand.type, pos + Offset(-legLen * 0.6, legLen + 2),
            color: color.withValues(alpha: 0.85));
      }
    }
  }

  void _paintFixtures(Canvas canvas, Size size, List<Fixture> fixtures) {
    // Сначала рисуем лучи (под иконками)
    for (final fixture in fixtures) {
      _paintLightRays(canvas, size, fixture);
    }
    // Потом иконки приборов
    for (final fixture in fixtures) {
      final isSelected = selectedIds.contains(fixture.id);
      _paintFixtureIcon(canvas, size, fixture, isSelected);
    }
  }

  /// Рисует конус света прибора (Req 8.1–8.5, 68.3–68.5).
  ///
  /// Для движущихся приборов (Req 68.3):
  /// - Направление луча определяется по pan (горизонтальный поворот головы)
  ///   относительно базового поворота прибора (rotation).
  /// - Угол конуса берётся из zoomAngle (Req 68.4).
  /// - При отсутствии pan/zoomAngle — стандартное поведение.
  void _paintLightRays(Canvas canvas, Size size, Fixture fixture) {
    final effPower = lightLevels[fixture.id] ?? fixture.power;
    final screenPos = viewport.worldToScreen(
      Offset(fixture.position.x, fixture.position.y),
      size,
    );

    // Длина луча в пикселях (пропорционально люменам)
    final rayLength = (math.sqrt(fixture.photometricData.lumens) *
            viewport.pixelsPerMeter /
            10)
        .clamp(30.0, 400.0)
        .toDouble();

    // Цвет луча: по цветовой температуре прибора (+ гель если есть)
    final cct = fixture.photometricData.colorTemperature;
    final rayColor = _cctToRayColor(cct);

    if (fixture.isMovingLight) {
      // ── Движущийся прибор (Req 68.3–68.5) ──────────────────────────────
      // Направление луча = поворот прибора (rotation) + pan головы.
      // rotation — базовое направление корпуса, pan — дополнительный поворот
      // головы относительно корпуса.
      final panDeg = fixture.pan ?? 0.0;
      final rotRad = (fixture.rotation + panDeg) * math.pi / 180;

      // Угол конуса: zoomAngle переопределяет fieldAngle (Req 68.4, 68.5).
      final effectiveFieldAngle = fixture.zoomAngle != null
          ? fixture.zoomAngle!.clamp(0.5, 180.0)
          : fixture.photometricData.fieldAngle;

      // Внутренний конус: для движущихся приборов используем beamAngle
      // (или 1/3 от fieldAngle если beamAngle совсем мал)
      final effectiveBeamAngle = fixture.photometricData.beamAngle > 0
          ? fixture.photometricData.beamAngle
          : effectiveFieldAngle / 3;

      final fieldHalf = effectiveFieldAngle * math.pi / 180 / 2;
      final beamHalf = effectiveBeamAngle * math.pi / 180 / 2;

      // Внешний конус (field angle) — более прозрачный
      _drawLightCone(canvas, screenPos, rotRad, fieldHalf, rayLength,
          rayColor.withValues(alpha: 0.10 * effPower));

      // Внутренний конус (beam angle) — более яркий
      _drawLightCone(canvas, screenPos, rotRad, beamHalf, rayLength,
          rayColor.withValues(alpha: 0.25 * effPower));

      // Линия осевого направления луча для наглядности
      _drawBeamAxis(canvas, screenPos, rotRad, rayLength,
          rayColor.withValues(alpha: 0.40 * effPower));
    } else {
      // ── Обычный прибор ───────────────────────────────────────────────────
      final rotRad = fixture.rotation * math.pi / 180;
      final beamHalf = fixture.photometricData.beamAngle * math.pi / 180 / 2;
      final fieldHalf = fixture.photometricData.fieldAngle * math.pi / 180 / 2;

      // Внешний конус (field angle)
      _drawLightCone(canvas, screenPos, rotRad, fieldHalf, rayLength,
          rayColor.withValues(alpha: 0.08 * effPower));

      // Внутренний конус (beam angle)
      _drawLightCone(canvas, screenPos, rotRad, beamHalf, rayLength,
          rayColor.withValues(alpha: 0.18 * effPower));
    }
  }

  /// Рисует осевую линию луча движущегося прибора.
  void _drawBeamAxis(
      Canvas canvas, Offset origin, double rotRad, double length, Color color) {
    final endPoint = Offset(
      origin.dx + length * math.cos(rotRad),
      origin.dy - length * math.sin(rotRad),
    );
    canvas.drawLine(
      origin,
      endPoint,
      Paint()
        ..color = color
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round,
    );
  }

  void _drawLightCone(Canvas canvas, Offset origin, double rotRad,
      double halfAngle, double length, Color color) {
    final leftAngle = rotRad - halfAngle;
    final rightAngle = rotRad + halfAngle;

    final path = Path()
      ..moveTo(origin.dx, origin.dy)
      ..lineTo(
        origin.dx + length * math.cos(leftAngle),
        origin.dy - length * math.sin(leftAngle),
      )
      ..lineTo(
        origin.dx + length * math.cos(rightAngle),
        origin.dy - length * math.sin(rightAngle),
      )
      ..close();

    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill);
  }

  /// Рисует иконку прибора (кружок с индикатором направления).
  ///
  /// Для движущихся приборов рисуется дополнительное кольцо (Req 68.3).
  void _paintFixtureIcon(
      Canvas canvas, Size size, Fixture fixture, bool isSelected) {
    final screenPos = viewport.worldToScreen(
      Offset(fixture.position.x, fixture.position.y),
      size,
    );

    final color = isSelected ? _fixtureSelectedColor : _fixtureColor;
    final side = (0.34 * viewport.pixelsPerMeter).clamp(12.0, 26.0);
    final panDeg = fixture.isMovingLight ? (fixture.pan ?? 0.0) : 0.0;
    final beamRotRad = (fixture.rotation + panDeg) * math.pi / 180;

    // Символ прибора сверху: квадратный корпус, линза спереди, шторки
    // (barn doors) раскрыты вперёд, скоба сзади. Квадрат (не круг) —
    // прибор с первого взгляда отличим от актёра-эллипса и стойки-треноги.
    canvas.save();
    canvas.translate(screenPos.dx, screenPos.dy);
    canvas.rotate(-beamRotRad);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset.zero, width: side, height: side * 0.92),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = color.withValues(alpha: isSelected ? 0.4 : 0.28)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.0 : 1.5,
    );
    // Линза
    final lensC = Offset(side * 0.16, 0);
    canvas.drawCircle(
      lensC,
      side * 0.27,
      Paint()
        ..color = color.withValues(alpha: 0.9)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      lensC,
      side * 0.27,
      Paint()
        ..color = const Color(0xFF171512)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    // Шторки и задняя скоба
    final doorPaint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(side / 2, -side * 0.3),
        Offset(side / 2 + side * 0.24, -side * 0.52), doorPaint);
    canvas.drawLine(Offset(side / 2, side * 0.3),
        Offset(side / 2 + side * 0.24, side * 0.52), doorPaint);
    canvas.drawLine(
        Offset(-side / 2, 0), Offset(-side / 2 - side * 0.2, 0), doorPaint);
    canvas.restore();

    if (fixture.isMovingLight && viewport.zoom > 0.8) {
      _drawLabel(canvas, 'ML',
          screenPos + Offset(side / 2 + 2, -side / 2 - 2),
          color: color.withValues(alpha: 0.7));
    }

    // Подпись модели
    if (viewport.zoom > 0.5) {
      _drawLabel(
        canvas,
        fixture.model,
        screenPos + Offset(-side / 2, side * 0.46 + 2),
        color: color,
      );
    }
  }

  // ── Актёры (Requirement 5.2, 5.4) ───────────────────────────────────────

  static const Color _actorColor = AppTheme.actor;
  static const Color _actorSelectedColor = AppTheme.actorSelected;

  // Приглушённая премиальная палитра дорожек (без кислотных акцентов).
  static const _pathColors = [
    Color(0xFFC07A5A),
    AppTheme.camera,
    Color(0xFF8FA876),
    Color(0xFFC9A877),
    Color(0xFF9B8EC4),
    Color(0xFFC58BA0),
  ];

  /// Маршруты актёров: линия, точки, маркер паузы «II» у точки с паузой.
  void _paintActorPaths(Canvas canvas, Size size, List<ActorPath> paths) {
    for (var pi = 0; pi < paths.length; pi++) {
      final path = paths[pi];
      if (path.points.isEmpty) continue;
      final color = _pathColors[pi % _pathColors.length];
      final pts = path.points
          .map((p) => viewport.worldToScreen(Offset(p.x, p.y), size))
          .toList();
      if (pts.length >= 2) {
        // Линия по сэмплам кривой (R3): Catmull-Rom/линейно/ease — как в анимации.
        final curvePath = Path();
        var curveFirst = true;
        const samples = 64;
        final t0 = path.points.first.time;
        final t1 = path.points.last.time;
        for (var s = 0; s <= samples; s++) {
          final sample =
              sampleActorPath(path, t0 + (t1 - t0) * s / samples);
          if (sample == null) continue;
          final sp =
              viewport.worldToScreen(Offset(sample.x, sample.y), size);
          if (curveFirst) {
            curvePath.moveTo(sp.dx, sp.dy);
            curveFirst = false;
          } else {
            curvePath.lineTo(sp.dx, sp.dy);
          }
        }
        canvas.drawPath(
          curvePath,
          Paint()
            ..color = color.withValues(alpha: 0.75)
            ..strokeWidth = 2.0
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      }
      for (var i = 0; i < path.points.length; i++) {
        final p = path.points[i];
        final selected = selectedIds.contains(p.id);
        canvas.drawCircle(
          pts[i],
          selected ? 7 : 5,
          Paint()
            ..color = selected ? Colors.white : color
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          pts[i],
          selected ? 7 : 5,
          Paint()
            ..color = Colors.black54
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
        if (p.pauseAfter > 0 && viewport.zoom > 0.4) {
          _drawLabel(canvas, 'II ${p.pauseAfter.toStringAsFixed(0)}с',
              pts[i] + const Offset(8, -8),
              color: color);
        }
      }
    }
  }

  /// Рисует всех актёров как фигуры человека с направлением взгляда.
  void _paintActors(Canvas canvas, Size size, List<Actor> actors) {
    for (final actor in actors) {
      final isSelected = selectedIds.contains(actor.id);
      _paintActor(canvas, size, actor, isSelected);
    }
  }

  void _paintActor(Canvas canvas, Size size, Actor actor, bool isSelected) {
    final pose = actorPoses[actor.id];
    final screenPos = viewport.worldToScreen(
      Offset(pose?.x ?? actor.position.x, pose?.y ?? actor.position.y),
      size,
    );

    final color = isSelected ? _actorSelectedColor : _actorColor;
    final ppm = viewport.pixelsPerMeter;
    final radius = (0.25 * ppm).clamp(8.0, 24.0);
    final angleRad = (pose?.rotation ?? actor.rotation) * math.pi / 180;

    // Символ актёра сверху: плечи (эллипс поперёк взгляда) + голова-кружок
    // спереди + короткий тик взгляда. Не путать с квадратным прибором.
    if (isSelected) {
      canvas.drawCircle(
        screenPos,
        radius * 1.45,
        Paint()
          ..color = AppTheme.primary.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
    canvas.save();
    canvas.translate(screenPos.dx, screenPos.dy);
    canvas.rotate(-angleRad);
    final shoulderW = (0.46 * ppm).clamp(13.0, 30.0);
    final shoulderD = (0.27 * ppm).clamp(8.0, 19.0);
    final shoulders =
        Rect.fromCenter(center: Offset.zero, width: shoulderW, height: shoulderD);
    canvas.drawOval(
      shoulders,
      Paint()
        ..color = color.withValues(alpha: 0.3)
        ..style = PaintingStyle.fill,
    );
    canvas.drawOval(
      shoulders,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.0 : 1.5,
    );
    // Голова — кружок по центру плеч, чуть вперёд по взгляду.
    final headR = (0.105 * ppm).clamp(4.5, 10.0);
    final headC = Offset(shoulderW * 0.16, 0);
    canvas.drawCircle(
      headC,
      headR,
      Paint()
        ..color = color.withValues(alpha: 0.95)
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      headC,
      headR,
      Paint()
        ..color = const Color(0xFF171512)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    // Тик взгляда от головы вперёд.
    canvas.drawLine(
      Offset(headC.dx + headR * 0.8, 0),
      Offset(headC.dx + headR + 5, 0),
      Paint()
        ..color = color
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();

    // Имя актёра
    if (viewport.zoom > 0.4) {
      _drawLabel(
        canvas,
        actor.name,
        screenPos + Offset(-radius, radius + 2),
        color: color,
      );
      // Облачко активной реплики над актёром (R5): тёмное стекло с золотой каймой.
      final replicaText = actorReplicaLabels[actor.id];
      if (replicaText != null && replicaText.isNotEmpty) {
        final tp = _getCachedTextPainter(
            replicaText, const Color(0xFFF0EAD8), 11);
        final w = tp.width + 12;
        final h = tp.height + 8;
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: screenPos + Offset(0, -radius - h / 2 - 4),
              width: w,
              height: h),
          const Radius.circular(6),
        );
        canvas.drawRRect(
            rect,
            Paint()
              ..color = const Color(0xF226282E)
              ..style = PaintingStyle.fill);
        canvas.drawRRect(
            rect,
            Paint()
              ..color = const Color(0xFF6B5A33)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.0);
        tp.paint(canvas, Offset(rect.left + 6, rect.top + 4));
      }
    }
  }

  // ── Камеры (Requirement 6.2, 6.4) ────────────────────────────────────────

  static const Color _cameraColor = AppTheme.camera;
  static const Color _cameraSelectedColor = AppTheme.cameraSelected;
  static const Color _fovColor = AppTheme.cameraFov;

  /// Траектория камеры кадра в плане (Шаг 5): плавная линия по сэмплам,
  /// точки с номером и временем.
  void _paintCameraPath(Canvas canvas, Size size, List<CameraPoint> points) {
    const color = AppTheme.camera;
    final sorted = [...points]..sort((a, b) => a.time.compareTo(b.time));
    if (sorted.length >= 2) {
      final duration = cameraPathDuration(sorted);
      final path = Path();
      var first = true;
      const samples = 64;
      for (var s = 0; s <= samples; s++) {
        final t = sorted.first.time +
            (duration - sorted.first.time) * s / samples;
        final pose = sampleCameraPath(sorted, t);
        if (pose == null) continue;
        final sp = viewport.worldToScreen(Offset(pose.x, pose.y), size);
        if (first) {
          path.moveTo(sp.dx, sp.dy);
          first = false;
        } else {
          path.lineTo(sp.dx, sp.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.85)
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
    for (var i = 0; i < sorted.length; i++) {
      final p = sorted[i];
      final sp = viewport.worldToScreen(Offset(p.x, p.y), size);
      final selected = selectedIds.contains(p.id);
      canvas.drawCircle(
        sp,
        selected ? 8 : 6,
        Paint()
          ..color = selected ? Colors.white : color
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        sp,
        selected ? 8 : 6,
        Paint()
          ..color = Colors.black54
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      if (viewport.zoom > 0.35) {
        _drawLabel(canvas, '${i + 1} · ${p.time.toStringAsFixed(1)}с',
            sp + const Offset(9, -10),
            color: color);
      }
    }
  }

  /// Рисует все камеры с конусом FOV.
  void _paintCameras(Canvas canvas, Size size, List<Camera> cameras) {
    for (final camera in cameras) {
      final isSelected = selectedIds.contains(camera.id);
      _paintCamera(canvas, size, camera, isSelected);
    }
  }

  void _paintCamera(Canvas canvas, Size size, Camera camera, bool isSelected) {
    final screenPos = viewport.worldToScreen(
      Offset(camera.position.x, camera.position.y),
      size,
    );

    final color = isSelected ? _cameraSelectedColor : _cameraColor;
    final bodySize = (0.2 * viewport.pixelsPerMeter).clamp(8.0, 20.0);

    // Корпус камеры повёрнут по yaw: прямоугольник + объектив-трапеция
    // спереди и видоискатель сзади сверху.
    final rotRadCam = camera.rotation * math.pi / 180;
    canvas.save();
    canvas.translate(screenPos.dx, screenPos.dy);
    canvas.rotate(-rotRadCam);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: bodySize * 2,
      height: bodySize * 1.4,
    );
    final bodyRRect = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..color = color.withValues(alpha: 0.3)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      bodyRRect,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.0 : 1.5,
    );
    final lens = Path()
      ..moveTo(bodySize, -bodySize * 0.42)
      ..lineTo(bodySize * 1.4, 0)
      ..lineTo(bodySize, bodySize * 0.42)
      ..close();
    canvas.drawPath(
      lens,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      lens,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawRect(
      Rect.fromLTWH(-bodySize * 0.55, -bodySize * 0.95, bodySize * 0.6,
          bodySize * 0.3),
      Paint()
        ..color = color.withValues(alpha: 0.7)
        ..style = PaintingStyle.fill,
    );
    canvas.restore();

    // Конус FOV
    final fovRad = camera.fieldOfView * math.pi / 180;
    final rotRad = camera.rotation * math.pi / 180;
    final fovLength = (5.0 * viewport.pixelsPerMeter).clamp(40.0, 300.0);

    final leftAngle = rotRad + fovRad / 2;
    final rightAngle = rotRad - fovRad / 2;

    final fovPath = Path()
      ..moveTo(screenPos.dx, screenPos.dy)
      ..lineTo(
        screenPos.dx + fovLength * math.cos(leftAngle),
        screenPos.dy - fovLength * math.sin(leftAngle),
      )
      ..lineTo(
        screenPos.dx + fovLength * math.cos(rightAngle),
        screenPos.dy - fovLength * math.sin(rightAngle),
      )
      ..close();

    canvas.drawPath(
      fovPath,
      Paint()
        ..color = _fovColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      fovPath,
      Paint()
        ..color = color.withValues(alpha: 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Имя камеры
    if (viewport.zoom > 0.4) {
      _drawLabel(
        canvas,
        '${camera.name} ${camera.focalLength.toStringAsFixed(0)}мм',
        screenPos + Offset(-bodySize, bodySize + 2),
        color: color,
      );
    }
  }

  // ── Проёмы (Requirement 3.6) ─────────────────────────────────────────────

  static const Color _openingGapColor = AppTheme.openingGap;
  static const Color _windowSillColor = AppTheme.windowSill;
  static const Color _openingSelectedColor = AppTheme.openingSelected;

  /// Рисует все проёмы сцены поверх стен.
  ///
  /// Проём рисуется как:
  /// - Закрашенный прямоугольник цветом фона (имитация дыры в стене)
  /// - Для окон — дополнительная линия подоконника
  void _paintOpenings(
    Canvas canvas,
    Size size,
    List<Wall> walls,
    List<Opening> openings,
  ) {
    // Строим карту стен по ID для быстрого доступа
    final wallMap = {for (final w in walls) w.id: w};

    for (final opening in openings) {
      final wall = wallMap[opening.wallId];
      if (wall == null) continue;

      final isSelected = selectedIds.contains(opening.id);
      _paintOpening(canvas, size, opening, wall, isSelected);
    }
  }

  void _paintOpening(
    Canvas canvas,
    Size size,
    Opening opening,
    Wall wall,
    bool isSelected,
  ) {
    final wallLen = wall.length;
    if (wallLen < 1e-6) return;

    // Направление стены (единичный вектор)
    final dirX = (wall.end.x - wall.start.x) / wallLen;
    final dirY = (wall.end.y - wall.start.y) / wallLen;

    // Нормаль к стене
    final normX = -dirY;
    final normY = dirX;

    // Центр проёма вдоль стены
    final centerPos = opening.position;
    final halfWidth = opening.width / 2;

    // Мировые координаты краёв проёма
    final leftWorld = Offset(
      wall.start.x + (centerPos - halfWidth) * dirX,
      wall.start.y + (centerPos - halfWidth) * dirY,
    );
    final rightWorld = Offset(
      wall.start.x + (centerPos + halfWidth) * dirX,
      wall.start.y + (centerPos + halfWidth) * dirY,
    );

    // Экранные координаты
    final leftScreen = viewport.worldToScreen(leftWorld, size);
    final rightScreen = viewport.worldToScreen(rightWorld, size);

    // Толщина стены в пикселях (для рисования "дыры")
    final wallThickPx =
        (wall.thickness * viewport.pixelsPerMeter).clamp(3.0, 30.0);

    // Нормаль в экранных координатах (масштабированная)
    final normScreenX = normX * wallThickPx;
    final normScreenY = -normY * wallThickPx; // Y инвертирован

    // Четыре угла прямоугольника проёма
    final p1 = leftScreen + Offset(normScreenX, normScreenY);
    final p2 = rightScreen + Offset(normScreenX, normScreenY);
    final p3 = rightScreen - Offset(normScreenX, normScreenY);
    final p4 = leftScreen - Offset(normScreenX, normScreenY);

    final path = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..close();

    // Закрашиваем цветом фона (имитация дыры)
    canvas.drawPath(
      path,
      Paint()
        ..color = _openingGapColor
        ..style = PaintingStyle.fill,
    );

    // Рамка проёма
    final borderColor =
        isSelected ? _openingSelectedColor : const Color(0xFF546E7A);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.0 : 1.0,
    );

    // Для окон — линия подоконника
    if (opening.type == OpeningType.window) {
      canvas.drawLine(
        leftScreen,
        rightScreen,
        Paint()
          ..color = _windowSillColor
          ..strokeWidth = 2.0,
      );
    }

    // Подпись ширины при выделении
    if (isSelected && viewport.zoom > 0.5) {
      final mid = Offset(
        (leftScreen.dx + rightScreen.dx) / 2,
        (leftScreen.dy + rightScreen.dy) / 2,
      );
      _drawLabel(
        canvas,
        '${opening.width.toStringAsFixed(2)} м',
        mid + const Offset(4, -14),
        color: _openingSelectedColor,
      );
    }
  }

  // ── Групповые операции (Requirement 17.4, 17.5) ──────────────────────────
  // Реализованы через SelectionController — перемещение нескольких объектов
  // обрабатывается в CanvasView при onPanUpdate с проверкой selectedIds.
  // Панель свойств показывает общие свойства через SelectionState.single.

  // ── Фон ───────────────────────────────────────────────────────────────────

  void _paintBackground(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = _backgroundColor,
    );
  }

  // ── Сетка ─────────────────────────────────────────────────────────────────

  /// Рисует сетку с адаптивной плотностью в зависимости от зума.
  ///
  /// Алгоритм:
  /// 1. Вычисляем эффективный шаг сетки в пикселях.
  /// 2. Если мелкая сетка слишком плотная (< _minPixelSpacing), пропускаем её.
  /// 3. Всегда рисуем крупную сетку (1 м) и оси координат.
  /// 4. Добавляем подписи к крупным линиям.
  void _paintGrid(Canvas canvas, Size size) {
    final ppm = viewport.pixelsPerMeter; // пикселей на метр

    // Пиксельный шаг для мелкой и крупной сетки
    final minorPixelStep = gridStepM * ppm;
    final majorPixelStep = _majorGridStep * ppm;

    // Определяем, какие уровни сетки рисовать
    final drawMinor = minorPixelStep >= _minPixelSpacing;
    final drawMajor = majorPixelStep >= _minPixelSpacing;

    // Вычисляем видимую область в мировых координатах
    final topLeft = viewport.screenToWorld(Offset.zero, size);
    final bottomRight = viewport.screenToWorld(
      Offset(size.width, size.height),
      size,
    );

    final worldLeft = topLeft.dx;
    final worldRight = bottomRight.dx;
    final worldTop = topLeft.dy; // Y инвертирован: top > bottom
    final worldBottom = bottomRight.dy;

    // ── Мелкая сетка (10 см) ──────────────────────────────────────────────
    if (drawMinor) {
      final minorPaint = Paint()
        ..color = _gridMinorColor
        ..strokeWidth = 0.5;

      _drawGridLines(
        canvas,
        size,
        step: gridStepM,
        worldLeft: worldLeft,
        worldRight: worldRight,
        worldTop: worldTop,
        worldBottom: worldBottom,
        paint: minorPaint,
        skipMultiplesOf: _majorGridStep, // крупные линии рисуем отдельно
      );
    }

    // ── Крупная сетка (1 м) ───────────────────────────────────────────────
    if (drawMajor) {
      final majorPaint = Paint()
        ..color = _gridMajorColor
        ..strokeWidth = 1.0;

      _drawGridLines(
        canvas,
        size,
        step: _majorGridStep,
        worldLeft: worldLeft,
        worldRight: worldRight,
        worldTop: worldTop,
        worldBottom: worldBottom,
        paint: majorPaint,
        skipMultiplesOf: null,
      );
    }

    // ── Оси координат ─────────────────────────────────────────────────────
    _paintAxes(canvas, size, worldLeft, worldRight, worldTop, worldBottom);

    // ── Подписи координат ─────────────────────────────────────────────────
    if (drawMajor) {
      _paintCoordinateLabels(
        canvas,
        size,
        step: _majorGridStep,
        worldLeft: worldLeft,
        worldRight: worldRight,
        worldTop: worldTop,
        worldBottom: worldBottom,
      );
    }
  }

  /// Рисует вертикальные и горизонтальные линии сетки с заданным шагом.
  ///
  /// Использует [Path] для батчинга всех линий в одну draw-операцию,
  /// что значительно эффективнее вызовов [Canvas.drawLine] в цикле.
  void _drawGridLines(
    Canvas canvas,
    Size size, {
    required double step,
    required double worldLeft,
    required double worldRight,
    required double worldTop,
    required double worldBottom,
    required Paint paint,
    double? skipMultiplesOf,
  }) {
    final path = Path();

    // Вертикальные линии (по X)
    final startX = (worldLeft / step).floor() * step;
    var x = startX;
    while (x <= worldRight + step) {
      if (skipMultiplesOf == null || !_isMultipleOf(x, skipMultiplesOf)) {
        final screenX = _worldXToScreen(x, size);
        path.moveTo(screenX, 0);
        path.lineTo(screenX, size.height);
      }
      x += step;
    }

    // Горизонтальные линии (по Y, с учётом инверсии)
    final startY = (worldBottom / step).floor() * step;
    var y = startY;
    while (y <= worldTop + step) {
      if (skipMultiplesOf == null || !_isMultipleOf(y, skipMultiplesOf)) {
        final screenY = _worldYToScreen(y, size);
        path.moveTo(0, screenY);
        path.lineTo(size.width, screenY);
      }
      y += step;
    }

    canvas.drawPath(path, paint);
  }

  /// Рисует оси координат (X и Y через начало координат)
  void _paintAxes(
    Canvas canvas,
    Size size,
    double worldLeft,
    double worldRight,
    double worldTop,
    double worldBottom,
  ) {
    final axisPaint = Paint()
      ..color = _gridOriginColor
      ..strokeWidth = 1.5;

    // Ось X (y = 0)
    if (worldBottom <= 0 && 0 <= worldTop) {
      final screenY = _worldYToScreen(0, size);
      canvas.drawLine(
          Offset(0, screenY), Offset(size.width, screenY), axisPaint);
    }

    // Ось Y (x = 0)
    if (worldLeft <= 0 && 0 <= worldRight) {
      final screenX = _worldXToScreen(0, size);
      canvas.drawLine(
          Offset(screenX, 0), Offset(screenX, size.height), axisPaint);
    }
  }

  /// Рисует подписи координат вдоль осей
  void _paintCoordinateLabels(
    Canvas canvas,
    Size size, {
    required double step,
    required double worldLeft,
    required double worldRight,
    required double worldTop,
    required double worldBottom,
  }) {
    // Позиция подписей: прижаты к краю экрана, но не выходят за него
    const labelMargin = 4.0;
    const labelOffsetFromAxis = 2.0;

    // Экранная Y-позиция оси X (для подписей по X)
    double labelY = _worldYToScreen(0, size) + labelOffsetFromAxis;
    labelY =
        labelY.clamp(labelMargin, size.height - _labelFontSize - labelMargin);

    // Экранная X-позиция оси Y (для подписей по Y)
    double labelX = _worldXToScreen(0, size) + labelOffsetFromAxis;
    labelX = labelX.clamp(labelMargin, size.width - 40.0);

    final startX = (worldLeft / step).floor() * step;
    var x = startX;
    while (x <= worldRight + step) {
      if (x.abs() > step * 0.01) {
        // Пропускаем 0 (рисуем отдельно)
        final screenX = _worldXToScreen(x, size);
        if (screenX > labelMargin && screenX < size.width - labelMargin) {
          _drawLabel(
            canvas,
            _formatCoordinate(x),
            Offset(screenX + 2, labelY),
          );
        }
      }
      x += step;
    }

    final startY = (worldBottom / step).floor() * step;
    var y = startY;
    while (y <= worldTop + step) {
      if (y.abs() > step * 0.01) {
        final screenY = _worldYToScreen(y, size);
        if (screenY > labelMargin && screenY < size.height - labelMargin) {
          _drawLabel(
            canvas,
            _formatCoordinate(y),
            Offset(labelX, screenY - _labelFontSize - 2),
          );
        }
      }
      y += step;
    }

    // Подпись начала координат
    final originScreenX = _worldXToScreen(0, size);
    final originScreenY = _worldYToScreen(0, size);
    if (originScreenX > 0 &&
        originScreenX < size.width &&
        originScreenY > 0 &&
        originScreenY < size.height) {
      _drawLabel(canvas, '0', Offset(originScreenX + 2, originScreenY + 2));
    }
  }

  // ── Заметки (Requirement 34.3, 50.1–50.4) ─────────────────────────────────

  static const Color _noteMarkerFill = AppTheme.noteMarkerFill;
  static const Color _noteMarkerBorder = AppTheme.noteMarkerBorder;
  static const Color _noteMarkerSelected = AppTheme.noteMarkerSelected;

  /// Рисует все маркеры заметок поверх остальных объектов (Req 34.3).
  void _paintNotes(Canvas canvas, Size size, List<Note> notes) {
    for (final note in notes) {
      final isSelected = selectedIds.contains(note.id);
      _paintNoteMarker(canvas, size, note, isSelected);
    }
  }

  /// Рисует числовой маркер заметки — жёлтый кружок с номером (Req 34.3).
  void _paintNoteMarker(Canvas canvas, Size size, Note note, bool isSelected) {
    final screenPos = viewport.worldToScreen(
      Offset(note.position.x, note.position.y),
      size,
    );

    const radius = 12.0;

    final fillColor = isSelected ? _noteMarkerSelected : _noteMarkerFill;
    final borderColor = isSelected ? _noteMarkerSelected : _noteMarkerBorder;

    // Тень для разделения с фоном
    canvas.drawCircle(
      screenPos + const Offset(1.5, 1.5),
      radius,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..style = PaintingStyle.fill,
    );

    // Заливка маркера
    canvas.drawCircle(
      screenPos,
      radius,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Граница маркера
    canvas.drawCircle(
      screenPos,
      radius,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.5 : 1.5,
    );

    // Номер внутри кружка
    final numberText = '${note.number}';
    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          color: _noteMarkerBorder,
          fontSize: numberText.length > 1 ? 9.0 : 11.0,
          fontWeight: FontWeight.bold,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(
      canvas,
      Offset(
        screenPos.dx - tp.width / 2,
        screenPos.dy - tp.height / 2,
      ),
    );

    // Назначение роли — маленькая метка при большом зуме
    if (viewport.zoom > 0.6 && note.assignedRole != NoteRole.none) {
      _drawLabel(
        canvas,
        note.assignedRole.displayName,
        screenPos + const Offset(-radius, radius + 3),
        color: _noteMarkerFill,
        fontSize: 9.0,
      );
    }
  }

  // ── Аннотации измерений (Requirement 58.4) ───────────────────────────────

  static const Color _measurementColor = AppTheme.measurement;
  static const Color _measurementEndpointColor = AppTheme.measurementEndpoint;
  static const double _measurementStrokeWidth = 1.5;
  static const double _arrowSize = 8.0;

  /// Рисует все постоянные аннотации измерений.
  void _paintMeasurementAnnotations(
    Canvas canvas,
    Size size,
    List<MeasurementAnnotation> annotations,
  ) {
    for (final annotation in annotations) {
      _paintMeasurementAnnotation(canvas, size, annotation,
          color: _measurementColor);
    }
  }

  /// Рисует одну аннотацию измерения.
  void _paintMeasurementAnnotation(
    Canvas canvas,
    Size size,
    MeasurementAnnotation annotation, {
    required Color color,
    bool dashed = false,
  }) {
    final screenStart = viewport.worldToScreen(
        Offset(annotation.startPoint.x, annotation.startPoint.y), size);
    final screenEnd = viewport.worldToScreen(
        Offset(annotation.endPoint.x, annotation.endPoint.y), size);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = _measurementStrokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (dashed) {
      _drawDashedLine(canvas, screenStart, screenEnd, linePaint);
    } else {
      canvas.drawLine(screenStart, screenEnd, linePaint);
    }

    // Стрелки на концах
    _drawArrowhead(canvas, screenEnd, screenStart, color);
    _drawArrowhead(canvas, screenStart, screenEnd, color);

    // Точки на концах
    final dotPaint = Paint()
      ..color = _measurementEndpointColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(screenStart, 3.5, dotPaint);
    canvas.drawCircle(screenEnd, 3.5, dotPaint);

    // Метка посередине
    final mid = Offset(
      (screenStart.dx + screenEnd.dx) / 2,
      (screenStart.dy + screenEnd.dy) / 2,
    );
    _drawLabel(
      canvas,
      annotation.displayLabel,
      mid + const Offset(4, -14),
      color: color,
    );
  }

  /// Рисует предпросмотр измерения (пунктирная линия + живая метка).
  void _paintMeasurementPreview(
      Canvas canvas, Size size, MeasurementTool tool) {
    final start = tool.startPoint;
    final end = tool.previewEnd;
    if (start == null || end == null) return;

    const previewColor = Color(0xFFFFEB3B); // жёлтый для предпросмотра
    final preview = MeasurementAnnotation(
      id: '__preview__',
      startPoint: start,
      endPoint: end,
    );
    _paintMeasurementAnnotation(canvas, size, preview,
        color: previewColor, dashed: true);
  }

  /// Рисует стрелку от [from] к [to] на конце [to].
  void _drawArrowhead(Canvas canvas, Offset from, Offset to, Color color) {
    final dx = to.dx - from.dx;
    final dy = to.dy - from.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 1e-6) return;

    final nx = dx / len;
    final ny = dy / len;

    final p1 = to -
        Offset(nx * _arrowSize + ny * _arrowSize * 0.5,
            ny * _arrowSize - nx * _arrowSize * 0.5);
    final p2 = to -
        Offset(nx * _arrowSize - ny * _arrowSize * 0.5,
            ny * _arrowSize + nx * _arrowSize * 0.5);

    final path = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();

    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill);
  }

  /// Рисует пунктирную линию между двумя точками.
  void _drawDashedLine(Canvas canvas, Offset start, Offset end, Paint paint) {
    const dashLen = 8.0;
    const gapLen = 5.0;

    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final totalLen = math.sqrt(dx * dx + dy * dy);
    if (totalLen < 1e-6) return;

    final nx = dx / totalLen;
    final ny = dy / totalLen;

    double traveled = 0.0;
    bool drawing = true;

    while (traveled < totalLen) {
      final segLen = math.min(drawing ? dashLen : gapLen, totalLen - traveled);
      if (drawing) {
        final s = Offset(start.dx + nx * traveled, start.dy + ny * traveled);
        final e = Offset(start.dx + nx * (traveled + segLen),
            start.dy + ny * (traveled + segLen));
        canvas.drawLine(s, e, paint);
      }
      traveled += segLen;
      drawing = !drawing;
    }
  }

  // ── Индикатор масштаба (scale bar) ────────────────────────────────────────
  /// Рисует линейку масштаба в нижнем левом углу.
  ///
  /// Длина линейки выбирается как «красивое» число метров (0.1, 0.5, 1, 2, 5, 10…)
  /// так, чтобы она занимала 80–150 пикселей.
  void _paintScaleBar(Canvas canvas, Size size) {
    const margin = 16.0;
    const barHeight = 4.0;
    const targetMinPx = 80.0;
    const targetMaxPx = 150.0;

    final ppm = viewport.pixelsPerMeter;

    // Выбираем «красивый» шаг
    final niceSteps = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0];
    double barMeters = niceSteps.first;
    for (final step in niceSteps) {
      final px = step * ppm;
      if (px >= targetMinPx && px <= targetMaxPx) {
        barMeters = step;
        break;
      }
      if (px < targetMinPx) barMeters = step;
    }

    final barPx = barMeters * ppm;
    const barLeft = margin;
    final barTop = size.height - margin - barHeight - _labelFontSize - 4;

    final barPaint = Paint()
      ..color = _scaleBarColor
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // Горизонтальная линия
    canvas.drawLine(
      Offset(barLeft, barTop + barHeight / 2),
      Offset(barLeft + barPx, barTop + barHeight / 2),
      barPaint,
    );
    // Левый засечка
    canvas.drawLine(
      Offset(barLeft, barTop),
      Offset(barLeft, barTop + barHeight),
      barPaint,
    );
    // Правый засечка
    canvas.drawLine(
      Offset(barLeft + barPx, barTop),
      Offset(barLeft + barPx, barTop + barHeight),
      barPaint,
    );

    // Подпись
    final label = barMeters >= 1.0
        ? '${barMeters.toStringAsFixed(0)} м'
        : '${(barMeters * 100).toStringAsFixed(0)} см';
    _drawLabel(
      canvas,
      label,
      Offset(barLeft, barTop + barHeight + 2),
      color: _scaleBarColor,
    );
  }

  // ── HUD (зум + координаты курсора) ────────────────────────────────────────

  void _paintHUD(Canvas canvas, Size size) {
    const margin = 8.0;

    // Масштаб на холсте не дублируем: единственный индикатор — в статус-строке.
    // Координаты курсора оставляем рядом с ним.

    // Координаты курсора
    if (cursorWorldPosition != null) {
      final cx = cursorWorldPosition!.dx;
      final cy = cursorWorldPosition!.dy;
      final coordText =
          'X: ${cx.toStringAsFixed(2)} м  Y: ${cy.toStringAsFixed(2)} м';
      _drawLabel(
        canvas,
        coordText,
        Offset(size.width - 200, margin + _zoomFontSize + 4),
        color: _zoomTextColor,
        fontSize: _labelFontSize,
      );
    }
  }

  // ── Вспомогательные методы ────────────────────────────────────────────────

  /// Мировая X → экранная X
  double _worldXToScreen(double worldX, Size size) {
    final cx = size.width / 2 + viewport.offset.dx;
    return cx + worldX * viewport.pixelsPerMeter;
  }

  /// Мировая Y → экранная Y (инверсия: мировой Y растёт вверх)
  double _worldYToScreen(double worldY, Size size) {
    final cy = size.height / 2 + viewport.offset.dy;
    return cy - worldY * viewport.pixelsPerMeter;
  }

  /// Проверяет, является ли значение кратным заданному шагу (с допуском)
  bool _isMultipleOf(double value, double step) {
    if (step == 0) return false;
    final remainder = (value / step).abs() % 1.0;
    return remainder < 1e-9 || remainder > 1.0 - 1e-9;
  }

  /// Форматирует координату в метрах: целые без дробной части, дробные с 2 знаками
  String _formatCoordinate(double meters) {
    if (meters == meters.roundToDouble()) {
      return '${meters.toInt()}';
    }
    return meters.toStringAsFixed(2);
  }

  // ── TextPainter cache ────────────────────────────────────────────────────
  // Re-using a small LRU-style map avoids creating a new TextPainter per
  // label on every paint call. The key is (text, color.value, fontSize).
  // We cap the cache at 64 entries to bound memory usage.

  static final Map<String, TextPainter> _textCache = {};
  static const int _textCacheMax = 64;

  /// Рисует текстовую подпись
  void _drawLabel(
    Canvas canvas,
    String text,
    Offset position, {
    Color color = _labelColor,
    double fontSize = _labelFontSize,
  }) {
    final painter = _getCachedTextPainter(text, color, fontSize);
    painter.paint(canvas, position);
  }

  /// Returns a cached [TextPainter] for the given arguments, creating one if
  /// necessary. The cache is bounded at [_textCacheMax] entries.
  static TextPainter _getCachedTextPainter(
      String text, Color color, double fontSize) {
    final key = '$text|${color.toARGB32()}|$fontSize';
    final cached = _textCache[key];
    if (cached != null) return cached;

    // Evict oldest entry when at capacity.
    if (_textCache.length >= _textCacheMax) {
      _textCache.remove(_textCache.keys.first);
    }

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    _textCache[key] = painter;
    return painter;
  }

  @override
  bool shouldRepaint(CanvasPainter oldDelegate) {
    bool mapsEq(Map<dynamic, dynamic> a, Map<dynamic, dynamic> b) {
      if (a.length != b.length) return false;
      for (final e in a.entries) {
        if (b[e.key] != e.value) return false;
      }
      return true;
    }

    bool offsetsEq(List<Offset> a, List<Offset> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    bool cameraPointsEq(List<CameraPoint> a, List<CameraPoint> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        final x = a[i], y = b[i];
        if (!identical(x, y) &&
            (x.id != y.id ||
                x.time != y.time ||
                x.x != y.x ||
                x.y != y.y ||
                x.yaw != y.yaw)) {
          return false;
        }
      }
      return true;
    }

    final flyA = oldDelegate.flyCamera;
    final flyB = flyCamera;
    final flyEq = identical(flyA, flyB) ||
        (flyA != null &&
            flyB != null &&
            flyA.id == flyB.id &&
            flyA.position == flyB.position &&
            flyA.rotation == flyB.rotation &&
            flyA.tilt == flyB.tilt);

    return oldDelegate.viewport != viewport ||
        oldDelegate.scene != scene ||
        oldDelegate.selectedIds != selectedIds ||
        oldDelegate.backgroundImage != backgroundImage ||
        oldDelegate.cursorWorldPosition != cursorWorldPosition ||
        oldDelegate.activeFloorId != activeFloorId ||
        oldDelegate.activeMeasurementTool != activeMeasurementTool ||
        oldDelegate.sketchPath != sketchPath ||
        oldDelegate.hoveredNoteId != hoveredNoteId ||
        oldDelegate.wallLengthInput != wallLengthInput ||
        !offsetsEq(oldDelegate.calibrationPoints, calibrationPoints) ||
        oldDelegate.showActorPaths != showActorPaths ||
        !mapsEq(oldDelegate.actorPoses, actorPoses) ||
        !cameraPointsEq(oldDelegate.cameraPathPoints, cameraPathPoints) ||
        !flyEq ||
        !mapsEq(oldDelegate.actorReplicaLabels, actorReplicaLabels) ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.gridStepM != gridStepM ||
        !mapsEq(oldDelegate.lightLevels, lightLevels);
  }
}
