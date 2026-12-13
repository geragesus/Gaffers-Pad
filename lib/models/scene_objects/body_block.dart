import 'actor_pose.dart';

/// Ключ позы внутри блока анимации части тела (локальное время блока).
class BodyPoseKey {
  final double time;
  final ActorPose pose;

  const BodyPoseKey({required this.time, this.pose = ActorPose.neutral});

  BodyPoseKey copyWithPose(ActorPose newPose) =>
      BodyPoseKey(time: time, pose: newPose);

  Map<String, dynamic> toJson() => {
        'time': time,
        if (!pose.isNeutral) 'pose': pose.toJson(),
      };

  factory BodyPoseKey.fromJson(Map<String, dynamic> json) => BodyPoseKey(
        time: (json['time'] as num? ?? 0).toDouble(),
        pose: json['pose'] == null
            ? ActorPose.neutral
            : ActorPose.fromJson(json['pose'] as Map<String, dynamic>),
      );
}

/// Блок анимации части тела актёра (R6): подблок «Руки»/«Ноги»/«Голова и торс»
/// на дорожке актёра, поверх базовой ходьбы, с плавными входами/выходами.
class BodyBlock {
  final String id;
  final String actorId;
  final String group; // arms | legs | head
  final double start;
  final double duration;
  final double fadeSeconds;
  final List<BodyPoseKey> keys;

  const BodyBlock({
    required this.id,
    required this.actorId,
    required this.group,
    required this.start,
    required this.duration,
    this.fadeSeconds = 0.3,
    this.keys = const [],
  });

  BodyBlock copyWith({
    double? start,
    double? duration,
    double? fadeSeconds,
    List<BodyPoseKey>? keys,
  }) =>
      BodyBlock(
        id: id,
        actorId: actorId,
        group: group,
        start: start ?? this.start,
        duration: duration ?? this.duration,
        fadeSeconds: fadeSeconds ?? this.fadeSeconds,
        keys: keys ?? this.keys,
      );

  /// Вес блендинга в момент [t]: трапеция с входами/выходами по краям блока.
  double weightAt(double t) {
    if (t < start || t >= start + duration) return 0;
    final fade = fadeSeconds.clamp(0.0, duration / 2);
    final into = t - start;
    final outOf = start + duration - t;
    if (fade <= 0) return 1;
    final wIn = (into / fade).clamp(0.0, 1.0);
    final wOut = (outOf / fade).clamp(0.0, 1.0);
    return wIn < wOut ? wIn : wOut;
  }

  /// Поза блока в локальном времени [tLocal]: интерполяция ключей.
  ActorPose poseAt(double tLocal) {
    if (keys.isEmpty) return ActorPose.neutral;
    final sorted = [...keys]..sort((a, b) => a.time.compareTo(b.time));
    if (tLocal <= sorted.first.time) return sorted.first.pose;
    if (tLocal >= sorted.last.time) return sorted.last.pose;
    for (var i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (tLocal >= a.time && tLocal <= b.time) {
        final span = b.time - a.time;
        final k = span <= 0 ? 1.0 : ((tLocal - a.time) / span).clamp(0.0, 1.0);
        return a.pose.lerpTo(b.pose, k);
      }
    }
    return sorted.last.pose;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'actorId': actorId,
        'group': group,
        'start': start,
        'duration': duration,
        if (fadeSeconds != 0.3) 'fade': fadeSeconds,
        'keys': keys.map((e) => e.toJson()).toList(),
      };

  factory BodyBlock.fromJson(Map<String, dynamic> json) => BodyBlock(
        id: json['id'] as String,
        actorId: json['actorId'] as String,
        group: json['group'] as String? ?? 'arms',
        start: (json['start'] as num? ?? 0).toDouble(),
        duration: (json['duration'] as num? ?? 3).toDouble(),
        fadeSeconds: (json['fade'] as num? ?? 0.3).toDouble(),
        keys: ((json['keys'] as List?) ?? [])
            .map((e) => BodyPoseKey.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  @override
  bool operator ==(Object other) =>
      other is BodyBlock &&
      id == other.id &&
      actorId == other.actorId &&
      group == other.group &&
      start == other.start &&
      duration == other.duration &&
      fadeSeconds == other.fadeSeconds &&
      keys.length == other.keys.length;

  @override
  int get hashCode => Object.hash(id, actorId, group, start, duration, fadeSeconds);
}
