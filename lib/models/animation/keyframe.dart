import 'package:flutter/foundation.dart';

/// Тип интерполяции между ключевыми кадрами.
enum InterpolationType {
  linear, // Линейная
  easeIn, // Плавный вход
  easeOut, // Плавный выход
  easeInOut, // Плавный вход и выход
  step, // Ступенчатая (без интерполяции)
}

/// Ключевой кадр анимации.
///
/// Хранит время и значение анимируемого свойства.
/// Реализует требования 20.1–20.4.
@immutable
class Keyframe {
  /// Время в секундах
  final double time;

  /// Значение свойства (double для числовых свойств)
  final double value;

  /// Тип интерполяции до следующего кадра
  final InterpolationType interpolation;

  const Keyframe({
    required this.time,
    required this.value,
    this.interpolation = InterpolationType.linear,
  });

  Keyframe copyWith({
    double? time,
    double? value,
    InterpolationType? interpolation,
  }) =>
      Keyframe(
        time: time ?? this.time,
        value: value ?? this.value,
        interpolation: interpolation ?? this.interpolation,
      );

  factory Keyframe.fromJson(Map<String, dynamic> json) => Keyframe(
        time: (json['time'] as num).toDouble(),
        value: (json['value'] as num).toDouble(),
        interpolation: InterpolationType.values.firstWhere(
          (e) => e.name == json['interpolation'],
          orElse: () => InterpolationType.linear,
        ),
      );

  Map<String, dynamic> toJson() => {
        'time': time,
        'value': value,
        'interpolation': interpolation.name,
      };

  @override
  bool operator ==(Object other) =>
      other is Keyframe && other.time == time && other.value == value;

  @override
  int get hashCode => Object.hash(time, value);
}

/// Анимационный трек — набор ключевых кадров для одного свойства объекта.
///
/// Реализует требования 21.1–21.4.
@immutable
class AnimationTrack {
  /// ID объекта (fixture, actor, camera и т.д.)
  final String objectId;

  /// Имя свойства (например 'power', 'rotation', 'position.x')
  final String property;

  /// Ключевые кадры, отсортированные по времени
  final List<Keyframe> keyframes;

  const AnimationTrack({
    required this.objectId,
    required this.property,
    this.keyframes = const [],
  });

  AnimationTrack copyWith({
    String? objectId,
    String? property,
    List<Keyframe>? keyframes,
  }) =>
      AnimationTrack(
        objectId: objectId ?? this.objectId,
        property: property ?? this.property,
        keyframes: keyframes ?? this.keyframes,
      );

  /// Добавить ключевой кадр (сохраняет сортировку по времени).
  AnimationTrack addKeyframe(Keyframe kf) {
    final list = [...keyframes, kf]..sort((a, b) => a.time.compareTo(b.time));
    return copyWith(keyframes: list);
  }

  /// Удалить ключевой кадр по индексу.
  AnimationTrack removeKeyframeAt(int index) {
    final list = [...keyframes]..removeAt(index);
    return copyWith(keyframes: list);
  }

  factory AnimationTrack.fromJson(Map<String, dynamic> json) => AnimationTrack(
        objectId: json['objectId'] as String,
        property: json['property'] as String,
        keyframes: (json['keyframes'] as List<dynamic>)
            .map((e) => Keyframe.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'objectId': objectId,
        'property': property,
        'keyframes': keyframes.map((k) => k.toJson()).toList(),
      };
}

/// Анимация сцены — набор треков.
///
/// Реализует требования 22.1–22.5.
@immutable
class SceneAnimation {
  /// Общая длительность анимации в секундах
  final double duration;

  /// Частота кадров
  final double fps;

  /// Треки анимации
  final List<AnimationTrack> tracks;

  const SceneAnimation({
    this.duration = 10.0,
    this.fps = 24.0,
    this.tracks = const [],
  });

  SceneAnimation copyWith({
    double? duration,
    double? fps,
    List<AnimationTrack>? tracks,
  }) =>
      SceneAnimation(
        duration: duration ?? this.duration,
        fps: fps ?? this.fps,
        tracks: tracks ?? this.tracks,
      );

  SceneAnimation addTrack(AnimationTrack track) =>
      copyWith(tracks: [...tracks, track]);

  SceneAnimation removeTrackAt(int index) {
    final list = [...tracks]..removeAt(index);
    return copyWith(tracks: list);
  }

  factory SceneAnimation.fromJson(Map<String, dynamic> json) => SceneAnimation(
        duration: (json['duration'] as num).toDouble(),
        fps: (json['fps'] as num? ?? 24.0).toDouble(),
        tracks: (json['tracks'] as List<dynamic>)
            .map((e) => AnimationTrack.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'duration': duration,
        'fps': fps,
        'tracks': tracks.map((t) => t.toJson()).toList(),
      };
}
