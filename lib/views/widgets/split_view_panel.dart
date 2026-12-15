import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/shot.dart';
import '../../models/scene_state.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';
import '../../services/split_view_controller.dart';
import '../../theme/app_theme.dart';
import '../../views/canvas/split_canvas_view.dart';

/// Панель сравнения двух видов (Split View Comparison).
///
/// Отображает два холста бок о бок (Requirement 44.1–44.5).
/// Поддерживает:
/// - Выбор шота для каждой панели (44.1, 44.2)
/// - Синхронизацию пана и зума (44.3)
/// - Подсветку различий в расстановке приборов (44.4, 44.5)
class SplitViewPanel extends ConsumerWidget {
  const SplitViewPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final splitState = ref.watch(splitViewControllerProvider);
    final currentScene = ref.watch(sceneControllerProvider);
    final projectStructure = ref.watch(shotControllerProvider);

    // Левая сцена: выбранный шот или текущая сцена
    final leftScene = splitState.leftShot?.sceneState ?? currentScene;
    final rightScene = splitState.rightShot?.sceneState;

    // Вычисляем различия (Req 44.4, 44.5)
    FixtureDifferences? diffs;
    if (rightScene != null && splitState.showDifferences) {
      diffs = FixtureDifferences.compute(leftScene, rightScene);
    }

    final leftLabel = splitState.leftShot != null
        ? 'Шот ${splitState.leftShot!.number}'
        : 'Текущая сцена';
    final rightLabel = splitState.rightShot != null
        ? 'Шот ${splitState.rightShot!.number}'
        : 'Выберите шот...';

    return Column(
      children: [
        // Панель управления split view
        _SplitViewControls(
          splitState: splitState,
          projectStructure: projectStructure,
          ref: ref,
        ),
        // Легенда различий (Req 44.4, 44.5) — показывается когда включены различия
        if (splitState.showDifferences && rightScene != null)
          Container(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
            child: const SplitViewLegend(),
          ),
        // Два холста бок о бок (Req 44.1, 44.2)
        Expanded(
          child: Row(
            children: [
              // Левая панель
              Expanded(
                child: SplitPanelView(
                  key: const ValueKey('split_left'),
                  scene: leftScene,
                  viewport: splitState.leftViewport,
                  onViewportChanged: (vp) => ref
                      .read(splitViewControllerProvider.notifier)
                      .setLeftViewport(vp),
                  differences: diffs,
                  showDifferences: splitState.showDifferences,
                  isLeft: true,
                  label: leftLabel,
                ),
              ),
              // Разделитель
              const _Divider(),
              // Правая панель
              Expanded(
                child: rightScene != null
                    ? SplitPanelView(
                        key: const ValueKey('split_right'),
                        scene: rightScene,
                        viewport: splitState.rightViewport,
                        onViewportChanged: (vp) => ref
                            .read(splitViewControllerProvider.notifier)
                            .setRightViewport(vp),
                        differences: diffs,
                        showDifferences: splitState.showDifferences,
                        isLeft: false,
                        label: rightLabel,
                      )
                    : _EmptyPanel(label: rightLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Панель управления ─────────────────────────────────────────────────────

class _SplitViewControls extends StatelessWidget {
  final SplitViewState splitState;
  final ProjectStructure projectStructure;
  final WidgetRef ref;

  const _SplitViewControls({
    required this.splitState,
    required this.projectStructure,
    required this.ref,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      color: Theme.of(context).colorScheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          // Заголовок
          Icon(Icons.compare, size: 16, color: AppTheme.textDisabled),
          const SizedBox(width: 8),
          Text(
            'Сравнение сцен',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(width: 16),

          // Выбор левого шота
          _ShotSelector(
            label: 'Левая:',
            selectedShot: splitState.leftShot,
            projectStructure: projectStructure,
            onSelected: (shot) => ref
                .read(splitViewControllerProvider.notifier)
                .setLeftShot(shot),
            allowNull: true,
            nullLabel: 'Текущая сцена',
          ),
          const SizedBox(width: 8),

          // Выбор правого шота
          _ShotSelector(
            label: 'Правая:',
            selectedShot: splitState.rightShot,
            projectStructure: projectStructure,
            onSelected: (shot) => ref
                .read(splitViewControllerProvider.notifier)
                .setRightShot(shot),
            allowNull: false,
            nullLabel: 'Не выбран',
          ),

          const Spacer(),

          // Синхронизация вьюпортов (Req 44.3)
          _ToggleChip(
            icon: Icons.sync,
            label: 'Синхронизация',
            active: splitState.syncViewports,
            onTap: () =>
                ref.read(splitViewControllerProvider.notifier).toggleSync(),
            tooltip: 'Синхронизировать пан и зум (Req 44.3)',
          ),
          const SizedBox(width: 8),

          // Подсветка различий (Req 44.4, 44.5)
          _ToggleChip(
            icon: Icons.difference_outlined,
            label: 'Различия',
            active: splitState.showDifferences,
            onTap: () => ref
                .read(splitViewControllerProvider.notifier)
                .toggleDifferences(),
            tooltip:
                'Показать различия в расстановке приборов (Req 44.4, 44.5)',
          ),
          const SizedBox(width: 8),

          // Сброс вьюпорта
          IconButton(
            icon: const Icon(Icons.fit_screen, size: 16),
            onPressed: () =>
                ref.read(splitViewControllerProvider.notifier).resetViewports(),
            tooltip: 'Сбросить виды',
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
          const SizedBox(width: 4),

          // Закрыть split view
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            onPressed: () =>
                ref.read(splitViewControllerProvider.notifier).deactivate(),
            tooltip: 'Закрыть сравнение',
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }
}

// ── Выбор шота ────────────────────────────────────────────────────────────

class _ShotSelector extends StatelessWidget {
  final String label;
  final Shot? selectedShot;
  final ProjectStructure projectStructure;
  final void Function(Shot?) onSelected;
  final bool allowNull;
  final String nullLabel;

  const _ShotSelector({
    required this.label,
    required this.selectedShot,
    required this.projectStructure,
    required this.onSelected,
    required this.allowNull,
    required this.nullLabel,
  });

  @override
  Widget build(BuildContext context) {
    final currentLabel =
        selectedShot != null ? 'Шот ${selectedShot!.number}' : nullLabel;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppTheme.textDisabled),
        ),
        const SizedBox(width: 4),
        InkWell(
          onTap: () => _showShotPicker(context),
          borderRadius: BorderRadius.circular(4),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFF38332A)),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  currentLabel,
                  style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_drop_down,
                    size: 16, color: AppTheme.textDisabled),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showShotPicker(BuildContext context) async {
    final result = await showDialog<Shot?>(
      context: context,
      builder: (ctx) => _ShotPickerDialog(
        projectStructure: projectStructure,
        allowNull: allowNull,
        nullLabel: nullLabel,
      ),
    );
    // result == null means dialog cancelled, result == _nullSentinel means "clear"
    if (result == _nullSentinel) {
      onSelected(null);
    } else if (result != null) {
      onSelected(result);
    }
  }
}

/// Сентинел для «Текущая сцена» (null в диалоге).
final _nullSentinel = Shot(
  id: '__null__',
  number: '',
  sceneState: SceneState.empty(),
);

// ── Диалог выбора шота ────────────────────────────────────────────────────

class _ShotPickerDialog extends StatelessWidget {
  final ProjectStructure projectStructure;
  final bool allowNull;
  final String nullLabel;

  const _ShotPickerDialog({
    required this.projectStructure,
    required this.allowNull,
    required this.nullLabel,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Выберите шот'),
      contentPadding: const EdgeInsets.symmetric(vertical: 8),
      content: SizedBox(
        width: 320,
        child: ListView(
          shrinkWrap: true,
          children: [
            // Опция "Текущая сцена"
            if (allowNull)
              ListTile(
                dense: true,
                leading: const Icon(Icons.crop_square_outlined, size: 18),
                title: Text(nullLabel),
                onTap: () => Navigator.pop(context, _nullSentinel),
              ),

            // Шоты из всех сцен
            for (final scene in projectStructure.scenes)
              if (scene.shots.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text(
                    scene.name,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                for (final shot in scene.shots)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.movie_outlined, size: 18),
                    title: Text('Шот ${shot.number}'),
                    subtitle: shot.description.isNotEmpty
                        ? Text(
                            shot.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          )
                        : null,
                    onTap: () => Navigator.pop(context, shot),
                  ),
              ],

            if (projectStructure.scenes.every((s) => s.shots.isEmpty))
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Шоты не найдены.\nСоздайте шоты в навигаторе проекта.',
                  style: TextStyle(color: AppTheme.textDisabled, fontSize: 13),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}

// ── Вспомогательные виджеты ───────────────────────────────────────────────

/// Разделитель между двумя панелями.
class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 3,
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
    );
  }
}

/// Заглушка пустой правой панели.
class _EmptyPanel extends StatelessWidget {
  final String label;
  const _EmptyPanel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.canvasBackground,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.compare_arrows,
              size: 48,
              color: AppTheme.surfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              label,
              style: TextStyle(color: AppTheme.textDisabled, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Text(
              'Выберите шот для сравнения',
              style: TextStyle(color: AppTheme.gridMinor, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Кнопка-переключатель для управления split view.
class _ToggleChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final String tooltip;

  const _ToggleChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final color =
        active ? Theme.of(context).colorScheme.primary : Colors.white38;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: active
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.15)
                : Colors.transparent,
            border: Border.all(color: color.withValues(alpha: 0.5)),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Легенда для подсветки различий — показывает что обозначают цвета.
///
/// Используется при активном режиме split view с включёнными различиями.
class SplitViewLegend extends StatelessWidget {
  const SplitViewLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: const [
          _LegendItem(
            color: AppTheme.diffRemoved,
            label: 'Удалён',
            marker: '−',
          ),
          SizedBox(width: 12),
          _LegendItem(
            color: AppTheme.diffAdded,
            label: 'Добавлен',
            marker: '+',
          ),
          SizedBox(width: 12),
          _LegendItem(
            color: AppTheme.diffMoved,
            label: 'Перемещён',
            marker: '↔',
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  final String marker;

  const _LegendItem({
    required this.color,
    required this.label,
    required this.marker,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Center(
            child: Text(
              marker,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        ),
      ],
    );
  }
}
