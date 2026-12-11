/// Riverpod providers for cloud synchronisation.
///
/// Exposes a single [cloudSyncManagerProvider] that the rest of the app can
/// use to sync projects, watch status, and display presence indicators.
///
/// Requirements: 48.1–48.6
library cloud_sync_provider;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/cloud_sync/cloud_sync_manager.dart';
import '../services/scene_controller.dart';
import '../services/shot_controller.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Core manager provider
// ─────────────────────────────────────────────────────────────────────────────

/// Provides the singleton [CloudSyncManager] instance.
///
/// Automatically disposes (and closes all streams) when the provider is
/// removed from the tree.
final cloudSyncManagerProvider = Provider<CloudSyncManager>((ref) {
  final manager = CloudSyncManager.create();
  ref.onDispose(manager.dispose);
  return manager;
});

// ─────────────────────────────────────────────────────────────────────────────
// Status provider
// ─────────────────────────────────────────────────────────────────────────────

/// Streams the current [SyncStatus] for the UI status bar.
final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  final manager = ref.watch(cloudSyncManagerProvider);
  return manager.statusStream;
});

// ─────────────────────────────────────────────────────────────────────────────
// Conflict notifications provider
// ─────────────────────────────────────────────────────────────────────────────

/// Streams [ConflictNotification]s so the UI can show a snackbar.
///
/// Requirement 48.4 — show conflict notifications.
final conflictNotificationProvider =
    StreamProvider<ConflictNotification>((ref) {
  final manager = ref.watch(cloudSyncManagerProvider);
  return manager.conflictNotifications;
});

// ─────────────────────────────────────────────────────────────────────────────
// User presence provider
// ─────────────────────────────────────────────────────────────────────────────

/// Streams the list of active [UserPresence] records for [projectId].
///
/// Requirement 48.5 — show active user presence indicators.
final userPresenceProvider =
    StreamProvider.family<List<UserPresence>, String>((ref, projectId) {
  final manager = ref.watch(cloudSyncManagerProvider);
  return manager.watchPresence(projectId);
});

// ─────────────────────────────────────────────────────────────────────────────
// Offline queue provider
// ─────────────────────────────────────────────────────────────────────────────

/// Provides the current snapshot of the offline queue.
///
/// This is a simple [Provider] (not streamed) — rebuild manually after calling
/// [flushOfflineQueue] if you need live updates.
///
/// Requirement 48.6.
final offlineQueueProvider = Provider<List<OfflineQueueItem>>((ref) {
  final manager = ref.watch(cloudSyncManagerProvider);
  return manager.offlineQueue;
});

// ─────────────────────────────────────────────────────────────────────────────
// CloudSyncController — orchestrates sign-in and project sync
// ─────────────────────────────────────────────────────────────────────────────

/// State emitted by [CloudSyncController].
class CloudSyncState {
  /// Current user ID, or null if not signed in.
  final String? userId;

  /// Whether a sign-in or sync operation is in progress.
  final bool isLoading;

  /// Last error message, if any.
  final String? errorMessage;

  /// Creates a [CloudSyncState].
  const CloudSyncState({
    this.userId,
    this.isLoading = false,
    this.errorMessage,
  });

  /// Returns a copy with updated fields.
  CloudSyncState copyWith({
    String? userId,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) =>
      CloudSyncState(
        userId: userId ?? this.userId,
        isLoading: isLoading ?? this.isLoading,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      );

  /// Whether the user is signed in.
  bool get isSignedIn => userId != null;
}

/// Controller that orchestrates sign-in and project synchronisation.
class CloudSyncController extends StateNotifier<CloudSyncState> {
  final CloudSyncManager _manager;
  final Ref _ref;

  /// Creates a [CloudSyncController].
  CloudSyncController(this._manager, this._ref)
      : super(const CloudSyncState()) {
    // Restore existing session if the manager already has a user.
    if (_manager.currentUserId != null) {
      state = state.copyWith(userId: _manager.currentUserId);
    }
  }

  // ── Auth ────────────────────────────────────────────────────────────────────

  /// Sign in anonymously and update the state.
  ///
  /// Requirement 48.1.
  Future<void> signIn() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final uid = await _manager.signIn();
      state = state.copyWith(userId: uid, isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Ошибка входа: $e',
      );
    }
  }

  /// Sign out and clear the user state.
  Future<void> signOut() async {
    await _manager.signOut();
    state = const CloudSyncState();
  }

  // ── Sync ────────────────────────────────────────────────────────────────────

  /// Sync the current scene (and project structure) to the cloud.
  ///
  /// Reads from [sceneControllerProvider] and [shotControllerProvider].
  ///
  /// Requirement 48.2.
  Future<void> syncCurrentProject(String projectId) async {
    if (!state.isSignedIn) {
      state = state.copyWith(
          errorMessage: 'Войдите, чтобы синхронизировать проект.');
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final sceneState = _ref.read(sceneControllerProvider);
      final shotState = _ref.read(shotControllerProvider);

      final payload = <String, dynamic>{
        'scene': sceneState.toJson(),
        'projectStructure': {
          'scenes': shotState.scenes.map((s) => s.toJson()).toList(),
          'currentSceneId': shotState.currentSceneId,
          'currentShotId': shotState.currentShotId,
        },
        'syncedAt': DateTime.now().toIso8601String(),
      };

      await _manager.syncProject(payload, projectId);
      _manager.setUserPresence(projectId, active: true);
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Ошибка синхронизации: $e',
      );
    }
  }

  // ── Presence ─────────────────────────────────────────────────────────────

  /// Broadcast that the local user has left [projectId].
  ///
  /// Requirement 48.5.
  void leaveProject(String projectId) {
    _manager.setUserPresence(projectId, active: false);
  }

  // ── Offline queue ─────────────────────────────────────────────────────────

  /// Manually trigger a flush of the offline queue.
  ///
  /// Requirement 48.6.
  Future<void> flushOfflineQueue() async {
    await _manager.flushOfflineQueue();
  }
}

/// Provides the [CloudSyncController].
final cloudSyncControllerProvider =
    StateNotifierProvider<CloudSyncController, CloudSyncState>((ref) {
  final manager = ref.watch(cloudSyncManagerProvider);
  return CloudSyncController(manager, ref);
});
