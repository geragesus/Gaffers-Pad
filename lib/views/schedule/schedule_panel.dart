import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/schedule_provider.dart';
import '../../services/production_schedule.dart';
import '../../theme/app_theme.dart';

/// Production schedule panel showing shooting days in a calendar-style list.
///
/// Supports drag-and-drop of shot chips between days (Requirement 61.6).
class SchedulePanel extends ConsumerWidget {
  const SchedulePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final schedule = ref.watch(scheduleProvider);
    final notifier = ref.read(scheduleProvider.notifier);

    return Scaffold(
      backgroundColor: const Color(0xFF1E1E1E),
      appBar: AppBar(
        title: const Text('Расписание съёмок'),
        backgroundColor: const Color(0xFF2C2C2C),
        elevation: 0,
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Добавить день'),
            onPressed: () => _showAddDayDialog(context, notifier),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: schedule.days.isEmpty
          ? _buildEmptyState(context, notifier)
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: schedule.days.length,
              itemBuilder: (ctx, index) => _ShootingDayCard(
                day: schedule.days[index],
                dayIndex: index,
                notifier: notifier,
              ),
            ),
    );
  }

  Widget _buildEmptyState(BuildContext context, ScheduleNotifier notifier) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.calendar_today_outlined,
              size: 64, color: AppTheme.gridMajor),
          const SizedBox(height: 16),
          const Text(
            'Расписание пусто',
            style: TextStyle(fontSize: 18, color: AppTheme.textDisabled),
          ),
          const SizedBox(height: 8),
          const Text(
            'Добавьте съёмочный день, чтобы начать',
            style: TextStyle(fontSize: 13, color: AppTheme.textDisabled),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Добавить день'),
            onPressed: () => _showAddDayDialog(context, notifier),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddDayDialog(
      BuildContext context, ScheduleNotifier notifier) async {
    final result = await showDialog<_AddDayResult>(
      context: context,
      builder: (_) => const _AddDayDialog(),
    );
    if (result == null) return;
    notifier.addShootingDay(
      date: result.date,
      location: result.location,
      notes: result.notes,
    );
  }
}

// ── Shooting day card ─────────────────────────────────────────────────────

class _ShootingDayCard extends StatelessWidget {
  final ShootingDay day;
  final int dayIndex;
  final ScheduleNotifier notifier;

  const _ShootingDayCard({
    required this.day,
    required this.dayIndex,
    required this.notifier,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr = _formatDate(day.date);
    final durationStr = day.estimatedDuration > 0
        ? '${day.estimatedDuration.toStringAsFixed(1)} ч'
        : '—';

    return DragTarget<_ShotDragData>(
      onWillAcceptWithDetails: (details) =>
          details.data.sourceDayIndex != dayIndex,
      onAcceptWithDetails: (details) {
        notifier.moveShotToDay(
          sourceDayIndex: details.data.sourceDayIndex,
          targetDayIndex: dayIndex,
          shotId: details.data.shotId,
        );
      },
      builder: (ctx, candidateData, rejectedData) {
        final isHighlighted = candidateData.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isHighlighted ? AppTheme.surfaceVariant : AppTheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: isHighlighted
                ? Border.all(color: AppTheme.primary, width: 1.5)
                : Border.all(color: Colors.transparent, width: 1.5),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 4,
                  offset: Offset(0, 2)),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Header row ──────────────────────────────────────────
                Row(
                  children: [
                    const Icon(Icons.calendar_today,
                        size: 16, color: AppTheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      dateStr,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textTitle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        day.location.isEmpty
                            ? 'Локация не указана'
                            : day.location,
                        style: TextStyle(
                          fontSize: 13,
                          color: day.location.isEmpty
                              ? AppTheme.textDisabled
                              : AppTheme.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Duration badge
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.canvasBackground,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.schedule,
                              size: 12, color: AppTheme.textDisabled),
                          const SizedBox(width: 4),
                          Text(
                            durationStr,
                            style: const TextStyle(
                                fontSize: 12, color: AppTheme.textDisabled),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Delete day button
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: AppTheme.textDisabled),
                      tooltip: 'Удалить день',
                      onPressed: () =>
                          _confirmDeleteDay(context, dayIndex, notifier),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                    ),
                  ],
                ),

                // ── Notes ────────────────────────────────────────────────
                if (day.notes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    day.notes,
                    style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textDisabled,
                        fontStyle: FontStyle.italic),
                  ),
                ],

                const SizedBox(height: 10),
                const Divider(height: 1, color: AppTheme.gridMajor),
                const SizedBox(height: 10),

                // ── Shot chips ───────────────────────────────────────────
                _ShotChipsRow(
                  day: day,
                  dayIndex: dayIndex,
                  notifier: notifier,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatDate(DateTime date) {
    const weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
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
    final wd = weekdays[date.weekday - 1];
    final m = months[date.month - 1];
    return '$wd, ${date.day} $m ${date.year}';
  }

  void _confirmDeleteDay(
      BuildContext context, int index, ScheduleNotifier notifier) {
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить день?'),
        content:
            const Text('Этот съёмочный день и все его кадры будут удалены.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFCF6679)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true) notifier.removeShootingDay(index);
    });
  }
}

// ── Shot chips row ────────────────────────────────────────────────────────

class _ShotChipsRow extends StatelessWidget {
  final ShootingDay day;
  final int dayIndex;
  final ScheduleNotifier notifier;

  const _ShotChipsRow({
    required this.day,
    required this.dayIndex,
    required this.notifier,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        // Existing shot chips
        for (final shot in day.shots)
          Draggable<_ShotDragData>(
            data: _ShotDragData(
              sourceDayIndex: dayIndex,
              shotId: shot.id,
              shotNumber: shot.number,
            ),
            feedback: Material(
              color: Colors.transparent,
              child: _ShotChip(
                label: shot.number,
                isDragging: true,
                onDelete: null,
              ),
            ),
            childWhenDragging: Opacity(
              opacity: 0.35,
              child: _ShotChip(
                label: shot.number,
                isDragging: false,
                onDelete: null,
              ),
            ),
            child: _ShotChip(
              label: shot.number,
              isDragging: false,
              onDelete: () => notifier.removeShotFromDay(dayIndex, shot.id),
            ),
          ),

        // "Add shot" chip button
        _AddShotChip(
          onAdd: (label) => notifier.addShotToDay(dayIndex, label),
        ),
      ],
    );
  }
}

// ── Individual chip widgets ───────────────────────────────────────────────

class _ShotChip extends StatelessWidget {
  final String label;
  final bool isDragging;
  final VoidCallback? onDelete;

  const _ShotChip({
    required this.label,
    required this.isDragging,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isDragging
            ? AppTheme.primary
            : AppTheme.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.primary.withValues(alpha: 0.6),
        ),
        boxShadow: isDragging
            ? const [
                BoxShadow(
                    color: Color(0x80000000),
                    blurRadius: 8,
                    offset: Offset(2, 4)),
              ]
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
                fontSize: 12,
                color: isDragging ? AppTheme.textTitle : AppTheme.info,
                fontWeight: FontWeight.w500),
          ),
          if (onDelete != null) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onDelete,
              child: const Icon(Icons.close, size: 12, color: AppTheme.textDisabled),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddShotChip extends StatelessWidget {
  final void Function(String label) onAdd;

  const _AddShotChip({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _showAddShotDialog(context),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.gridMajor),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add, size: 12, color: AppTheme.textDisabled),
            SizedBox(width: 4),
            Text(
              'Кадр',
              style: TextStyle(fontSize: 12, color: AppTheme.textDisabled),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddShotDialog(BuildContext context) async {
    final controller = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Добавить кадр'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Номер кадра',
            hintText: 'Например: 1A, 2B, 3',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Добавить'),
          ),
        ],
      ),
    );
    if (label != null && label.isNotEmpty) onAdd(label);
  }
}

// ── Add day dialog ────────────────────────────────────────────────────────

class _AddDayResult {
  final DateTime date;
  final String location;
  final String notes;

  const _AddDayResult({
    required this.date,
    required this.location,
    required this.notes,
  });
}

class _AddDayDialog extends StatefulWidget {
  const _AddDayDialog();

  @override
  State<_AddDayDialog> createState() => _AddDayDialogState();
}

class _AddDayDialogState extends State<_AddDayDialog> {
  DateTime _date = DateTime.now();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();
  final _durationController = TextEditingController(text: '8');

  @override
  void dispose() {
    _locationController.dispose();
    _notesController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dateStr = _formatDate(_date);

    return AlertDialog(
      title: const Text('Добавить съёмочный день'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Date picker row
            const Text('Дата',
                style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textDisabled,
                    fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.gridMajor),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today,
                        size: 16, color: AppTheme.primary),
                    const SizedBox(width: 8),
                    Text(dateStr,
                        style: const TextStyle(
                            color: AppTheme.textPrimary, fontSize: 14)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Location
            TextField(
              controller: _locationController,
              decoration: const InputDecoration(
                labelText: 'Локация',
                hintText: 'Название места съёмки',
              ),
            ),
            const SizedBox(height: 12),

            // Notes
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Заметки (необязательно)',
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
        ElevatedButton(
          onPressed: () {
            final location = _locationController.text.trim();
            Navigator.pop(
              context,
              _AddDayResult(
                date: _date,
                location: location,
                notes: _notesController.text.trim(),
              ),
            );
          },
          child: const Text('Добавить'),
        ),
      ],
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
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

// ── Drag data ─────────────────────────────────────────────────────────────

class _ShotDragData {
  final int sourceDayIndex;
  final String shotId;
  final String shotNumber;

  const _ShotDragData({
    required this.sourceDayIndex,
    required this.shotId,
    required this.shotNumber,
  });
}
