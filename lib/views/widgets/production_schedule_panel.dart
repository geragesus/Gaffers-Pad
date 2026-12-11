import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/project/shot.dart';
import '../../services/production_schedule.dart';
import '../../services/shot_controller.dart';
import '../../theme/app_theme.dart';

/// Панель производственного расписания.
///
/// Реализует требования:
/// - 61.1–61.5: Модель расписания (ProductionSchedule / ShootingDay)
/// - 61.6: Календарный вид с перетаскиванием шотов по съёмочным дням
class ProductionSchedulePanel extends ConsumerStatefulWidget {
  const ProductionSchedulePanel({super.key});

  @override
  ConsumerState<ProductionSchedulePanel> createState() =>
      _ProductionSchedulePanelState();
}

class _ProductionSchedulePanelState
    extends ConsumerState<ProductionSchedulePanel> {
  static const _uuid = Uuid();

  /// Добавить съёмочный день с выбором даты.
  Future<void> _addDay(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null) return;

    ref.read(productionScheduleProvider.notifier).update(
          (s) => s.addDay(
            ShootingDay(
              id: _uuid.v4(),
              date: picked,
            ),
          ),
        );
  }

  /// Добавить шот из текущей структуры проекта в съёмочный день.
  void _addShotToDay(int dayIndex, String shotId) {
    final structure = ref.read(shotControllerProvider);
    // Ищем шот во всех сценах
    Shot? found;
    for (final scene in structure.scenes) {
      for (final shot in scene.shots) {
        if (shot.id == shotId) {
          found = shot;
          break;
        }
      }
      if (found != null) break;
    }
    if (found == null) return;

    final shot = found;
    ref.read(productionScheduleProvider.notifier).update((s) {
      final day = s.days[dayIndex];
      final updated = day.addShot(shot);
      return s.updateDayAt(dayIndex, updated);
    });
  }

  /// Удалить шот из съёмочного дня.
  void _removeShotFromDay(int dayIndex, String shotId) {
    ref.read(productionScheduleProvider.notifier).update((s) {
      final day = s.days[dayIndex];
      final updated = day.removeShot(shotId);
      return s.updateDayAt(dayIndex, updated);
    });
  }

  /// Переместить шот из одного дня в другой (drag-and-drop Req 61.6).
  void _moveShotToDay(String shotId, int fromDayIndex, int toDayIndex) {
    if (fromDayIndex == toDayIndex) return;
    ref.read(productionScheduleProvider.notifier).update((s) {
      final fromDay = s.days[fromDayIndex];
      final shot = fromDay.shots.where((sh) => sh.id == shotId).firstOrNull;
      if (shot == null) return s;

      final updatedFrom = fromDay.removeShot(shotId);
      final updatedTo = s.days[toDayIndex].addShot(shot);

      var result = s.updateDayAt(fromDayIndex, updatedFrom);
      result = result.updateDayAt(toDayIndex, updatedTo);
      return result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final schedule = ref.watch(productionScheduleProvider);
    final structure = ref.watch(shotControllerProvider);

    // Все шоты из проекта для drag source
    final allShots = structure.scenes
        .expand(
            (scene) => scene.shots.map((shot) => (scene: scene, shot: shot)))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Заголовок и кнопка добавления дня ────────────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              schedule.projectName,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            TextButton.icon(
              onPressed: () => _addDay(context),
              icon: const Icon(Icons.calendar_today_outlined, size: 14),
              label: const Text('+ День'),
              style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Конфликты оборудования ────────────────────────────────────
        if (schedule.detectEquipmentConflicts().isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
              border:
                  Border.all(color: AppTheme.warning.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: 14, color: AppTheme.warning),
                    SizedBox(width: 6),
                    Text(
                      'Конфликты оборудования',
                      style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.warning,
                          fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ...schedule.detectEquipmentConflicts().map(
                      (c) => Text(
                        c,
                        style: const TextStyle(fontSize: 10, color: AppTheme.warning),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // ── Список съёмочных дней ─────────────────────────────────────
        if (schedule.days.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                'Нет съёмочных дней.\nНажмите «+ День» для добавления.',
                style: TextStyle(fontSize: 11, color: AppTheme.textDisabled),
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ...schedule.days.asMap().entries.map((entry) {
            final dayIndex = entry.key;
            final day = entry.value;
            return _ShootingDayCard(
              day: day,
              dayIndex: dayIndex,
              allShots: allShots,
              onAddShot: (shotId) => _addShotToDay(dayIndex, shotId),
              onRemoveShot: (shotId) => _removeShotFromDay(dayIndex, shotId),
              onShotDropped: (shotId, fromIndex) =>
                  _moveShotToDay(shotId, fromIndex, dayIndex),
              onRemoveDay: () {
                ref
                    .read(productionScheduleProvider.notifier)
                    .update((s) => s.removeDayAt(dayIndex));
              },
            );
          }),

        const SizedBox(height: 8),

        // ── Сводка по оборудованию ────────────────────────────────────
        if (schedule.days.isNotEmpty) ...[
          const Divider(height: 1),
          const SizedBox(height: 8),
          _RentalSummary(schedule: schedule),
        ],
      ],
    );
  }
}

// ── Карточка съёмочного дня ───────────────────────────────────────────────

class _ShootingDayCard extends StatefulWidget {
  final ShootingDay day;
  final int dayIndex;
  final List<({SceneItem scene, Shot shot})> allShots;
  final ValueChanged<String> onAddShot;
  final ValueChanged<String> onRemoveShot;
  final void Function(String shotId, int fromDayIndex) onShotDropped;
  final VoidCallback onRemoveDay;

  const _ShootingDayCard({
    required this.day,
    required this.dayIndex,
    required this.allShots,
    required this.onAddShot,
    required this.onRemoveShot,
    required this.onShotDropped,
    required this.onRemoveDay,
  });

  @override
  State<_ShootingDayCard> createState() => _ShootingDayCardState();
}

class _ShootingDayCardState extends State<_ShootingDayCard> {
  bool _isDragOver = false;

  @override
  Widget build(BuildContext context) {
    final dateStr = _formatDate(widget.day.date);

    return DragTarget<_ShotDragData>(
      onWillAcceptWithDetails: (details) {
        setState(() => _isDragOver = true);
        return details.data.fromDayIndex != widget.dayIndex;
      },
      onAcceptWithDetails: (details) {
        setState(() => _isDragOver = false);
        widget.onShotDropped(details.data.shotId, details.data.fromDayIndex);
      },
      onLeave: (_) => setState(() => _isDragOver = false),
      builder: (context, candidateData, rejectedData) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: _isDragOver
                ? AppTheme.primary.withValues(alpha: 0.1)
                : AppTheme.surfaceVariant.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isDragOver
                  ? AppTheme.primary.withValues(alpha: 0.6)
                  : AppTheme.gridMajor,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Заголовок дня
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 6, 6),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_month_outlined,
                        size: 14, color: AppTheme.textDisabled),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'День ${widget.dayIndex + 1} — $dateStr',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    // Кнопка добавить шот
                    if (widget.allShots.isNotEmpty)
                      _AddShotButton(
                        allShots: widget.allShots,
                        existingIds: widget.day.shots.map((s) => s.id).toSet(),
                        onSelected: widget.onAddShot,
                      ),
                    // Удалить день
                    IconButton(
                      icon: const Icon(Icons.close, size: 14),
                      onPressed: widget.onRemoveDay,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                      tooltip: 'Удалить день',
                      color: AppTheme.textDisabled,
                    ),
                  ],
                ),
              ),

              // Шоты дня
              if (widget.day.shots.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: Text(
                    _isDragOver
                        ? 'Отпустите для добавления шота'
                        : 'Нет шотов. Перетащите или добавьте.',
                    style: TextStyle(
                      fontSize: 10,
                      color: _isDragOver
                          ? AppTheme.primary
                          : AppTheme.textDisabled,
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: widget.day.shots.map((shot) {
                      return Draggable<_ShotDragData>(
                        data: _ShotDragData(
                            shotId: shot.id, fromDayIndex: widget.dayIndex),
                        feedback: Material(
                          color: Colors.transparent,
                          child: _ShotChip(
                            shot: shot,
                            onRemove: null,
                            isDragging: true,
                          ),
                        ),
                        childWhenDragging: Opacity(
                          opacity: 0.4,
                          child: _ShotChip(shot: shot, onRemove: null),
                        ),
                        child: _ShotChip(
                          shot: shot,
                          onRemove: () => widget.onRemoveShot(shot.id),
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _formatDate(DateTime date) {
    const months = [
      'янв',
      'фев',
      'мар',
      'апр',
      'май',
      'июн',
      'июл',
      'авг',
      'сен',
      'окт',
      'ноя',
      'дек',
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}

// ── Чип шота ──────────────────────────────────────────────────────────────

class _ShotChip extends StatelessWidget {
  final Shot shot;
  final VoidCallback? onRemove;
  final bool isDragging;

  const _ShotChip({
    required this.shot,
    required this.onRemove,
    this.isDragging = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: isDragging
            ? AppTheme.primary.withValues(alpha: 0.3)
            : AppTheme.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isDragging
              ? AppTheme.primary.withValues(alpha: 0.8)
              : AppTheme.primary.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Шот ${shot.number}',
            style: const TextStyle(fontSize: 11, color: AppTheme.info),
          ),
          if (shot.description.isNotEmpty) ...[
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 80),
              child: Text(
                shot.description,
                style: const TextStyle(fontSize: 10, color: AppTheme.textDisabled),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ],
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onRemove,
              child: const Icon(Icons.close, size: 10, color: AppTheme.textDisabled),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Кнопка добавления шота ────────────────────────────────────────────────

class _AddShotButton extends StatelessWidget {
  final List<({SceneItem scene, Shot shot})> allShots;
  final Set<String> existingIds;
  final ValueChanged<String> onSelected;

  const _AddShotButton({
    required this.allShots,
    required this.existingIds,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final available =
        allShots.where((e) => !existingIds.contains(e.shot.id)).toList();
    if (available.isEmpty) return const SizedBox.shrink();

    return PopupMenuButton<String>(
      tooltip: 'Добавить шот',
      icon: const Icon(Icons.add, size: 16, color: AppTheme.textDisabled),
      iconSize: 16,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      itemBuilder: (_) => available
          .map((e) => PopupMenuItem<String>(
                value: e.shot.id,
                child: Text(
                  '${e.scene.name} / Шот ${e.shot.number}'
                  '${e.shot.description.isNotEmpty ? " — ${e.shot.description}" : ""}',
                  style: const TextStyle(fontSize: 12),
                ),
              ))
          .toList(),
      onSelected: onSelected,
    );
  }
}

// ── Сводка по оборудованию ────────────────────────────────────────────────

class _RentalSummary extends StatelessWidget {
  final ProductionSchedule schedule;

  const _RentalSummary({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final rental = schedule.buildRentalList();
    if (rental.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Список оборудования',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        ...rental.entries.map(
          (e) => Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                const Icon(Icons.lightbulb_outline,
                    size: 12, color: AppTheme.textDisabled),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    e.key,
                    style: const TextStyle(fontSize: 11, color: AppTheme.textPrimary),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceVariant.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    '× ${e.value}',
                    style:
                        const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── Данные для drag-and-drop ──────────────────────────────────────────────

class _ShotDragData {
  final String shotId;
  final int fromDayIndex;

  const _ShotDragData({required this.shotId, required this.fromDayIndex});
}
