/// Local stub implementation of [CloudSyncManager].
///
/// Provides a fully functional in-process simulation of cloud sync so that:
/// - The app compiles and runs on Windows without Firebase.
/// - All [CloudSyncManager] contracts are exercised and testable.
/// - The UI can be built against real providers.
///
/// The stub:
/// - Auto-generates a session user ID on [signIn].
/// - Keeps a per-project in-memory "remote" store.
/// - Emits [ProjectUpdate]s on the local stream when [syncProject] is called.
/// - Implements last-write-wins conflict resolution (Req 48.4).
/// - Maintains in-memory user presence records (Req 48.5).
/// - Queues uploads when [isOffline] is true; flushes on [flushOfflineQueue]
///   (Req 48.6).
///
/// Requirements: 48.1–48.6
library stub_cloud_sync_manager;

import 'dart:async';

import 'package:uuid/uuid.dart';

import 'cloud_sync_manager.dart';

/// In-memory stub implementation of [CloudSyncManager].
///
/// Thread-safety: all mutations run on the Flutter UI thread (Dart single
/// event loop), so no explicit locking is needed.
class StubCloudSyncManager implements CloudSyncManager {
  // ── Internal state ─────────────────────────────────────────────────────────

  static const _uuid = Uuid();

  String? _userId;

  /// Per-project change-stream controllers.
  final Map<String, StreamController<ProjectUpdate>> _changeControllers = {};

  /// Latest known remote snapshot per project.
  final Map<String, ProjectUpdate> _remoteSnapshots = {};

  /// Per-project presence stream controllers.
  final Map<String, StreamController<List<UserPresence>>> _presenceControllers =
      {};

  /// Per-project presence records, keyed by userId.
  final Map<String, Map<String, UserPresence>> _presenceRecords = {};

  /// Offline queue (Req 48.6).
  final List<OfflineQueueItem> _queue = [];

  /// Conflict notification stream.
  final StreamController<ConflictNotification> _conflictController =
      StreamController<ConflictNotification>.broadcast();

  /// Status stream.
  final StreamController<SyncStatus> _statusController =
      StreamController<SyncStatus>.broadcast();

  SyncStatus _status = SyncStatus.disconnected;
  bool _isOffline = false;

  // ── CloudSyncManager: Auth / session ───────────────────────────────────────

  @override
  String? get currentUserId => _userId;

  /// Sign in with a generated anonymous user ID.
  ///
  /// Requirement 48.1 — authentication.
  @override
  Future<String> signIn() async {
    _userId ??= 'stub-user-${_uuid.v4().substring(0, 8)}';
    _setStatus(SyncStatus.synced);
    return _userId!;
  }

  @override
  Future<void> signOut() async {
    _userId = null;
    _setStatus(SyncStatus.disconnected);
  }

  // ── CloudSyncManager: Project sync ─────────────────────────────────────────

  /// Upload the latest project state.
  ///
  /// If [isOffline], the update is added to the offline queue instead of
  /// being applied immediately.
  ///
  /// Requirement 48.2 — upload project changes.
  @override
  Future<void> syncProject(
    Map<String, dynamic> projectJson,
    String projectId,
  ) async {
    final update = ProjectUpdate(
      projectId: projectId,
      authorId: _userId ?? 'anonymous',
      timestamp: DateTime.now(),
      payload: Map<String, dynamic>.from(projectJson),
    );

    if (_isOffline) {
      _enqueueOffline(update);
      return;
    }

    await _applyUpdate(update);
  }

  /// Stream of remote project changes.
  ///
  /// Requirement 48.3 — listen for remote changes via streams.
  @override
  Stream<ProjectUpdate> listenToChanges(String projectId) {
    return _changeControllerFor(projectId).stream;
  }

  // ── CloudSyncManager: Conflict resolution ──────────────────────────────────

  /// Resolve a conflict using last-write-wins.
  ///
  /// Emits a [ConflictNotification] so the UI can show a snackbar.
  ///
  /// Requirement 48.4.
  @override
  Future<ProjectUpdate> resolveConflict(
    ProjectUpdate local,
    ProjectUpdate remote,
  ) async {
    final conflict = SyncConflict(local: local, remote: remote);
    final winner = conflict.winner;
    final loser = conflict.remoteIsNewer ? local : remote;

    final notification = ConflictNotification(
      conflict: conflict,
      message: 'Конфликт синхронизации: версия от '
          '${_formatTime(winner.timestamp)} (автор ${winner.authorId}) '
          'победила над версией от ${_formatTime(loser.timestamp)}.',
    );

    _conflictController.add(notification);
    _setStatus(SyncStatus.conflictResolved);

    // Apply the winning update to the remote snapshot.
    _remoteSnapshots[winner.projectId] = winner;
    _emitUpdate(winner);

    return winner;
  }

  @override
  Stream<ConflictNotification> get conflictNotifications =>
      _conflictController.stream;

  // ── CloudSyncManager: User presence ────────────────────────────────────────

  /// Set the local user's presence for [projectId].
  ///
  /// Requirement 48.5.
  @override
  void setUserPresence(String projectId, {required bool active}) {
    final uid = _userId ?? 'anonymous';
    final records = _presenceRecords.putIfAbsent(projectId, () => {});

    final existing = records[uid];
    final updated = existing != null
        ? (active ? existing.heartbeat() : existing.goOffline())
        : UserPresence(
            userId: uid,
            displayName: uid,
            projectId: projectId,
            isActive: active,
            lastSeen: DateTime.now(),
          );

    records[uid] = updated;
    _emitPresence(projectId);
  }

  /// Watch presence records for [projectId].
  ///
  /// Requirement 48.5.
  @override
  Stream<List<UserPresence>> watchPresence(String projectId) {
    return _presenceControllerFor(projectId).stream;
  }

  // ── CloudSyncManager: Offline queue ────────────────────────────────────────

  @override
  List<OfflineQueueItem> get offlineQueue => List.unmodifiable(_queue);

  @override
  bool get isOffline => _isOffline;

  /// Simulate going offline / online (useful for testing or manual toggling).
  void setOffline(bool offline) {
    _isOffline = offline;
    _setStatus(offline ? SyncStatus.offline : SyncStatus.synced);
  }

  /// Flush queued updates now that connectivity is restored.
  ///
  /// Requirement 48.6 — auto-sync when connection restored.
  @override
  Future<void> flushOfflineQueue() async {
    if (_isOffline) return; // Still offline — nothing to flush.

    final items = List<OfflineQueueItem>.from(_queue);
    _queue.clear();

    for (final item in items) {
      try {
        await _applyUpdate(item.update);
      } catch (_) {
        // Re-queue with incremented attempts on failure.
        _queue.add(item.retry());
      }
    }

    if (_queue.isEmpty) {
      _setStatus(SyncStatus.synced);
    }
  }

  // ── CloudSyncManager: Status ───────────────────────────────────────────────

  @override
  Stream<SyncStatus> get statusStream => _statusController.stream;

  @override
  SyncStatus get status => _status;

  // ── CloudSyncManager: Lifecycle ────────────────────────────────────────────

  @override
  void dispose() {
    for (final ctrl in _changeControllers.values) {
      ctrl.close();
    }
    for (final ctrl in _presenceControllers.values) {
      ctrl.close();
    }
    _conflictController.close();
    _statusController.close();
    _changeControllers.clear();
    _presenceControllers.clear();
    _presenceRecords.clear();
    _queue.clear();
  }

  // ── Private helpers ────────────────────────────────────────────────────────

  /// Apply an update: check for conflict, store, and broadcast.
  Future<void> _applyUpdate(ProjectUpdate incoming) async {
    _setStatus(SyncStatus.syncing);

    final existing = _remoteSnapshots[incoming.projectId];

    if (existing != null && existing.authorId != incoming.authorId) {
      // Potential conflict: different author, check timestamps.
      final conflict = SyncConflict(local: incoming, remote: existing);
      if (conflict.winner != incoming) {
        // Remote wins — resolve and stop (no further broadcast of incoming).
        await resolveConflict(incoming, existing);
        _setStatus(SyncStatus.synced);
        return;
      }
    }

    _remoteSnapshots[incoming.projectId] = incoming;
    _emitUpdate(incoming);
    _setStatus(SyncStatus.synced);
  }

  void _enqueueOffline(ProjectUpdate update) {
    final item = OfflineQueueItem(
      id: _uuid.v4(),
      update: update,
      queuedAt: DateTime.now(),
    );
    _queue.add(item);
    _setStatus(SyncStatus.offline);
  }

  StreamController<ProjectUpdate> _changeControllerFor(String projectId) {
    return _changeControllers.putIfAbsent(
      projectId,
      () => StreamController<ProjectUpdate>.broadcast(),
    );
  }

  StreamController<List<UserPresence>> _presenceControllerFor(
      String projectId) {
    return _presenceControllers.putIfAbsent(
      projectId,
      () => StreamController<List<UserPresence>>.broadcast(),
    );
  }

  void _emitUpdate(ProjectUpdate update) {
    // ignore: close_sinks
    final ctrl = _changeControllers[update.projectId];
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.add(update);
    }
    // ctrl is a broadcast StreamController managed by this class; closed in dispose().
  }

  void _emitPresence(String projectId) {
    // ignore: close_sinks
    final ctrl = _presenceControllers[projectId];
    if (ctrl != null && !ctrl.isClosed) {
      final records = _presenceRecords[projectId]?.values.toList() ?? [];
      ctrl.add(records);
    }
    // ctrl is a broadcast StreamController managed by this class; closed in dispose().
  }

  void _setStatus(SyncStatus newStatus) {
    if (_status == newStatus) return;
    _status = newStatus;
    if (!_statusController.isClosed) {
      _statusController.add(_status);
    }
  }

  static String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}:'
      '${dt.second.toString().padLeft(2, '0')}';
}
