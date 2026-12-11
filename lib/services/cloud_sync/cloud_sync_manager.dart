/// Abstract [CloudSyncManager] interface and factory.
///
/// The interface defines the contract for cloud synchronisation regardless of
/// the backing implementation (Firebase Firestore or local stub).
///
/// On Windows, Firebase Firestore's real-time listener support is not yet
/// available via the official FlutterFire plugins, so the default
/// implementation is [StubCloudSyncManager].
///
/// To wire up a real Firebase backend:
/// 1. Add `firebase_core`, `cloud_firestore`, and `firebase_auth` to
///    `pubspec.yaml` once Windows support is stable.
/// 2. Implement [CloudSyncManager] in `firebase_cloud_sync_manager.dart`.
/// 3. Replace the factory call in [CloudSyncManager.create] with the real
///    implementation.
///
/// Requirements: 48.1–48.6
library cloud_sync_manager;

import 'dart:async';

import 'cloud_sync_models.dart';
import 'stub_cloud_sync_manager.dart';

export 'cloud_sync_models.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Abstract interface
// ─────────────────────────────────────────────────────────────────────────────

/// Manages real-time cloud synchronisation for projects.
///
/// Implementations must be safe to use from the Flutter UI thread.
abstract class CloudSyncManager {
  // ── Factory ────────────────────────────────────────────────────────────────

  /// Creates the platform-appropriate implementation.
  ///
  /// On Windows (and any platform where Firebase is not yet available) this
  /// returns a [StubCloudSyncManager].
  factory CloudSyncManager.create() => StubCloudSyncManager();

  // ── Auth / session ─────────────────────────────────────────────────────────

  /// The current authenticated user ID, or `null` if not signed in.
  String? get currentUserId;

  /// Sign in anonymously (or with a stored credential).
  ///
  /// Requirement 48.1 — authentication.
  Future<String> signIn();

  /// Sign out and stop all active listeners.
  Future<void> signOut();

  // ── Project sync ───────────────────────────────────────────────────────────

  /// Upload the latest project state to the cloud.
  ///
  /// If the device is offline the update is queued and will be sent
  /// automatically when connectivity is restored (Requirement 48.6).
  ///
  /// Requirement 48.2 — upload project changes.
  Future<void> syncProject(Map<String, dynamic> projectJson, String projectId);

  /// Returns a [Stream] that emits a [ProjectUpdate] whenever a remote change
  /// arrives for [projectId].
  ///
  /// Requirement 48.3 — listen for remote changes via streams.
  Stream<ProjectUpdate> listenToChanges(String projectId);

  // ── Conflict resolution ────────────────────────────────────────────────────

  /// Resolve a conflict between [local] and [remote] project updates.
  ///
  /// Uses a last-write-wins strategy: the update with the later [timestamp]
  /// wins.  A [ConflictNotification] is emitted on [conflictNotifications] so
  /// the UI can show a snackbar.
  ///
  /// Requirement 48.4 — last-write-wins with conflict notifications.
  Future<ProjectUpdate> resolveConflict(
    ProjectUpdate local,
    ProjectUpdate remote,
  );

  /// Stream of conflict notifications for the UI layer.
  Stream<ConflictNotification> get conflictNotifications;

  // ── User presence ──────────────────────────────────────────────────────────

  /// Broadcast the local user's presence for [projectId].
  ///
  /// Pass [active] = `false` when the user closes the project.
  ///
  /// Requirement 48.5 — show active user presence indicators.
  void setUserPresence(String projectId, {required bool active});

  /// Stream of presence records for collaborators on [projectId].
  Stream<List<UserPresence>> watchPresence(String projectId);

  // ── Offline queue ──────────────────────────────────────────────────────────

  /// Current snapshot of the offline upload queue.
  ///
  /// Requirement 48.6.
  List<OfflineQueueItem> get offlineQueue;

  /// `true` while the device has no network connectivity.
  bool get isOffline;

  /// Force a flush of the offline queue (useful after a connectivity change).
  Future<void> flushOfflineQueue();

  // ── Status ─────────────────────────────────────────────────────────────────

  /// Stream of high-level sync status updates for the UI status bar.
  Stream<SyncStatus> get statusStream;

  /// Current sync status.
  SyncStatus get status;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  /// Release resources and cancel all subscriptions.
  void dispose();
}

// ─────────────────────────────────────────────────────────────────────────────
// Firebase-ready stub (commented-out reference implementation)
// ─────────────────────────────────────────────────────────────────────────────
//
// When FlutterFire adds stable Windows support for cloud_firestore, replace
// [StubCloudSyncManager] with something like the snippet below.
//
// ```dart
// import 'package:firebase_auth/firebase_auth.dart';
// import 'package:cloud_firestore/cloud_firestore.dart';
//
// class FirebaseCloudSyncManager implements CloudSyncManager {
//   final FirebaseFirestore _db = FirebaseFirestore.instance;
//   final FirebaseAuth _auth = FirebaseAuth.instance;
//
//   @override
//   String? get currentUserId => _auth.currentUser?.uid;
//
//   @override
//   Future<String> signIn() async {
//     final cred = await _auth.signInAnonymously();
//     return cred.user!.uid;
//   }
//
//   @override
//   Future<void> syncProject(
//       Map<String, dynamic> projectJson, String projectId) async {
//     await _db.collection('projects').doc(projectId).set({
//       'payload': projectJson,
//       'authorId': currentUserId,
//       'timestamp': FieldValue.serverTimestamp(),
//     }, SetOptions(merge: true));
//   }
//
//   @override
//   Stream<ProjectUpdate> listenToChanges(String projectId) {
//     return _db
//         .collection('projects')
//         .doc(projectId)
//         .snapshots()
//         .where((snap) => snap.data() != null)
//         .map((snap) => ProjectUpdate(
//               projectId: projectId,
//               authorId: snap.data()!['authorId'] as String? ?? 'unknown',
//               timestamp: (snap.data()!['timestamp'] as Timestamp).toDate(),
//               payload: snap.data()!['payload'] as Map<String, dynamic>,
//             ));
//   }
//
//   // ... (presence via _db.collection('presence'), offline queue via
//   //      Firestore's offline persistence, conflict resolution same as stub)
// }
// ```
