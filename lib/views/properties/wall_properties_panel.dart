import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/wall.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

/// Панель свойств стены.
///
/// Отображает и позволяет редактировать:
/// - Начальную и конечную точки (X, Y в метрах)
/// - Длину (вычисляется автоматически)
/// - Высоту стены
/// - Толщину стены
/// - Коэффициент отражения (reflectance) и выбор материала (Req 57.1, 57.3)
///
/// Реализует требования 2.5, 2.6, 57.1, 57.3.
class WallPropertiesPanel extends ConsumerStatefulWidget {
  /// Индекс стены в списке сцены
  final int wallIndex;

  const WallPropertiesPanel({super.key, required this.wallIndex});

  @override
  ConsumerState<WallPropertiesPanel> createState() =>
      _WallPropertiesPanelState();
}

class _WallPropertiesPanelState extends ConsumerState<WallPropertiesPanel> {
  late TextEditingController _startXCtrl;
  late TextEditingController _startYCtrl;
  late TextEditingController _endXCtrl;
  late TextEditingController _endYCtrl;
  late TextEditingController _heightCtrl;
  late TextEditingController _thicknessCtrl;
  late TextEditingController _lengthCtrl;

  /// Текущее значение reflectance для слайдера (обновляется при смене стены).
  double _reflectance = 0.5;

  Wall? _lastWall;

  @override
  void initState() {
    super.initState();
    _startXCtrl = TextEditingController();
    _startYCtrl = TextEditingController();
    _endXCtrl = TextEditingController();
    _endYCtrl = TextEditingController();
    _heightCtrl = TextEditingController();
    _thicknessCtrl = TextEditingController();
    _lengthCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _startXCtrl.dispose();
    _startYCtrl.dispose();
    _endXCtrl.dispose();
    _endYCtrl.dispose();
    _heightCtrl.dispose();
    _thicknessCtrl.dispose();
    _lengthCtrl.dispose();
    super.dispose();
  }

  void _syncFromWall(Wall wall) {
    if (_lastWall == wall) return;
    _lastWall = wall;
    _startXCtrl.text = wall.start.x.toStringAsFixed(2);
    _startYCtrl.text = wall.start.y.toStringAsFixed(2);
    _endXCtrl.text = wall.end.x.toStringAsFixed(2);
    _endYCtrl.text = wall.end.y.toStringAsFixed(2);
    _heightCtrl.text = wall.height.toStringAsFixed(2);
    _thicknessCtrl.text = wall.thickness.toStringAsFixed(2);
    _lengthCtrl.text = wall.length.toStringAsFixed(2);
    _reflectance = wall.reflectance;
  }

  /// Применить новую длину стены — пересчитываем конечную точку по текущему углу.
  void _applyLength(Wall current) {
    final newLen = (double.tryParse(_lengthCtrl.text) ?? current.length)
        .clamp(0.01, 200.0);
    final angle = math.atan2(
      current.end.y - current.start.y,
      current.end.x - current.start.x,
    );
    final newEnd = current.end.copyWith(
      x: current.start.x + newLen * math.cos(angle),
      y: current.start.y + newLen * math.sin(angle),
    );
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update(
        (s) => s.updateWallAt(widget.wallIndex, current.copyWith(end: newEnd)));
  }

  void _applyChanges(Wall current) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    final startX = double.tryParse(_startXCtrl.text) ?? current.start.x;
    final startY = double.tryParse(_startYCtrl.text) ?? current.start.y;
    final endX = double.tryParse(_endXCtrl.text) ?? current.end.x;
    final endY = double.tryParse(_endYCtrl.text) ?? current.end.y;
    final height =
        (double.tryParse(_heightCtrl.text) ?? current.height).clamp(0.1, 20.0);
    final thickness =
        (double.tryParse(_thicknessCtrl.text) ?? current.thickness)
            .clamp(0.01, 2.0);

    final updated = current.copyWith(
      start: current.start.copyWith(x: startX, y: startY),
      end: current.end.copyWith(x: endX, y: endY),
      height: height,
      thickness: thickness,
      reflectance: _reflectance,
    );

    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateWallAt(widget.wallIndex, updated));
  }

  /// Применить выбранный материальный пресет.
  void _applyMaterialPreset(Wall current, String presetName) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    final r = Wall.materialPresets[presetName]!;
    setState(() => _reflectance = r);
    final updated = current.copyWith(reflectance: r);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateWallAt(widget.wallIndex, updated));
  }

  /// Применить значение слайдера reflectance.
  void _applyReflectance(Wall current, double value) {
    setState(() => _reflectance = value);
    final updated = current.copyWith(reflectance: value);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateWallAt(widget.wallIndex, updated));
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.wallIndex >= scene.walls.length) {
      return const SizedBox.shrink();
    }
    final wall = scene.walls[widget.wallIndex];
    _syncFromWall(wall);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Стена',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),

        // Длина — редактируемое поле (пересчитывает конечную точку)
        Row(
          children: [
            Expanded(
              child: _PropField(
                label: 'Длина',
                controller: _lengthCtrl,
                onSubmitted: (_) => _applyLength(wall),
                suffix: 'м',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _InfoRow(
                label: 'Угол',
                value: '${wall.angle.toStringAsFixed(1)}°',
              ),
            ),
          ],
        ),
        const Divider(height: 20),

        // Начальная точка
        const Text('Начало',
            style: TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _PropField(
                label: 'X',
                controller: _startXCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PropField(
                label: 'Y',
                controller: _startYCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Конечная точка
        const Text('Конец',
            style: TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _PropField(
                label: 'X',
                controller: _endXCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PropField(
                label: 'Y',
                controller: _endYCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Высота и толщина
        Row(
          children: [
            Expanded(
              child: _PropField(
                label: 'Высота',
                controller: _heightCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PropField(
                label: 'Толщина',
                controller: _thicknessCtrl,
                onSubmitted: (_) => _applyChanges(wall),
                suffix: 'м',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // ── Отражение (Req 57.1, 57.3) ─────────────────────────────────────
        const Divider(height: 20),
        const Text(
          'Отражение поверхности',
          style: TextStyle(fontSize: 12, color: AppTheme.textDisabled),
        ),
        const SizedBox(height: 6),

        // Выбор материала
        DropdownButtonFormField<String>(
          initialValue: Wall.materialPresets.entries
              .where((e) => (e.value - _reflectance).abs() < 0.001)
              .map((e) => e.key)
              .firstOrNull,
          decoration: const InputDecoration(
            labelText: 'Материал',
            labelStyle: TextStyle(fontSize: 11, color: AppTheme.textDisabled),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(),
          ),
          hint: const Text('Выбрать…',
              style: TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
          isExpanded: true,
          dropdownColor: AppTheme.surface,
          style: const TextStyle(fontSize: 12, color: AppTheme.textPrimary),
          items: Wall.materialPresets.entries.map((entry) {
            return DropdownMenuItem<String>(
              value: entry.key,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(entry.key,
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.textPrimary)),
                  Text(
                    '${(entry.value * 100).round()}%',
                    style:
                        const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (preset) {
            if (preset != null) _applyMaterialPreset(wall, preset);
          },
        ),
        const SizedBox(height: 8),

        // Слайдер точной настройки
        Row(
          children: [
            const Text('Коэф.',
                style: TextStyle(fontSize: 11, color: AppTheme.textDisabled)),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                ),
                child: Slider(
                  value: _reflectance,
                  min: 0.0,
                  max: 1.0,
                  divisions: 100,
                  onChangeStart: (_) {
                    final before = ref.read(sceneControllerProvider);
                    ref
                        .read(undoManagerProvider.notifier)
                        .recordAction(before);
                  },
                  onChanged: (v) => _applyReflectance(wall, v),
                ),
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                '${(_reflectance * 100).round()}%',
                style: const TextStyle(fontSize: 11),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Блокировка (Этап 2)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Заблокировать', style: TextStyle(fontSize: 12)),
          subtitle: const Text('Концы стены не перетаскиваются',
              style: TextStyle(fontSize: 11, color: AppTheme.textDisabled)),
          value: wall.locked,
          onChanged: (v) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                (s) => s.updateWallAt(
                    widget.wallIndex, wall.copyWith(locked: v)));
          },
        ),
        const SizedBox(height: 8),

        // Кнопка удаления
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.removeWallAt(widget.wallIndex));
              ref
                  .read(selectionControllerProvider.notifier)
                  .clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить стену'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }
}

/// Строка с информацией (только чтение)
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
          Text(value, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

/// Поле ввода числового свойства
class _PropField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final String suffix;

  const _PropField({
    required this.label,
    required this.controller,
    required this.onSubmitted,
    required this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onSubmitted: onSubmitted,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 12),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        suffixText: suffix,
        suffixStyle: const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      ),
    );
  }
}
