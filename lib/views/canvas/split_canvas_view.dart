import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/scene_state.dart';
import '../../services/split_view_controller.dart';
import '../../theme/app_theme.dart';
import 'canvas_painter.dart';
import 'canvas_state.dart';

/// Цвета для подсветки различий приборов (Requirement 44.4, 44.5).
const Color _diffOnlyHereColor = Color(0xFF4CAF50); // зелёный — только здесь
const Color _diffOnlyOtherColor = AppTheme.error; // тёплый красный — только там
const Color _diffMovedColor = Color(0xFFFFEB3B); // жёлтый — перемещён

/// Компактная версия CanvasPainter с подсветкой различий (Req 44.4, 44.5).
class SplitCanvasPainter extends CustomPainter {
  /// Вьюпорт для этой панели
  final CanvasViewport viewport;

  /// Состояние сцены для отображения
  final SceneState scene;

  /// Фоновое изображение
  final ui.Image? backgroundImage;

  /// Различия в расположении приборов (Req 44.4, 44.5)
  final FixtureDifferences? differences;

  /// Показывать ли подсветку различий
  final bool showDifferences;

  /// Сторона панели — влияет на логику подсветки
  final bool isLeft;

  /// Уровни света по LightKey (Фаза 4) — пробрасываются в базовый painter.
  final Map<String, double> lightLevels;

  const SplitCanvasPainter({
    required this.viewport,
    required this.scene,
    this.backgroundImage,
    this.differences,
    this.showDifferences = true,
    this.isLeft = true,
    this.lightLevels = const {},
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Рисуем базовую сцену через стандартный CanvasPainter
    final basePainter = CanvasPainter(
      viewport: viewport,
      scene: scene,
      backgroundImage: backgroundImage,
      lightLevels: lightLevels,
    );
    basePainter.paint(canvas, size);

    // Подсветка различий поверх базовой сцены (Req 44.4, 44.5)
    if (showDifferences && differences != null && differences!.hasDifferences) {
      _paintDifferenceHighlights(canvas, size);
    }
  }

  /// Рисует подсветку отличающихся приборов.
  void _paintDifferenceHighlights(Canvas canvas, Size size) {
    for (final fixture in scene.fixtures) {
      Color? highlightColor;
      String? label;

      if (isLeft) {
        // Левая панель: помечаем приборы, которых нет в правой (Req 44.4)
        if (differences!.onlyInLeft.contains(fixture.id)) {
          highlightColor = _diffOnlyOtherColor;
          label = '−';
        }
      } else {
        // Правая панель: добавленные (Req 44.4) и перемещённые (Req 44.5)
        if (differences!.onlyInRight.contains(fixture.id)) {
          highlightColor = _diffOnlyHereColor;
          label = '+';
        } else if (differences!.movedInRight.contains(fixture.id)) {
          highlightColor = _diffMovedColor;
          label = '↔';
        }
      }

      if (highlightColor != null) {
        final screenPos = viewport.worldToScreen(
          Offset(fixture.position.x, fixture.position.y),
          size,
        );
        _paintHighlightCircle(canvas, screenPos, highlightColor, label);
      }
    }
  }

  /// Рисует кружок подсветки вокруг прибора.
  void _paintHighlightCircle(
    Canvas canvas,
    Offset center,
    Color color,
    String? label,
  ) {
    final radius = (0.25 * viewport.pixelsPerMeter).clamp(12.0, 28.0);

    // Пульсирующий ореол
    canvas.drawCircle(
      center,
      radius + 6,
      Paint()
        ..color = color.withValues(alpha: 0.2)
        ..style = PaintingStyle.fill,
    );

    // Цветное кольцо
    canvas.drawCircle(
      center,
      radius + 3,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Метка (+/−/↔)
    if (label != null) {
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      textPainter.paint(
        canvas,
        center -
            Offset(textPainter.width / 2, textPainter.height / 2 + radius + 10),
      );
    }
  }

  @override
  bool shouldRepaint(SplitCanvasPainter old) {
    return old.viewport != viewport ||
        old.scene != scene ||
        old.differences != differences ||
        old.showDifferences != showDifferences;
  }
}

/// Виджет отдельной панели в split-view (одна из двух сторон).
///
/// Поддерживает зум и пан, которые синхронизируются с другой панелью
/// через [onViewportChanged] (Requirement 44.3).
class SplitPanelView extends StatefulWidget {
  /// Состояние сцены для отображения
  final SceneState scene;

  /// Текущий вьюпорт
  final CanvasViewport viewport;

  /// Коллбэк при изменении вьюпорта (для синхронизации)
  final void Function(CanvasViewport) onViewportChanged;

  /// Различия в расположении приборов
  final FixtureDifferences? differences;

  /// Показывать ли подсветку различий
  final bool showDifferences;

  /// Это левая панель?
  final bool isLeft;

  /// Заголовок панели (имя шота/снимка)
  final String label;

  const SplitPanelView({
    super.key,
    required this.scene,
    required this.viewport,
    required this.onViewportChanged,
    this.differences,
    this.showDifferences = true,
    this.isLeft = true,
    required this.label,
  });

  @override
  State<SplitPanelView> createState() => _SplitPanelViewState();
}

class _SplitPanelViewState extends State<SplitPanelView> {
  Offset? _lastPanPosition;

  /// Кэш фонового изображения
  ui.Image? _bgImage;
  String? _bgImagePath;

  @override
  Widget build(BuildContext context) {
    _loadBackgroundImageIfNeeded(widget.scene.backgroundImagePath);

    return Column(
      children: [
        // Заголовок панели
        _buildPanelHeader(context),
        // Холст
        Expanded(
          child: _buildCanvas(),
        ),
      ],
    );
  }

  Widget _buildPanelHeader(BuildContext context) {
    return Container(
      height: 32,
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.9),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(
            widget.isLeft ? Icons.arrow_back_ios : Icons.arrow_forward_ios,
            size: 12,
            color: Colors.white54,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              widget.label,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white70,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Text(
            '${(widget.viewport.zoom * 100).round()}%',
            style: const TextStyle(fontSize: 11, color: Colors.white38),
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas() {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          _handleZoom(event.scrollDelta.dy, event.localPosition);
        }
      },
      child: GestureDetector(
        onPanStart: (d) => _lastPanPosition = d.localPosition,
        onPanUpdate: (d) {
          if (_lastPanPosition != null) {
            final delta = d.localPosition - _lastPanPosition!;
            _lastPanPosition = d.localPosition;
            final vp = widget.viewport;
            widget.onViewportChanged(
              vp.copyWith(offset: vp.offset + delta),
            );
          }
        },
        onPanEnd: (_) => _lastPanPosition = null,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return CustomPaint(
              size: size,
              painter: SplitCanvasPainter(
                viewport: widget.viewport,
                scene: widget.scene,
                backgroundImage: _bgImage,
                differences: widget.differences,
                showDifferences: widget.showDifferences,
                isLeft: widget.isLeft,
              ),
              child: const SizedBox.expand(),
            );
          },
        ),
      ),
    );
  }

  void _handleZoom(double scrollDy, Offset localPosition) {
    const minZoom = 0.1;
    const maxZoom = 5.0;
    const zoomFactor = 1.1;

    final vp = widget.viewport;
    final factor = scrollDy < 0 ? zoomFactor : 1.0 / zoomFactor;
    final newZoom = (vp.zoom * factor).clamp(minZoom, maxZoom);
    if (newZoom == vp.zoom) return;

    // Зум относительно позиции курсора
    final scale = newZoom / vp.zoom;
    final cx = localPosition.dx;
    final cy = localPosition.dy;
    final newOffset = Offset(
      vp.offset.dx - (cx - vp.offset.dx) * (scale - 1),
      vp.offset.dy - (cy - vp.offset.dy) * (scale - 1),
    );

    widget.onViewportChanged(
      CanvasViewport(zoom: newZoom, offset: newOffset),
    );
  }

  void _loadBackgroundImageIfNeeded(String? path) {
    if (path == _bgImagePath) return;
    _bgImagePath = path;
    if (path == null) {
      if (_bgImage != null) setState(() => _bgImage = null);
      return;
    }
    _loadImage(path);
  }

  Future<void> _loadImage(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      if (mounted) {
        setState(() => _bgImage = frame.image);
      }
    } catch (_) {
      if (mounted) setState(() => _bgImage = null);
    }
  }
}
