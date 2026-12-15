import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/project/floor.dart';
import '../../services/scene_controller.dart';
import '../../services/undo_manager.dart';

/// Панель выбора и управления этажами (Requirement 55.3).
///
/// Показывает список этажей с возможностью:
/// - Переключаться между этажами (фильтрует объекты на холсте — Req 55.4)
/// - Создавать новые этажи (Req 55.1, 55.2)
/// - Удалять этажи
///
/// Кнопка «Все этажи» устанавливает activeFloorId = null.
class FloorSelectorPanel extends ConsumerWidget {
  const FloorSelectorPanel({super.key});

  /// Снимок сцены перед мутацией этажей — каждая операция панели undoable.
  void _recordUndo(WidgetRef ref) {
    ref
        .read(undoManagerProvider.notifier)
        .recordAction(ref.read(sceneControllerProvider));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final floors = scene.floors;
    final activeFloorId = scene.activeFloorId;

    return Container(
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          // Иконка-заголовок
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Icon(Icons.layers_outlined, size: 16, color: Colors.white54),
          ),

          // Кнопка «Все этажи»
          _FloorChip(
            label: 'Все',
            isSelected: activeFloorId == null,
            // Переключение этажа — не редактирование: в undo не пишется
            // и redo не стирает (undoable только add/delete/rename).
            onTap: () => ref
                .read(sceneControllerProvider.notifier)
                .update((s) => s.setActiveFloor(null)),
          ),

          // Кнопки этажей
          for (final floor in floors) ...[
            const SizedBox(width: 4),
            _FloorChip(
              label: floor.name,
              isSelected: activeFloorId == floor.id,
              onTap: () => ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.setActiveFloor(floor.id)),
              onLongPress: () => _showFloorContextMenu(context, ref, floor),
            ),
          ],

          const SizedBox(width: 4),

          // Кнопка добавления этажа
          Tooltip(
            message: 'Добавить этаж',
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showAddFloorDialog(context, ref),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF38332A)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.add, size: 14, color: Colors.white54),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Диалог добавления нового этажа.
  Future<void> _showAddFloorDialog(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final elevCtrl = TextEditingController(text: '0.0');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Новый этаж'),
          content: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Название',
                    hintText: 'Например: 1-й этаж',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: elevCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                    labelText: 'Высота над землёй, м',
                    hintText: '0.0',
                    border: OutlineInputBorder(),
                    isDense: true,
                    suffixText: 'м',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              onPressed: nameCtrl.text.isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Добавить'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final elev = double.tryParse(elevCtrl.text.trim()) ?? 0.0;

    final floor = Floor(
      id: const Uuid().v4(),
      name: name,
      elevationM: elev,
    );

    _recordUndo(ref);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.addFloor(floor).setActiveFloor(floor.id),
        );
  }

  /// Контекстное меню этажа (переименовать / удалить).
  Future<void> _showFloorContextMenu(
      BuildContext context, WidgetRef ref, Floor floor) async {
    final action = await showDialog<_FloorAction>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(floor.name),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, _FloorAction.rename),
            child: const Row(children: [
              Icon(Icons.edit_outlined, size: 16),
              SizedBox(width: 8),
              Text('Переименовать'),
            ]),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, _FloorAction.delete),
            child: Row(children: [
              Icon(Icons.delete_outline,
                  size: 16, color: Theme.of(ctx).colorScheme.error),
              const SizedBox(width: 8),
              Text('Удалить',
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            ]),
          ),
        ],
      ),
    );

    if (action == null) return;

    switch (action) {
      case _FloorAction.rename:
        if (context.mounted) await _showRenameDialog(context, ref, floor);
      case _FloorAction.delete:
        _recordUndo(ref);
        ref.read(sceneControllerProvider.notifier).update(
              (s) => s.removeFloor(floor.id),
            );
    }
  }

  /// Диалог переименования этажа.
  Future<void> _showRenameDialog(
      BuildContext context, WidgetRef ref, Floor floor) async {
    final nameCtrl = TextEditingController(text: floor.name);
    final elevCtrl =
        TextEditingController(text: floor.elevationM.toStringAsFixed(1));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Редактировать этаж'),
          content: SizedBox(
            width: 280,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Название',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: elevCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true),
                  decoration: const InputDecoration(
                    labelText: 'Высота над землёй, м',
                    border: OutlineInputBorder(),
                    isDense: true,
                    suffixText: 'м',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              onPressed: nameCtrl.text.isNotEmpty
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final elev = double.tryParse(elevCtrl.text.trim()) ?? floor.elevationM;

    _recordUndo(ref);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.updateFloor(floor.copyWith(name: name, elevationM: elev)),
        );
  }
}

enum _FloorAction { rename, delete }

/// Чип-кнопка выбора этажа.
class _FloorChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _FloorChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        isSelected ? Theme.of(context).colorScheme.primary : Colors.white24;

    return GestureDetector(
      onLongPress: onLongPress,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.2)
                : Colors.transparent,
            border: Border.all(color: color),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: isSelected ? Colors.white : Colors.white54,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}
