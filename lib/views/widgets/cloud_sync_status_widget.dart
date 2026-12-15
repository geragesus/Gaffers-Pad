/// Виджет индикатора статуса облачной синхронизации.
///
/// Показывает текущий статус ([SyncStatus]) и список активных пользователей
/// ([UserPresence]) в строке состояния.
///
/// Requirements: 48.2, 48.4, 48.5, 48.6
library cloud_sync_status_widget;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/cloud_sync_provider.dart';
import '../../services/cloud_sync/cloud_sync_models.dart';

/// Компактный индикатор статуса синхронизации для строки состояния.
///
/// Requirement 48.2, 48.6 — визуальный отклик на статус синхронизации.
class CloudSyncStatusIndicator extends ConsumerWidget {
  /// Creates a [CloudSyncStatusIndicator].
  const CloudSyncStatusIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(syncStatusProvider);
    final syncState = ref.watch(cloudSyncControllerProvider);

    return statusAsync.when(
      data: (status) => _buildIndicator(context, ref, status, syncState),
      loading: () =>
          _buildIndicator(context, ref, SyncStatus.syncing, syncState),
      error: (_, __) =>
          _buildIndicator(context, ref, SyncStatus.error, syncState),
    );
  }

  Widget _buildIndicator(
    BuildContext context,
    WidgetRef ref,
    SyncStatus status,
    CloudSyncState syncState,
  ) {
    final (icon, color, tooltip) = _statusProps(status);

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => _showSyncDialog(context, ref),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                _statusLabel(status),
                style: TextStyle(fontSize: 11, color: color),
              ),
              if (syncState.isLoading) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static (IconData, Color, String) _statusProps(SyncStatus status) {
    return switch (status) {
      SyncStatus.synced => (
          Icons.cloud_done_outlined,
          Colors.greenAccent,
          'Синхронизировано с облаком'
        ),
      SyncStatus.syncing => (
          Icons.cloud_sync_outlined,
          const Color(0xFFFFB454),
          'Синхронизация…'
        ),
      SyncStatus.offline => (
          Icons.cloud_off_outlined,
          Colors.orangeAccent,
          'Офлайн — изменения сохранены в очереди'
        ),
      SyncStatus.conflictResolved => (
          Icons.cloud_upload_outlined,
          Colors.amber,
          'Конфликт разрешён (последняя запись победила)'
        ),
      SyncStatus.error => (
          Icons.cloud_outlined,
          Colors.redAccent,
          'Ошибка синхронизации'
        ),
      SyncStatus.disconnected => (
          Icons.cloud_off_outlined,
          Colors.white38,
          'Облачная синхронизация отключена'
        ),
    };
  }

  static String _statusLabel(SyncStatus status) => switch (status) {
        SyncStatus.synced => 'Синхр.',
        SyncStatus.syncing => 'Синхр…',
        SyncStatus.offline => 'Офлайн',
        SyncStatus.conflictResolved => 'Конфликт',
        SyncStatus.error => 'Ошибка',
        SyncStatus.disconnected => 'Облако',
      };

  void _showSyncDialog(BuildContext context, WidgetRef ref) {
    showDialog<void>(
      context: context,
      builder: (ctx) => const CloudSyncDialog(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Индикатор присутствия пользователей
// ─────────────────────────────────────────────────────────────────────────────

/// Показывает аватары активных соавторов для заданного [projectId].
///
/// Requirement 48.5 — show active user presence indicators.
class UserPresenceIndicator extends ConsumerWidget {
  /// Идентификатор проекта, за которым наблюдаем.
  final String projectId;

  /// Creates a [UserPresenceIndicator].
  const UserPresenceIndicator({
    super.key,
    required this.projectId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presenceAsync = ref.watch(userPresenceProvider(projectId));

    return presenceAsync.when(
      data: (users) {
        final active = users.where((u) => u.isActive).toList();
        if (active.isEmpty) return const SizedBox.shrink();
        return _buildAvatarRow(context, active);
      },
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
    );
  }

  Widget _buildAvatarRow(BuildContext context, List<UserPresence> users) {
    const maxVisible = 3;
    final visible = users.take(maxVisible).toList();
    final overflow = users.length - maxVisible;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...visible.map(
          (u) => Tooltip(
            message: '${u.displayName} — активен',
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: _UserAvatar(user: u),
            ),
          ),
        ),
        if (overflow > 0)
          Tooltip(
            message: 'Ещё $overflow пользователей',
            child: CircleAvatar(
              radius: 9,
              backgroundColor: Colors.white24,
              child: Text(
                '+$overflow',
                style: const TextStyle(fontSize: 8, color: Colors.white70),
              ),
            ),
          ),
      ],
    );
  }
}

/// Маленький круглый аватар для одного пользователя.
class _UserAvatar extends StatelessWidget {
  final UserPresence user;
  const _UserAvatar({required this.user});

  @override
  Widget build(BuildContext context) {
    final initials = _initials(user.displayName);
    final color = _colorForId(user.userId);

    return CircleAvatar(
      radius: 9,
      backgroundColor: color,
      child: Text(
        initials,
        style: const TextStyle(
          fontSize: 8,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  static Color _colorForId(String id) {
    final colors = [
      const Color(0xFFFFB454),
      Colors.green,
      Colors.orange,
      Colors.purple,
      const Color(0xFF63BFA9),
      Colors.red,
      Colors.indigo,
      Colors.pink,
    ];
    final index = id.codeUnits.fold(0, (a, b) => a + b) % colors.length;
    return colors[index];
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Диалог настроек синхронизации
// ─────────────────────────────────────────────────────────────────────────────

/// Диалог управления облачной синхронизацией.
///
/// Позволяет войти/выйти, синхронизировать вручную, просмотреть очередь
/// офлайн-изменений и список активных пользователей.
///
/// Requirements: 48.1–48.6
class CloudSyncDialog extends ConsumerStatefulWidget {
  /// Creates a [CloudSyncDialog].
  const CloudSyncDialog({super.key});

  @override
  ConsumerState<CloudSyncDialog> createState() => _CloudSyncDialogState();
}

class _CloudSyncDialogState extends ConsumerState<CloudSyncDialog> {
  final _projectIdController = TextEditingController(text: 'my-project');

  @override
  void dispose() {
    _projectIdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final syncState = ref.watch(cloudSyncControllerProvider);
    final statusAsync = ref.watch(syncStatusProvider);
    final offlineQueue = ref.watch(offlineQueueProvider);

    final status = statusAsync.valueOrNull ?? SyncStatus.disconnected;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.cloud_sync_outlined, size: 20),
          const SizedBox(width: 8),
          const Text('Облачная синхронизация'),
          const Spacer(),
          _StatusChip(status: status),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Аутентификация
            const _SectionHeader('Аккаунт'),
            if (syncState.isSignedIn) ...[
              ListTile(
                dense: true,
                leading: const Icon(Icons.account_circle_outlined, size: 20),
                title: Text(
                  syncState.userId ?? '',
                  style: const TextStyle(fontSize: 12),
                ),
                subtitle: const Text(
                  'Анонимный пользователь',
                  style: TextStyle(fontSize: 11),
                ),
                trailing: TextButton(
                  onPressed: _isLoading(syncState)
                      ? null
                      : () => ref
                          .read(cloudSyncControllerProvider.notifier)
                          .signOut(),
                  child: const Text(
                    'Выйти',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Text(
                      'Не авторизован',
                      style: TextStyle(fontSize: 12, color: Colors.white54),
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: _isLoading(syncState)
                          ? null
                          : () => ref
                              .read(cloudSyncControllerProvider.notifier)
                              .signIn(),
                      icon: const Icon(Icons.login, size: 14),
                      label:
                          const Text('Войти', style: TextStyle(fontSize: 12)),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 20),

            // ID проекта и кнопка ручной синхронизации
            const _SectionHeader('Синхронизация проекта'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _projectIdController,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        labelText: 'ID проекта',
                        labelStyle: TextStyle(fontSize: 11),
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: (syncState.isSignedIn && !_isLoading(syncState))
                        ? () => ref
                            .read(cloudSyncControllerProvider.notifier)
                            .syncCurrentProject(
                                _projectIdController.text.trim())
                        : null,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                    ),
                    child: _isLoading(syncState)
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text(
                            'Синхр.',
                            style: TextStyle(fontSize: 12),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),

            // Офлайн очередь (Req 48.6)
            if (offlineQueue.isNotEmpty) ...[
              const Divider(height: 20),
              const _SectionHeader('Офлайн-очередь'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ожидает отправки: ${offlineQueue.length} обновл.',
                      style: const TextStyle(
                          fontSize: 12, color: Colors.orangeAccent),
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await ref
                            .read(cloudSyncControllerProvider.notifier)
                            .flushOfflineQueue();
                      },
                      icon: const Icon(Icons.upload_outlined, size: 14),
                      label: const Text('Отправить сейчас',
                          style: TextStyle(fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.orangeAccent),
                        foregroundColor: Colors.orangeAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Присутствие (Req 48.5)
            const Divider(height: 20),
            const _SectionHeader('Активные пользователи'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: UserPresenceIndicator(
                projectId: _projectIdController.text.trim(),
              ),
            ),

            // Сообщение об ошибке
            if (syncState.errorMessage != null) ...[
              const Divider(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  syncState.errorMessage!,
                  style: const TextStyle(fontSize: 11, color: Colors.redAccent),
                ),
              ),
            ],

            // Примечание о Windows-stub
            const Divider(height: 20),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Примечание: используется локальная заглушка (stub). '
                'Реальная синхронизация через Firebase будет доступна '
                'при официальной поддержке FlutterFire для Windows.',
                style: TextStyle(fontSize: 10, color: Colors.white38),
              ),
            ),
          ],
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

  bool _isLoading(CloudSyncState state) => state.isLoading;
}

// ── Вспомогательные виджеты ───────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.white54,
            letterSpacing: 0.5,
          ),
        ),
      );
}

class _StatusChip extends StatelessWidget {
  final SyncStatus status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final (_, color, _) = CloudSyncStatusIndicator._statusProps(status);
    final label = CloudSyncStatusIndicator._statusLabel(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, color: color),
      ),
    );
  }
}
