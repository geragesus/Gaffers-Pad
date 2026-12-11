import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/location.dart';
import '../../services/location_service.dart';
import '../../services/shot_controller.dart';
import '../../theme/app_theme.dart';

/// Навигатор проекта — дерево сцен и шотов.
///
/// Реализует требования:
/// - 35.5: Отображение сцен и шотов
/// - 33.1–33.2: Навигация по сценам
/// - 33.5: Переключение шотов одним кликом
/// - 31.1: При создании шота предоставляется опция «Использовать локацию»
class ProjectNavigator extends ConsumerWidget {
  const ProjectNavigator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final structure = ref.watch(shotControllerProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Заголовок
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
          child: Row(
            children: [
              const Text(
                'Проект',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              // Добавить сцену
              Tooltip(
                message: 'Добавить сцену',
                child: IconButton(
                  icon: const Icon(Icons.add, size: 16),
                  onPressed: () => _addScene(context, ref),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ),
            ],
          ),
        ),

        // Список сцен
        Expanded(
          child: ListView.builder(
            itemCount: structure.scenes.length,
            itemBuilder: (context, sceneIdx) {
              final scene = structure.scenes[sceneIdx];
              final isCurrentScene = scene.id == structure.currentSceneId;

              return _SceneItem(
                scene: scene,
                isCurrentScene: isCurrentScene,
                currentShotId: structure.currentShotId,
                onAddShot: () => _addShot(context, ref, scene.id),
                onSwitchShot: (shotId) {
                  ref
                      .read(shotControllerProvider.notifier)
                      .switchToShot(shotId);
                },
                onRemoveShot: (shotId) {
                  ref.read(shotControllerProvider.notifier).removeShot(shotId);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _addScene(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController(text: 'Сцена');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая сцена'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Название'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Создать')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      ref.read(shotControllerProvider.notifier).addScene(name);
    }
  }

  Future<void> _addShot(
      BuildContext context, WidgetRef ref, String sceneId) async {
    await _showAddShotDialog(context, ref);
  }

  /// Диалог создания нового шота (Req 31.1).
  ///
  /// Предоставляет два варианта:
  ///  1. Пустой шот
  ///  2. Шот с локацией из библиотеки (Req 31.1–31.4)
  Future<void> _showAddShotDialog(BuildContext context, WidgetRef ref) async {
    final choice = await showDialog<_AddShotChoice>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Новый шот'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, _AddShotChoice.empty),
            child: const ListTile(
              leading: Icon(Icons.camera_roll_outlined),
              title: Text('Пустой шот'),
              subtitle: Text('Начать с чистого холста'),
              dense: true,
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, _AddShotChoice.useLocation),
            child: const ListTile(
              leading: Icon(Icons.location_on_outlined),
              title: Text('Использовать локацию'),
              subtitle: Text('Загрузить стены, проёмы и мебель из библиотеки'),
              dense: true,
            ),
          ),
        ],
      ),
    );

    if (choice == null || !context.mounted) return;

    if (choice == _AddShotChoice.empty) {
      ref.read(shotControllerProvider.notifier).addShot();
    } else {
      await _showPickLocationDialog(context, ref);
    }
  }

  /// Диалог выбора локации из библиотеки (Req 31.2, 31.3).
  Future<void> _showPickLocationDialog(
      BuildContext context, WidgetRef ref) async {
    final service = ref.read(locationServiceProvider);
    await service.load();

    if (!context.mounted) return;

    final locations = service.locations;

    if (locations.isEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Библиотека локаций пуста'),
          content: const Text(
            'Сначала сохраните локацию через панель «Локации».',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    Location? selectedLocation;
    final numberCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Выбрать локацию'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Выберите локацию из библиотеки. '
                  'В новый шот будут загружены только стены, проёмы и мебель. '
                  'Приборы, актёры и камеры не переносятся.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: locations.length,
                    itemBuilder: (_, i) {
                      final loc = locations[i];
                      final isSelected = loc == selectedLocation;
                      return ListTile(
                        leading: Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 18,
                          color: isSelected
                              ? AppTheme.primary
                              : AppTheme.textDisabled,
                        ),
                        title: Text(loc.name,
                            style: const TextStyle(fontSize: 13)),
                        subtitle: loc.description.isNotEmpty
                            ? Text(loc.description,
                                style: const TextStyle(fontSize: 11))
                            : null,
                        dense: true,
                        selected: isSelected,
                        onTap: () => setState(() => selectedLocation = loc),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: numberCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Номер шота (необязательно)',
                    hintText: 'Например: 2A',
                    isDense: true,
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Описание',
                    isDense: true,
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add_to_photos_outlined, size: 16),
              label: const Text('Создать шот'),
              onPressed: selectedLocation == null
                  ? null
                  : () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && selectedLocation != null && context.mounted) {
      ref.read(locationServiceProvider).applyLocationToNewShot(
            selectedLocation!,
            shotNumber:
                numberCtrl.text.trim().isEmpty ? null : numberCtrl.text.trim(),
            description: descCtrl.text.trim().isEmpty
                ? 'Локация: ${selectedLocation!.name}'
                : descCtrl.text.trim(),
          );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Новый шот с локацией «${selectedLocation!.name}» создан'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}

class _SceneItem extends StatelessWidget {
  final dynamic scene;
  final bool isCurrentScene;
  final String? currentShotId;
  final VoidCallback onAddShot;
  final void Function(String) onSwitchShot;
  final void Function(String) onRemoveShot;

  const _SceneItem({
    required this.scene,
    required this.isCurrentScene,
    required this.currentShotId,
    required this.onAddShot,
    required this.onSwitchShot,
    required this.onRemoveShot,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Заголовок сцены
        Container(
          color: isCurrentScene
              ? AppTheme.surfaceVariant.withValues(alpha: 0.4)
              : Colors.transparent,
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.movie_outlined, size: 16),
            title: Text(
              scene.name as String,
              style: TextStyle(
                fontSize: 12,
                fontWeight:
                    isCurrentScene ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.add, size: 14),
              onPressed: onAddShot,
              tooltip: 'Добавить шот',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
          ),
        ),

        // Шоты
        ...List.generate(
          (scene.shots as List).length,
          (i) {
            final shot = scene.shots[i];
            final isCurrentShot = shot.id == currentShotId;

            return InkWell(
              onTap: () => onSwitchShot(shot.id as String),
              child: Container(
                color: isCurrentShot
                    ? AppTheme.primary.withValues(alpha: 0.15)
                    : Colors.transparent,
                padding: const EdgeInsets.fromLTRB(32, 4, 8, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.camera_roll_outlined,
                      size: 12,
                      color: isCurrentShot
                          ? AppTheme.primary
                          : AppTheme.textDisabled,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Шот ${shot.number}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isCurrentShot
                              ? AppTheme.primary
                              : AppTheme.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if ((shot.description as String).isNotEmpty)
                      Expanded(
                        child: Text(
                          shot.description as String,
                          style: const TextStyle(
                              fontSize: 10, color: AppTheme.textDisabled),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 12),
                      onPressed: () => onRemoveShot(shot.id as String),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      color: AppTheme.textDisabled,
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        const Divider(height: 1, indent: 12, endIndent: 12),
      ],
    );
  }
}

/// Выбор режима создания нового шота.
enum _AddShotChoice {
  /// Создать пустой шот.
  empty,

  /// Создать шот на основе локации из библиотеки.
  useLocation,
}
