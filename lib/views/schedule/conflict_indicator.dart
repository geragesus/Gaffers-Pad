import 'package:flutter/material.dart';

import '../../models/schedule/equipment_conflict.dart';
import '../../theme/app_theme.dart';

/// Виджет-индикатор конфликтов оборудования.
///
/// Отображает значок предупреждения с количеством конфликтов.
/// При нажатии открывает диалог со списком конфликтов.
///
/// Реализует требования 66.1–66.4.
class ConflictIndicator extends StatelessWidget {
  /// Список конфликтов оборудования для отображения.
  final List<EquipmentConflict> conflicts;

  /// Создать индикатор конфликтов.
  ///
  /// [conflicts] — список обнаруженных конфликтов.
  const ConflictIndicator({
    super.key,
    required this.conflicts,
  });

  @override
  Widget build(BuildContext context) {
    if (conflicts.isEmpty) return const SizedBox.shrink();

    final hasCritical =
        conflicts.any((c) => c.severity == ConflictSeverity.critical);
    final color = hasCritical ? AppTheme.error : AppTheme.warning;

    return GestureDetector(
      onTap: () => _showConflictsDialog(context),
      child: Tooltip(
        message: _tooltipMessage(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: color,
              size: 24,
            ),
            Positioned(
              top: -4,
              right: -4,
              child: _ConflictBadge(
                count: conflicts.length,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _tooltipMessage() {
    final criticalCount =
        conflicts.where((c) => c.severity == ConflictSeverity.critical).length;
    final warningCount =
        conflicts.where((c) => c.severity == ConflictSeverity.warning).length;

    final parts = <String>[];
    if (criticalCount > 0) parts.add('$criticalCount критических');
    if (warningCount > 0) parts.add('$warningCount предупреждений');
    return 'Конфликты оборудования: ${parts.join(', ')}';
  }

  void _showConflictsDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => _ConflictsDialog(conflicts: conflicts),
    );
  }
}

/// Диалог со списком конфликтов оборудования.
class _ConflictsDialog extends StatelessWidget {
  final List<EquipmentConflict> conflicts;

  const _ConflictsDialog({required this.conflicts});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.amber),
          const SizedBox(width: 8),
          Text(
            'Конфликты оборудования',
            style: theme.textTheme.titleLarge,
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: conflicts.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) =>
              _ConflictTile(conflict: conflicts[index]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

/// Плитка отдельного конфликта в диалоге.
class _ConflictTile extends StatelessWidget {
  final EquipmentConflict conflict;

  const _ConflictTile({required this.conflict});

  @override
  Widget build(BuildContext context) {
    final isCritical = conflict.severity == ConflictSeverity.critical;
    final color = isCritical ? AppTheme.error : AppTheme.warning;
    final severityLabel = isCritical ? 'Критический' : 'Предупреждение';

    final date = conflict.date;
    final dateStr =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.circle, color: color, size: 10),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        conflict.equipmentName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withAlpha(30),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: color.withAlpha(100)),
                      ),
                      child: Text(
                        severityLabel,
                        style: TextStyle(
                          color: color,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Дата: $dateStr',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  'Требуется: ${conflict.requiredQuantity} шт, '
                  'Доступно: ${conflict.availableQuantity} шт',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (conflict.conflictingShotIds.isNotEmpty)
                  Text(
                    'Шоты: ${conflict.conflictingShotIds.join(', ')}',
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Маленький бейдж с числом конфликтов.
class _ConflictBadge extends StatelessWidget {
  final int count;
  final Color color;

  const _ConflictBadge({required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: AppTheme.textTitle,
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}
