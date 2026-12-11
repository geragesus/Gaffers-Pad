import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/project_version.dart';
import '../../services/version_manager.dart';

/// Панель истории версий проекта (Requirement 49.3).
///
/// Отображает список именованных версий с возможностью:
/// - Создания новой версии (Req 49.1, 49.2)
/// - Восстановления из версии (Req 49.4)
class VersionHistoryPanel extends ConsumerWidget {
  /// Создать панель истории версий.
  const VersionHistoryPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final versionState = ref.watch(versionManagerProvider);
    final versions =
        ref.read(versionManagerProvider.notifier).getVersionHistory();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Заголовок и кнопка создания версии
        Row(
          children: [
            const Icon(Icons.history, size: 18, color: Colors.white70),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'История версий',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _showCreateVersionDialog(context, ref),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Создать версию'),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),

        const Divider(height: 12),

        if (versions.isEmpty) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                'Версий пока нет.\nНажмите «Создать версию» чтобы сохранить\nтекущее состояние проекта.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.white38),
              ),
            ),
          ),
        ] else ...[
          // Список версий (Req 49.3)
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: versions.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, i) => _VersionRow(
              version: versions[i],
              onRestore: () => _confirmRestore(context, ref, versions[i]),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${versions.length} / 20 версий',
            style: const TextStyle(fontSize: 11, color: Colors.white38),
          ),
        ],

        // Используем versionState в билде, чтобы Flutter следил за изменениями
        // (без этого ref.watch не будет перестраивать виджет)
        SizedBox.shrink(
          key: ValueKey(versionState.versions.length),
        ),
      ],
    );
  }

  /// Диалог создания новой версии (Req 49.1).
  Future<void> _showCreateVersionDialog(
      BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final commentCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.save_alt_outlined, size: 20),
              SizedBox(width: 8),
              Text('Создать версию'),
            ],
          ),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Название версии *',
                    hintText: 'Например: Первый черновик',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commentCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Комментарий (необязательно)',
                    hintText: 'Описание изменений…',
                    border: OutlineInputBorder(),
                    isDense: true,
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
              onPressed: nameCtrl.text.trim().isNotEmpty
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
    final comment = commentCtrl.text.trim();

    ref.read(versionManagerProvider.notifier).createVersion(name, comment);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Версия «$name» создана'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// Диалог подтверждения восстановления версии (Req 49.4).
  Future<void> _confirmRestore(
      BuildContext context, WidgetRef ref, ProjectVersion version) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.restore, size: 20, color: Colors.orange),
            SizedBox(width: 8),
            Text('Восстановить версию'),
          ],
        ),
        content: Text(
          'Восстановить версию «${version.name}»?\n\n'
          'Текущие несохранённые изменения будут потеряны.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Восстановить'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    ref.read(versionManagerProvider.notifier).restoreVersion(version);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Восстановлена версия «${version.name}»'),
          duration: const Duration(seconds: 2),
        ),
      );
      Navigator.of(context).pop(); // закрываем панель после восстановления
    }
  }
}

/// Строка версии в списке истории.
class _VersionRow extends StatelessWidget {
  final ProjectVersion version;
  final VoidCallback onRestore;

  const _VersionRow({
    required this.version,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr = _formatDate(version.createdAt);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Иконка версии
          const Padding(
            padding: EdgeInsets.only(top: 2, right: 10),
            child: Icon(
              Icons.bookmark_outline,
              size: 16,
              color: Colors.white38,
            ),
          ),

          // Информация о версии
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Название
                Text(
                  version.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 2),
                // Дата и время
                Text(
                  dateStr,
                  style: const TextStyle(fontSize: 11, color: Colors.white38),
                ),
                // Комментарий (если есть)
                if (version.comment.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    version.comment,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white54,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Кнопка восстановления
          Tooltip(
            message: 'Восстановить эту версию',
            child: TextButton(
              onPressed: onRestore,
              style: TextButton.styleFrom(
                foregroundColor: Colors.orange,
                textStyle: const TextStyle(fontSize: 12),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
              ),
              child: const Text('Восстановить'),
            ),
          ),
        ],
      ),
    );
  }

  /// Форматировать дату и время.
  String _formatDate(DateTime dt) {
    final day = dt.day.toString().padLeft(2, '0');
    final month = dt.month.toString().padLeft(2, '0');
    final year = dt.year;
    final hour = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$day.$month.$year $hour:$min';
  }
}
