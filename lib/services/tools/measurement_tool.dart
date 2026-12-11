import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/measurement_annotation.dart';
import 'tool.dart';

/// Состояние конечного автомата инструмента измерения.
enum _MeasurementState { idle, firstPointSet }

/// Инструмент измерения расстояния и угла между двумя точками на холсте.
///
/// Реализует требования 58.1, 58.2, 58.4, 58.5.
///
/// Порядок работы:
/// 1. Первый клик — фиксирует начальную точку.
/// 2. Движение — отображает живой предпросмотр линии и метки.
/// 3. Второй клик — фиксирует конечную точку, вычисляет расстояние/угол,
///    вызывает [onAnnotationPlaced] с готовой аннотацией.
/// 4. Escape — сбрасывает инструмент в исходное состояние.
class MeasurementTool extends Tool {
  static const _uuid = Uuid();

  /// Шаг привязки к сетке (0.1 м = 10 см).
  static const double _gridSnap = 0.1;

  /// Радиус (в пикселях при текущем зуме) привязки к конечным точкам объектов.
  static const double _snapRadiusPx = 20.0;

  /// Callback, вызываемый при завершении измерения.
  final void Function(MeasurementAnnotation annotation) onAnnotationPlaced;

  _MeasurementState _state = _MeasurementState.idle;
  Point? _startPoint;

  /// Текущая позиция курсора (для живого предпросмотра).
  Point? _previewEnd;

  /// Создать инструмент измерения.
  MeasurementTool({required this.onAnnotationPlaced});

  @override
  String get name => 'Измерение';

  @override
  IconData get icon => Icons.straighten_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.precise;

  /// Текущее состояние конечного автомата (для внешнего доступа при рендеринге).
  _MeasurementState get measurementState => _state;

  /// Начальная точка (доступна во время активного измерения).
  Point? get startPoint => _startPoint;

  /// Предварительная конечная точка (позиция курсора).
  Point? get previewEnd => _previewEnd;

  // ── Обработка событий ─────────────────────────────────────────────────────

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return; // только ЛКМ

    final world = context.screenToWorld(event.localPosition);
    final snapped = _snapPoint(world, context);

    if (_state == _MeasurementState.idle) {
      // Первая точка
      _startPoint = snapped;
      _previewEnd = snapped;
      _state = _MeasurementState.firstPointSet;
    } else if (_state == _MeasurementState.firstPointSet) {
      // Вторая точка → создать аннотацию
      final endPoint = snapped;
      final annotation = MeasurementAnnotation(
        id: _uuid.v4(),
        startPoint: _startPoint!,
        endPoint: endPoint,
      );
      onAnnotationPlaced(annotation);
      _reset();
    }
  }

  @override
  void onPointerMove(PointerMoveEvent event, ToolContext context) {
    if (_state != _MeasurementState.firstPointSet) return;
    final world = context.screenToWorld(event.localPosition);
    _previewEnd = _snapPoint(world, context);
    // Обновление сцены не нужно — CanvasPainter читает previewEnd напрямую
    // через переданный инструмент. Вызываем rebuild через пустое обновление.
    context.updateScene(context.scene);
  }

  @override
  void onPointerUp(PointerUpEvent event, ToolContext context) {
    // Ничего — вся логика в onPointerDown (клик по точкам, а не drag).
  }

  @override
  void onKeyDown(KeyEvent event, ToolContext context) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _reset();
      context.updateScene(context.scene);
    }
  }

  // ── Привязка ──────────────────────────────────────────────────────────────

  /// Привязывает точку к сетке и к ближайшим конечным точкам объектов.
  ///
  /// Реализует требование 58.5.
  Point _snapPoint(Offset world, ToolContext context) {
    // Сначала пробуем привязать к конечным точкам стен и позициям объектов
    final snapTarget = _findSnapTarget(world, context);
    if (snapTarget != null) return snapTarget;

    // Иначе привязываем к сетке
    return _snapToGrid(world);
  }

  /// Ищет ближайшую точку привязки объекта в радиусе [_snapRadiusPx] пикселей.
  Point? _findSnapTarget(Offset worldPoint, ToolContext context) {
    // Перевести радиус из пикселей в метры
    final ppm = _pixelsPerMeterFromContext(context);
    final snapRadiusM = _snapRadiusPx / ppm;

    Point? closest;
    double minDist = snapRadiusM;

    void check(double wx, double wy) {
      final dx = wx - worldPoint.dx;
      final dy = wy - worldPoint.dy;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < minDist) {
        minDist = d;
        closest = Point(wx, wy);
      }
    }

    // Конечные точки стен
    for (final wall in context.scene.walls) {
      check(wall.start.x, wall.start.y);
      check(wall.end.x, wall.end.y);
    }

    // Позиции приборов
    for (final fixture in context.scene.fixtures) {
      check(fixture.position.x, fixture.position.y);
    }

    // Позиции актёров
    for (final actor in context.scene.actors) {
      check(actor.position.x, actor.position.y);
    }

    // Позиции камер
    for (final camera in context.scene.cameras) {
      check(camera.position.x, camera.position.y);
    }

    return closest;
  }

  /// Грубо вычисляет пикселей-на-метр из контекста инструмента.
  double _pixelsPerMeterFromContext(ToolContext context) {
    // Экранная и мировая координаты двух близких точек
    const testWorldOffset = Offset(1.0, 0.0);
    final s0 = context.worldToScreen(Offset.zero);
    final s1 = context.worldToScreen(testWorldOffset);
    final dx = (s1.dx - s0.dx).abs();
    return dx > 0 ? dx : 100.0;
  }

  /// Привязывает точку к сетке с шагом [_gridSnap].
  Point _snapToGrid(Offset p) {
    const s = _gridSnap;
    return Point(
      (p.dx / s).round() * s,
      (p.dy / s).round() * s,
    );
  }

  // ── Вспомогательные ───────────────────────────────────────────────────────

  void _reset() {
    _state = _MeasurementState.idle;
    _startPoint = null;
    _previewEnd = null;
  }

  /// Живое расстояние между начальной и предварительной конечной точками.
  double? get liveDistance {
    if (_startPoint == null || _previewEnd == null) return null;
    return _startPoint!.distanceTo(_previewEnd!);
  }

  /// Живой угол между начальной и предварительной конечной точками.
  double? get liveAngle {
    if (_startPoint == null || _previewEnd == null) return null;
    final dx = _previewEnd!.x - _startPoint!.x;
    final dy = _previewEnd!.y - _startPoint!.y;
    return math.atan2(dy, dx) * 180 / math.pi;
  }

  // ── Панель свойств ────────────────────────────────────────────────────────

  /// Строит мини-панель свойств с текущими значениями измерения.
  Widget buildPropertiesPanel() {
    return _MeasurementPropertiesPanel(tool: this);
  }
}

// ── Панель свойств ────────────────────────────────────────────────────────────

class _MeasurementPropertiesPanel extends StatelessWidget {
  final MeasurementTool tool;

  const _MeasurementPropertiesPanel({required this.tool});

  @override
  Widget build(BuildContext context) {
    final dist = tool.liveDistance;
    final angle = tool.liveAngle;
    final hasData = dist != null && angle != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Измерение',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (tool.measurementState == _MeasurementState.idle)
          const Text(
            'Кликните на первую точку',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          )
        else if (!hasData)
          const Text(
            'Переместите курсор ко второй точке',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          )
        else ...[
          _Row('Расстояние', '${dist.toStringAsFixed(2)} м'),
          const SizedBox(height: 4),
          _Row('Угол', '${angle.toStringAsFixed(1)}°'),
          const SizedBox(height: 8),
          const Text(
            'Кликните на вторую точку для фиксации',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
                fontSize: 12)),
      ],
    );
  }
}
