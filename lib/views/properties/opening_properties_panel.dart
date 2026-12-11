import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/opening.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';

/// Панель свойств проёма (двери или окна).
///
/// Реализует требования 3.3, 3.4, 3.5.
class OpeningPropertiesPanel extends ConsumerStatefulWidget {
  /// Индекс проёма в списке сцены
  final int openingIndex;

  const OpeningPropertiesPanel({super.key, required this.openingIndex});

  @override
  ConsumerState<OpeningPropertiesPanel> createState() =>
      _OpeningPropertiesPanelState();
}

class _OpeningPropertiesPanelState
    extends ConsumerState<OpeningPropertiesPanel> {
  late TextEditingController _widthCtrl;
  late TextEditingController _heightCtrl;
  late TextEditingController _positionCtrl;
  late TextEditingController _sillCtrl;

  Opening? _lastOpening;

  @override
  void initState() {
    super.initState();
    _widthCtrl = TextEditingController();
    _heightCtrl = TextEditingController();
    _positionCtrl = TextEditingController();
    _sillCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    _positionCtrl.dispose();
    _sillCtrl.dispose();
    super.dispose();
  }

  void _syncFromOpening(Opening opening) {
    if (_lastOpening == opening) return;
    _lastOpening = opening;
    _widthCtrl.text = opening.width.toStringAsFixed(2);
    _heightCtrl.text = opening.height.toStringAsFixed(2);
    _positionCtrl.text = opening.position.toStringAsFixed(2);
    _sillCtrl.text = opening.sillHeight.toStringAsFixed(2);
  }

  void _applyChanges(Opening current) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    final scene = ref.read(sceneControllerProvider);

    // Найти стену для ограничения позиции
    final wall = scene.walls.where((w) => w.id == current.wallId).firstOrNull;
    final wallLength = wall?.length ?? double.infinity;

    final width = (double.tryParse(_widthCtrl.text) ?? current.width)
        .clamp(0.1, wallLength * 0.9);
    final height =
        (double.tryParse(_heightCtrl.text) ?? current.height).clamp(0.1, 10.0);
    final sill =
        (double.tryParse(_sillCtrl.text) ?? current.sillHeight).clamp(0.0, 3.0);

    // Ограничиваем позицию (Req 3.2)
    final rawPos = double.tryParse(_positionCtrl.text) ?? current.position;
    final position = rawPos.clamp(width / 2, wallLength - width / 2);

    final updated = current.copyWith(
      width: width,
      height: height,
      position: position,
      sillHeight: sill,
    );

    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateOpeningAt(widget.openingIndex, updated));
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.openingIndex >= scene.openings.length) {
      return const SizedBox.shrink();
    }
    final opening = scene.openings[widget.openingIndex];
    _syncFromOpening(opening);

    final isWindow = opening.type == OpeningType.window;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isWindow ? 'Окно' : 'Дверь',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),

        // Тип проёма
        Row(
          children: [
            const Text('Тип:',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
            const SizedBox(width: 8),
            SegmentedButton<OpeningType>(
              segments: const [
                ButtonSegment(
                  value: OpeningType.door,
                  label: Text('Дверь', style: TextStyle(fontSize: 11)),
                  icon: Icon(Icons.door_front_door_outlined, size: 14),
                ),
                ButtonSegment(
                  value: OpeningType.window,
                  label: Text('Окно', style: TextStyle(fontSize: 11)),
                  icon: Icon(Icons.window_outlined, size: 14),
                ),
              ],
              selected: {opening.type},
              onSelectionChanged: (types) {
                final before = ref.read(sceneControllerProvider);
                ref.read(undoManagerProvider.notifier).recordAction(before);
                final updated = opening.copyWith(type: types.first);
                ref.read(sceneControllerProvider.notifier).update(
                    (s) => s.updateOpeningAt(widget.openingIndex, updated));
              },
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 12),

        // Позиция вдоль стены
        _PropField(
          label: 'Позиция вдоль стены',
          controller: _positionCtrl,
          onSubmitted: (_) => _applyChanges(opening),
          suffix: 'м',
        ),
        const SizedBox(height: 8),

        // Ширина и высота
        Row(
          children: [
            Expanded(
              child: _PropField(
                label: 'Ширина',
                controller: _widthCtrl,
                onSubmitted: (_) => _applyChanges(opening),
                suffix: 'м',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PropField(
                label: 'Высота',
                controller: _heightCtrl,
                onSubmitted: (_) => _applyChanges(opening),
                suffix: 'м',
              ),
            ),
          ],
        ),

        // Высота подоконника (только для окон)
        if (isWindow) ...[
          const SizedBox(height: 8),
          _PropField(
            label: 'Высота подоконника',
            controller: _sillCtrl,
            onSubmitted: (_) => _applyChanges(opening),
            suffix: 'м',
          ),
        ],

        const SizedBox(height: 12),

        // Блокировка (Этап 2)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Заблокировать', style: TextStyle(fontSize: 12)),
          subtitle: const Text('Проём не двигается вдоль стены',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          value: opening.locked,
          onChanged: (v) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                (s) => s.updateOpeningAt(
                    widget.openingIndex, opening.copyWith(locked: v)));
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
                  .update((s) => s.removeOpeningAt(widget.openingIndex));
              ref
                  .read(selectionControllerProvider.notifier)
                  .clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: Text(isWindow ? 'Удалить окно' : 'Удалить дверь'),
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
        labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
        suffixText: suffix,
        suffixStyle: const TextStyle(fontSize: 11, color: Colors.white38),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      ),
    );
  }
}
