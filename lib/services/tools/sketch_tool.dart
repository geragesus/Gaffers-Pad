import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/wall.dart';
import '../../utils/path_simplifier.dart';
import '../../views/dialogs/precise_plan_dialog.dart';
import 'tool.dart';

/// Инструмент быстрого наброска стен от руки (Quick Sketch Mode).
///
/// Реализует требования 74.1–74.5:
/// - 74.1: Рисование стен без ввода размеров (произвольное перетаскивание)
/// - 74.2: Автоматическое упрощение нарисованного пути в прямые отрезки
/// - 74.3: Привязка упрощённых точек к сетке 10 см
/// - 74.4–74.5: Конвертация в точный план через [convertToPrecisePlan]
///
/// Паттерн: Tool interface с onPointerDown / onPointerMove / onPointerUp.
/// Sketch хранит путь в специальном объекте-стене с id `__sketch__`.
class SketchTool extends Tool {
  const SketchTool();

  static const _uuid = Uuid();

  /// Порог упрощения Ramer-Douglas-Peucker в метрах.
  /// 0.10 м (10 см) — оптимальный баланс между точностью и чистотой.
  static const double _simplifyEpsilon = 0.10;

  /// Шаг привязки к сетке (метры).
  static const double _gridStep = 0.1;

  @override
  String get name => 'Быстрый набросок';

  @override
  IconData get icon => Icons.edit_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  // ── Pointer events ────────────────────────────────────────────────────────

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return; // только левая кнопка

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snap(worldPoint);

    // Инициализируем набросок: специальный маркер __sketch__ хранит
    // текущий путь в поле start (первая точка) и end (последняя точка).
    // Для хранения промежуточного пути используем Wall с id __sketch__
    // и дополнительно прячем счётчик точек в метаданные через _SketchState.
    _SketchState.instance.begin(snapped);

    // Добавляем маркер-стену наброска в сцену для перерисовки
    final sketchWall = Wall(
      id: '__sketch__',
      start: Point(snapped.dx, snapped.dy),
      end: Point(snapped.dx, snapped.dy),
    );
    context.updateScene(
      context.scene.copyWith(walls: [...context.scene.walls, sketchWall]),
    );
  }

  @override
  void onPointerMove(PointerMoveEvent event, ToolContext context) {
    if (!_SketchState.instance.isActive) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    // Добавляем точку с прореживанием (только если смещение > 1 см)
    _SketchState.instance.addPoint(worldPoint);

    // Обновляем конечную точку маркера-стены для перерисовки
    final idx = _findSketchIndex(context.scene);
    if (idx < 0) return;

    final last = _SketchState.instance.path.last;
    final updated = context.scene.walls[idx].copyWith(
      end: Point(last.dx, last.dy),
    );
    context.updateScene(context.scene.updateWallAt(idx, updated));
  }

  @override
  void onPointerUp(PointerUpEvent event, ToolContext context) {
    if (!_SketchState.instance.isActive) return;

    final path = _SketchState.instance.path;
    _SketchState.instance.end();

    // Убираем маркер-стену наброска
    final idx = _findSketchIndex(context.scene);
    var scene = idx >= 0 ? context.scene.removeWallAt(idx) : context.scene;

    if (path.length < 2) {
      context.updateScene(scene);
      return;
    }

    // Упрощаем путь алгоритмом Ramer-Douglas-Peucker (Req 74.2)
    final simplified = PathSimplifier.simplifyPath(path, _simplifyEpsilon);

    // Привязываем к сетке 10 см (Req 74.3)
    final snapped = PathSimplifier.snapAllToGrid(simplified, _gridStep);

    // Создаём Wall-объекты для каждого сегмента (Req 74.1)
    for (int i = 0; i < snapped.length - 1; i++) {
      final s = snapped[i];
      final e = snapped[i + 1];
      // Пропускаем нулевые сегменты
      if ((s - e).distance < 0.01) continue;

      final wall = Wall(
        id: _uuid.v4(),
        start: Point(s.dx, s.dy),
        end: Point(e.dx, e.dy),
      );
      scene = scene.addWall(wall);
    }

    context.updateScene(scene);
  }

  @override
  void onPointerCancel(PointerCancelEvent event, ToolContext context) {
    _SketchState.instance.end();
    final idx = _findSketchIndex(context.scene);
    if (idx >= 0) {
      context.updateScene(context.scene.removeWallAt(idx));
    }
  }

  // ── Convert to Precise Plan (Req 74.4, 74.5) ─────────────────────────────

  /// Открывает диалог «Конвертировать в точный план».
  ///
  /// [context] — BuildContext для отображения диалога.
  /// [sketchWalls] — стены наброска, которые нужно уточнить.
  /// [onResult] — callback с обновлёнными стенами после подтверждения.
  Future<void> convertToPrecisePlan(
    BuildContext buildContext,
    List<Wall> sketchWalls,
    void Function(List<Wall> updatedWalls) onResult,
  ) async {
    if (sketchWalls.isEmpty) return;

    final result = await showDialog<List<Wall>>(
      context: buildContext,
      barrierDismissible: false,
      builder: (ctx) => PrecisePlanDialog(walls: sketchWalls),
    );

    if (result != null) {
      onResult(result);
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Offset _snap(Offset p) {
    return Offset(
      (p.dx / _gridStep).round() * _gridStep,
      (p.dy / _gridStep).round() * _gridStep,
    );
  }

  int _findSketchIndex(dynamic scene) {
    for (var i = 0; i < scene.walls.length; i++) {
      if (scene.walls[i].id == '__sketch__') return i;
    }
    return -1;
  }

  // ── Expose current sketch path for canvas rendering ───────────────────────

  /// Текущий путь наброска (для отрисовки пунктирной линии во время рисования).
  ///
  /// Возвращает пустой список если набросок не активен.
  static List<Offset> get currentSketchPath => _SketchState.instance.path;

  /// Возвращает true, если в данный момент ведётся набросок.
  static bool get isActive => _SketchState.instance.isActive;

  // ── Angle snapping helper (for "clean up angles" in Convert) ─────────────

  /// Округляет угол до ближайшего из 0°, 45°, 90°, 135°, 180°, 225°, 270°, 315°.
  static double snapAngle(double angleDeg) {
    const step = 45.0;
    return (angleDeg / step).round() * step;
  }

  /// Перестраивает конечную точку стены с угловым привязыванием.
  ///
  /// [start] — начальная точка (неизменна).
  /// [end] — желаемая конечная точка (будет скорректирована).
  /// [newLength] — новая длина (метры); null = сохранить оригинальную длину.
  static Offset rebuildEnd(Offset start, Offset end, {double? newLength}) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final originalLength = math.sqrt(dx * dx + dy * dy);
    final len = newLength ?? originalLength;
    if (len < 1e-6) return end;

    final angleDeg = math.atan2(dy, dx) * 180 / math.pi;
    final snappedDeg = snapAngle(angleDeg);
    final snappedRad = snappedDeg * math.pi / 180;

    return Offset(
      start.dx + len * math.cos(snappedRad),
      start.dy + len * math.sin(snappedRad),
    );
  }
}

// ── Internal singleton sketch state ──────────────────────────────────────────

/// Хранит путь текущего наброска.
///
/// Синглтон: SketchTool — const, поэтому состояние вынесено наружу.
class _SketchState {
  _SketchState._();
  static final _SketchState instance = _SketchState._();

  final List<Offset> _path = [];
  bool _active = false;

  bool get isActive => _active;
  List<Offset> get path => List.unmodifiable(_path);

  void begin(Offset firstPoint) {
    _path.clear();
    _path.add(firstPoint);
    _active = true;
  }

  void addPoint(Offset point) {
    if (!_active) return;
    // Прореживание: добавляем только если смещение > 0.5 см
    if (_path.isNotEmpty && (point - _path.last).distance < 0.005) return;
    _path.add(point);
  }

  void end() {
    _active = false;
  }
}
