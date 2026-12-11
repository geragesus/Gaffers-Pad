import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/wall.dart';
import '../../services/tools/sketch_tool.dart';

/// Диалог «Конвертировать в точный план» (Requirement 74.4, 74.5).
///
/// Принимает список стен наброска, позволяет пользователю ввести
/// точные длины для каждого сегмента и возвращает обновлённый список
/// стен с вычищенными углами (0°, 45°, 90°) и точными размерами.
class PrecisePlanDialog extends StatefulWidget {
  /// Список стен наброска.
  final List<Wall> walls;

  const PrecisePlanDialog({super.key, required this.walls});

  @override
  State<PrecisePlanDialog> createState() => _PrecisePlanDialogState();
}

class _PrecisePlanDialogState extends State<PrecisePlanDialog> {
  late final List<TextEditingController> _lengthControllers;
  late final List<String?> _errors;

  @override
  void initState() {
    super.initState();
    _lengthControllers = widget.walls.map((w) {
      final len = w.length.toStringAsFixed(2);
      return TextEditingController(text: len);
    }).toList();
    _errors = List.filled(widget.walls.length, null);
  }

  @override
  void dispose() {
    for (final c in _lengthControllers) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Validation ────────────────────────────────────────────────────────────

  bool _validate() {
    bool valid = true;
    for (int i = 0; i < _lengthControllers.length; i++) {
      final val = double.tryParse(_lengthControllers[i].text);
      if (val == null || val <= 0) {
        setState(() => _errors[i] = 'Введите длину > 0');
        valid = false;
      } else {
        setState(() => _errors[i] = null);
      }
    }
    return valid;
  }

  // ── Confirm ───────────────────────────────────────────────────────────────

  void _confirm() {
    if (!_validate()) return;

    final updatedWalls = <Wall>[];

    // Первая стена сохраняет начальную точку.
    // Каждая следующая стена начинается в конечной точке предыдущей,
    // чтобы геометрия оставалась связной (Req 74.5).
    for (int i = 0; i < widget.walls.length; i++) {
      final original = widget.walls[i];
      final newLen = double.parse(_lengthControllers[i].text);

      // Если это первый сегмент — начало не меняется.
      // Если последующий — начало = конец предыдущего.
      final start = i == 0
          ? Offset(original.start.x, original.start.y)
          : Offset(updatedWalls[i - 1].end.x, updatedWalls[i - 1].end.y);

      final originalEnd = Offset(original.end.x, original.end.y);

      // Пересчитываем конечную точку: угол привязывается к 0/45/90°,
      // длина берётся из поля ввода (Req 74.4, 74.5).
      final newEnd = SketchTool.rebuildEnd(
        start,
        originalEnd,
        newLength: newLen,
      );

      // Снэп конечной точки к сетке 10 см
      const grid = 0.1;
      final snappedEnd = Offset(
        (newEnd.dx / grid).round() * grid,
        (newEnd.dy / grid).round() * grid,
      );

      updatedWalls.add(original.copyWith(
        start: Point(start.dx, start.dy),
        end: Point(snappedEnd.dx, snappedEnd.dy),
      ));
    }

    Navigator.of(context).pop(updatedWalls);
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final walls = widget.walls;

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.architecture_outlined, size: 20),
          SizedBox(width: 8),
          Text('Конвертировать в точный план'),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Введите точные длины сегментов (м). '
              'Углы будут скорректированы до ближайших 0°, 45° или 90°.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 16),
            // Ограничиваем высоту, если стен много
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 400),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: walls.length,
                itemBuilder: (ctx, i) => _buildWallRow(ctx, i, walls[i]),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Отмена'),
        ),
        ElevatedButton.icon(
          onPressed: _confirm,
          icon: const Icon(Icons.check, size: 16),
          label: const Text('Применить'),
        ),
      ],
    );
  }

  Widget _buildWallRow(BuildContext context, int index, Wall wall) {
    final originalLen = wall.length;
    final angleDeg = wall.angle;
    final snappedAngle = SketchTool.snapAngle(angleDeg);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Номер сегмента
          Container(
            width: 28,
            height: 28,
            margin: const EdgeInsets.only(top: 8, right: 10),
            decoration: BoxDecoration(
              color:
                  Theme.of(context).colorScheme.primary.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '${index + 1}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          // Поле ввода длины
          Expanded(
            child: TextField(
              controller: _lengthControllers[index],
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
              ],
              decoration: InputDecoration(
                labelText: 'Длина (м)',
                hintText: originalLen.toStringAsFixed(2),
                suffixText: 'м',
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: _errors[index],
              ),
              onChanged: (_) => setState(() => _errors[index] = null),
            ),
          ),
          const SizedBox(width: 12),
          // Подсказка текущего / целевого угла
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const SizedBox(height: 10),
              Text(
                '${snappedAngle.toStringAsFixed(0)}°',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4FC3F7),
                ),
              ),
              Text(
                'было ${angleDeg.toStringAsFixed(1)}°',
                style: const TextStyle(fontSize: 10, color: Colors.white54),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
