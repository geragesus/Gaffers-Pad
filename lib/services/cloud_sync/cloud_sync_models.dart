/// Cloud synchronization data models.
///
/// Defines the types used by [CloudSyncManager] regardless of backend
/// (Firebase Firestore or local stub).
///
/// Requirements: 48.1–48.6
library cloud_sync_models;

import 'package:flutter/foundation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ProjectUpdate
// ─────────────────────────────────────────────────────────────────────────────

/// A versioned snapshot of a project transmitted during sync.
///
/// Used both for uploads (local → cloud) and downloads (cloud → local).
@immutable
class ProjectUpdate {
  /// The project identifier.
  final String projectId;

  /// The user who authored this update.
  final String authorId;

  /// Wall-clock time when the update was created.
  final DateTime timestamp;

  /// Full serialised project state (JSON-compatible map).
  final Map<String, dynamic> payload;

  /// Creates a [ProjectUpdate].
  const ProjectUpdate({
    required this.projectId,
    required this.authorId,
    required this.timestamp,
    required this.payload,
  });

  /// Deserialise from a JSON map.
  factory ProjectUpdate.fromJson(Map<String, dynamic> json) => ProjectUpdate(
        projectId: json['projectId'] as String,
        authorId: json['authorId'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        payload: json['payload'] as Map<String, dynamic>,
      );

  /// Serialise to a JSON map.
  Map<String, dynamic> toJson() => {
        'projectId': projectId,
        'authorId': authorId,
        'timestamp': timestamp.toIso8601String(),
        'payload': payload,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProjectUpdate &&
          projectId == other.projectId &&
          authorId == other.authorId &&
          timestamp == other.timestamp;

  @override
  int get hashCode => Object.hash(projectId, authorId, timestamp);

  @override
  String toString() =>
      'ProjectUpdate(project=$projectId, author=$authorId, at=$timestamp)';
}

// ─────────────────────────────────────────────────────────────────────────────
// SyncConflict
// ─────────────────────────────────────────────────────────────────────────────

/// Represents a conflict between a local and a remote [ProjectUpdate].
///
/// Used by [CloudSyncManager.resolveConflict] and surfaced in the UI as a
/// notification (Requirement 48.4).
@immutable
class SyncConflict {
  /// The local version of the project.
  final ProjectUpdate local;

  /// The remote version of the project.
  final ProjectUpdate remote;

  /// Creates a [SyncConflict].
  const SyncConflict({required this.local, required this.remote});

  /// Whether the remote update is newer than the local one (last-write-wins).
  bool get remoteIsNewer => remote.timestamp.isAfter(local.timestamp);

  /// The winning update according to the last-write-wins strategy.
  ProjectUpdate get winner => remoteIsNewer ? remote : local;

  @override
  String toString() =>
      'SyncConflict(local=${local.timestamp}, remote=${remote.timestamp}, '
      'winner=${remoteIsNewer ? "remote" : "local"})';
}

// ─────────────────────────────────────────────────────────────────────────────
// UserPresence
// ─────────────────────────────────────────────────────────────────────────────

/// Presence record for a collaborator actively editing a project.
///
/// Requirement 48.5 — show active user presence indicators.
@immutable
class UserPresence {
  /// The user's unique identifier.
  final String userId;

  /// Human-readable display name.
  final String displayName;

  /// The project this user is currently editing.
  final String projectId;

  /// Whether the user is currently active.
  final bool isActive;

  /// Time of the last heartbeat / activity signal.
  final DateTime lastSeen;

  /// Creates a [UserPresence].
  const UserPresence({
    required this.userId,
    required this.displayName,
    required this.projectId,
    required this.isActive,
    required this.lastSeen,
  });

  /// Returns a copy with [isActive] set to false.
  UserPresence goOffline() => UserPresence(
        userId: userId,
        displayName: displayName,
        projectId: projectId,
        isActive: false,
        lastSeen: DateTime.now(),
      );

  /// Returns a copy with updated [lastSeen] and [isActive] == true.
  UserPresence heartbeat() => UserPresence(
        userId: userId,
        displayName: displayName,
        projectId: projectId,
        isActive: true,
        lastSeen: DateTime.now(),
      );

  /// Deserialise from a JSON map.
  factory UserPresence.fromJson(Map<String, dynamic> json) => UserPresence(
        userId: json['userId'] as String,
        displayName: json['displayName'] as String,
        projectId: json['projectId'] as String,
        isActive: json['isActive'] as bool? ?? false,
        lastSeen: DateTime.parse(json['lastSeen'] as String),
      );

  /// Serialise to a JSON map.
  Map<String, dynamic> toJson() => {
        'userId': userId,
        'displayName': displayName,
        'projectId': projectId,
        'isActive': isActive,
        'lastSeen': lastSeen.toIso8601String(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserPresence &&
          userId == other.userId &&
          projectId == other.projectId;

  @override
  int get hashCode => Object.hash(userId, projectId);

  @override
  String toString() =>
      'UserPresence($displayName, project=$projectId, active=$isActive)';
}

// ─────────────────────────────────────────────────────────────────────────────
// OfflineQueueItem
// ─────────────────────────────────────────────────────────────────────────────

/// An item queued for upload while the device is offline.
///
/// Requirement 48.6 — queue changes for later sync.
@immutable
class OfflineQueueItem {
  /// Unique identifier for this queue entry.
  final String id;

  /// The update to be applied once connectivity is restored.
  final ProjectUpdate update;

  /// When the item was added to the queue.
  final DateTime queuedAt;

  /// Number of upload attempts made so far.
  final int attempts;

  /// Creates an [OfflineQueueItem].
  const OfflineQueueItem({
    required this.id,
    required this.update,
    required this.queuedAt,
    this.attempts = 0,
  });

  /// Returns a copy with [attempts] incremented by 1.
  OfflineQueueItem retry() => OfflineQueueItem(
        id: id,
        update: update,
        queuedAt: queuedAt,
        attempts: attempts + 1,
      );

  /// Deserialise from a JSON map.
  factory OfflineQueueItem.fromJson(Map<String, dynamic> json) =>
      OfflineQueueItem(
        id: json['id'] as String,
        update: ProjectUpdate.fromJson(json['update'] as Map<String, dynamic>),
        queuedAt: DateTime.parse(json['queuedAt'] as String),
        attempts: json['attempts'] as int? ?? 0,
      );

  /// Serialise to a JSON map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'update': update.toJson(),
        'queuedAt': queuedAt.toIso8601String(),
        'attempts': attempts,
      };

  @override
  String toString() =>
      'OfflineQueueItem(id=$id, attempts=$attempts, queued=$queuedAt)';
}

// ─────────────────────────────────────────────────────────────────────────────
// SyncStatus
// ─────────────────────────────────────────────────────────────────────────────

/// Overall synchronisation status reported to the UI.
enum SyncStatus {
  /// Not connected; no sync attempted.
  disconnected,

  /// Connected and up-to-date.
  synced,

  /// Currently uploading or downloading changes.
  syncing,

  /// Offline — changes are queued locally.
  offline,

  /// A conflict was detected and resolved.
  conflictResolved,

  /// A sync error occurred.
  error,
}

/// Notification emitted when a conflict has been resolved.
@immutable
class ConflictNotification {
  /// The conflict that was resolved.
  final SyncConflict conflict;

  /// Human-readable message suitable for a snackbar.
  final String message;

  /// Creates a [ConflictNotification].
  const ConflictNotification({required this.conflict, required this.message});

  @override
  String toString() => 'ConflictNotification($message)';
}
