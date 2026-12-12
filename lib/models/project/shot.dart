import 'package:flutter/foundation.dart';

import 'camera_point.dart';
import '../scene_state.dart';
import '../animation/keyframe.dart';

/// Тип шота.
enum ShotType {
  wide, // Общий план
  medium, // Средний план
  closeUp, // Крупный план
  insert, // Вставка
  cutaway, // Отрезок
  establishing, // Установочный
}

extension ShotTypeLabel on ShotType {
  String get labelRu => switch (this) {
        ShotType.wide => 'Общий',
        ShotType.medium => 'Средний',
        ShotType.closeUp => 'Крупный',
        ShotType.insert => 'Вставка',
        ShotType.cutaway => 'Отрезок',
        ShotType.establishing => 'Установочный',
      };
}

/// Шот — одна съёмочная единица.
///
/// Реализует требования 35.1–35.6, 36.1–36.2.
@immutable
class Shot {
  final String id;
  final String number; // Номер шота (например "1A", "2B")
  final String description;
  final double durationSeconds;
  final ShotType type;
  final SceneState sceneState;
  final SceneAnimation animation;

  /// Начало кадра на таймлайне мизансцены, секунды (Шаг 2). Старые файлы: 0.
  final double miseStart;

  /// Формат кадра: '16:9' (по умолчанию), '4:3', '2.39:1', '1:1', '9:16'.
  final String format;

  /// Точки камеры на таймлайне мизансцены (Шаг 4). Пусто — камера из sceneState.
  final List<CameraPoint> cameraPoints;

  const Shot({
    required this.id,
    required this.number,
    this.description = '',
    this.durationSeconds = 5.0,
    this.type = ShotType.medium,
    required this.sceneState,
    this.animation = const SceneAnimation(),
    this.miseStart = 0,
    this.format = '16:9',
    this.cameraPoints = const [],
  });

  Shot copyWith({
    String? id,
    String? number,
    String? description,
    double? durationSeconds,
    ShotType? type,
    SceneState? sceneState,
    SceneAnimation? animation,
    double? miseStart,
    String? format,
    List<CameraPoint>? cameraPoints,
  }) =>
      Shot(
        id: id ?? this.id,
        number: number ?? this.number,
        description: description ?? this.description,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        type: type ?? this.type,
        sceneState: sceneState ?? this.sceneState,
        animation: animation ?? this.animation,
        miseStart: miseStart ?? this.miseStart,
        format: format ?? this.format,
        cameraPoints: cameraPoints ?? this.cameraPoints,
      );

  factory Shot.fromJson(Map<String, dynamic> json) => Shot(
        id: json['id'] as String,
        number: json['number'] as String,
        description: json['description'] as String? ?? '',
        durationSeconds: (json['durationSeconds'] as num? ?? 5.0).toDouble(),
        type: ShotType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => ShotType.medium,
        ),
        sceneState:
            SceneState.fromJson(json['sceneState'] as Map<String, dynamic>),
        animation: json['animation'] != null
            ? SceneAnimation.fromJson(json['animation'] as Map<String, dynamic>)
            : const SceneAnimation(),
        miseStart: (json['miseStart'] as num? ?? 0).toDouble(),
        format: json['format'] as String? ?? '16:9',
        cameraPoints: ((json['cameraPoints'] as List?) ?? [])
            .map((e) => CameraPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'description': description,
        'durationSeconds': durationSeconds,
        'type': type.name,
        'sceneState': sceneState.toJson(),
        'animation': animation.toJson(),
        if (miseStart != 0) 'miseStart': miseStart,
        if (format != '16:9') 'format': format,
        if (cameraPoints.isNotEmpty)
          'cameraPoints': cameraPoints.map((e) => e.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) => other is Shot && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Shot($number, $type)';
}

/// Сцена — группа шотов.
///
/// Реализует требования 33.1–33.5.
@immutable
class SceneItem {
  final String id;
  final String name;
  final String description;
  final List<Shot> shots;

  const SceneItem({
    required this.id,
    required this.name,
    this.description = '',
    this.shots = const [],
  });

  SceneItem copyWith({
    String? id,
    String? name,
    String? description,
    List<Shot>? shots,
  }) =>
      SceneItem(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        shots: shots ?? this.shots,
      );

  SceneItem addShot(Shot shot) => copyWith(shots: [...shots, shot]);

  SceneItem removeShotAt(int index) {
    final list = [...shots]..removeAt(index);
    return copyWith(shots: list);
  }

  SceneItem updateShotAt(int index, Shot shot) {
    final list = [...shots]..[index] = shot;
    return copyWith(shots: list);
  }

  factory SceneItem.fromJson(Map<String, dynamic> json) => SceneItem(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        shots: (json['shots'] as List<dynamic>)
            .map((e) => Shot.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'shots': shots.map((s) => s.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) => other is SceneItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
