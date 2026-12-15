import 'package:flutter/foundation.dart';

import 'camera_point.dart';
import 'light_key.dart';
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

/// Соотношение сторон формата кадра: '16:9', '2.39:1', 'custom:2.0' и т.п.
double shotAspectFromFormat(String format) {
  final t = format.trim();
  if (t.startsWith('custom:')) {
    final v = double.tryParse(t.substring(7));
    return (v != null && v > 0) ? v : 16 / 9;
  }
  final parts = t.split(':');
  if (parts.length == 2) {
    final a = double.tryParse(parts[0]);
    final b = double.tryParse(parts[1]);
    if (a != null && b != null && b > 0) return a / b;
  }
  final single = double.tryParse(t);
  return (single != null && single > 0) ? single : 16 / 9;
}

/// Кадр, накрывающий глобальное время [t] (начало включительно, конец — нет).
Shot? shotAtGlobalTime(List<Shot> shots, double t) {
  for (final s in shots) {
    if (t >= s.miseStart && t < s.miseStart + s.durationSeconds) return s;
  }
  return null;
}

/// Способ съёмки кадра (Шаг 5).
const String shotSupportTripod = 'tripod';
const String shotSupportHandheld = 'handheld';
const String shotSupportStabilizer = 'stabilizer';
const String shotSupportSlider = 'slider';
const String shotSupportDolly = 'dolly';
const String shotSupportCrane = 'crane';

String shotSupportLabel(String support) => switch (support) {
      shotSupportTripod => 'Штатив',
      shotSupportStabilizer => 'Стабилизатор',
      shotSupportSlider => 'Слайдер',
      shotSupportDolly => 'Тележка',
      shotSupportCrane => 'Кран',
      _ => 'С рук',
    };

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

  /// Алиас начала кадра на общем таймлайне (R1: кадр = композиция).
  double get start => miseStart;

  /// Алиас длительности кадра (R1).
  double get duration => durationSeconds;

  /// Формат кадра: '16:9' (по умолчанию), '4:3', '2.39:1', '1:1', '9:16'.
  final String format;

  /// Точки камеры на таймлайне мизансцены (Шаг 4). Пусто — камера из sceneState.
  final List<CameraPoint> cameraPoints;

  /// Способ съёмки (Шаг 5): tripod/handheld/stabilizer/slider/dolly/crane.
  final String support;

  /// Ограниченная длина слайдера, метры.
  final double sliderLength;

  /// Максимальная высота крана, метры.
  final double craneMaxHeight;

  /// Ключи анимации света в локальном времени кадра (R8). Старые файлы — пусто.
  final List<LightKey> lightKeys;

  /// Блоки сценария, из которых собран кадр (Фаза 2, шаг 2.6).
  /// Старые файлы — пусто. Используется для защиты от дублей сборки.
  final List<String> linkedBlockIds;

  /// Дельта света кадра относительно базовой схемы локации (Фаза 4, шаг 12):
  /// `{added:[fixtureJson], changed:[{id,fields}], removedIds:[...]}`.
  /// Пустая карта — кадр использует базу как есть. Старые файлы — пусто.
  final Map<String, dynamic> lightingOverride;

  /// Карточки, нужные кадру (Фаза B аниматика): персонажи/локации/реквизит
  /// по id из ProjectStructure.*Cards. Старые файлы — пусто.
  final List<String> cardIds;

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
    this.support = shotSupportHandheld,
    this.sliderLength = 3,
    this.craneMaxHeight = 8,
    this.lightKeys = const [],
    this.linkedBlockIds = const [],
    this.lightingOverride = const {},
    this.cardIds = const [],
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
    String? support,
    double? sliderLength,
    double? craneMaxHeight,
    List<LightKey>? lightKeys,
    List<String>? linkedBlockIds,
    Map<String, dynamic>? lightingOverride,
    List<String>? cardIds,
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
        support: support ?? this.support,
        sliderLength: sliderLength ?? this.sliderLength,
        craneMaxHeight: craneMaxHeight ?? this.craneMaxHeight,
        lightKeys: lightKeys ?? this.lightKeys,
        linkedBlockIds: linkedBlockIds ?? this.linkedBlockIds,
        lightingOverride: lightingOverride ?? this.lightingOverride,
        cardIds: cardIds ?? this.cardIds,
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
        support: switch (json['support'] as String?) {
          shotSupportTripod => shotSupportTripod,
          shotSupportStabilizer => shotSupportStabilizer,
          shotSupportSlider => shotSupportSlider,
          shotSupportDolly => shotSupportDolly,
          shotSupportCrane => shotSupportCrane,
          _ => shotSupportHandheld,
        },
        sliderLength: (json['sliderLength'] as num? ?? 3).toDouble(),
        craneMaxHeight: (json['craneMaxHeight'] as num? ?? 8).toDouble(),
        lightKeys: ((json['lightKeys'] as List?) ?? [])
            .map((e) => LightKey.fromJson(e as Map<String, dynamic>))
            .toList(),
        linkedBlockIds: ((json['linkedBlockIds'] as List?) ?? [])
            .map((e) => e.toString())
            .toList(),
        lightingOverride: (json['lightingOverride'] as Map?)
                ?.cast<String, dynamic>() ??
            const {},
        cardIds: ((json['cardIds'] as List?) ?? [])
            .map((e) => e.toString())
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
        if (support != shotSupportHandheld) 'support': support,
        if (sliderLength != 3) 'sliderLength': sliderLength,
        if (craneMaxHeight != 8) 'craneMaxHeight': craneMaxHeight,
        if (lightKeys.isNotEmpty)
          'lightKeys': lightKeys.map((e) => e.toJson()).toList(),
        if (linkedBlockIds.isNotEmpty) 'linkedBlockIds': linkedBlockIds,
        if (lightingOverride.isNotEmpty) 'lightingOverride': lightingOverride,
        if (cardIds.isNotEmpty) 'cardIds': cardIds,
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

  /// Длительность сцены на общем таймлайне, секунды (R1; по умолчанию 60).
  final double durationSeconds;

  /// Частота кадров сцены (R1; по умолчанию 24).
  final int fps;

  /// Локация сцены (R3): id локации проекта или null — не назначена.
  final String? locationId;

  /// Время суток (R3): day/morning/evening/night.
  final String timeOfDay;

  /// Формат по умолчанию для новых кадров сцены (R3).
  final String defaultFormat;

  const SceneItem({
    required this.id,
    required this.name,
    this.description = '',
    this.shots = const [],
    this.durationSeconds = 60,
    this.fps = 24,
    this.locationId,
    this.timeOfDay = 'day',
    this.defaultFormat = '16:9',
  });

  SceneItem copyWith({
    String? id,
    String? name,
    String? description,
    List<Shot>? shots,
    double? durationSeconds,
    int? fps,
    String? locationId,
    bool clearLocationId = false,
    String? timeOfDay,
    String? defaultFormat,
  }) =>
      SceneItem(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        shots: shots ?? this.shots,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        fps: fps ?? this.fps,
        locationId: clearLocationId ? null : locationId ?? this.locationId,
        timeOfDay: timeOfDay ?? this.timeOfDay,
        defaultFormat: defaultFormat ?? this.defaultFormat,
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
        durationSeconds: (json['durationSeconds'] as num? ?? 60).toDouble(),
        fps: (json['fps'] as num? ?? 24).toInt(),
        locationId: json['locationId'] as String?,
        timeOfDay: json['timeOfDay'] as String? ?? 'day',
        defaultFormat: json['defaultFormat'] as String? ?? '16:9',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'shots': shots.map((s) => s.toJson()).toList(),
        if (durationSeconds != 60) 'durationSeconds': durationSeconds,
        if (fps != 24) 'fps': fps,
        if (locationId != null) 'locationId': locationId,
        if (timeOfDay != 'day') 'timeOfDay': timeOfDay,
        if (defaultFormat != '16:9') 'defaultFormat': defaultFormat,
      };

  @override
  bool operator ==(Object other) => other is SceneItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
