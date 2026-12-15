import 'package:flutter/foundation.dart';
import '../geometry/point3d.dart';
import 'photometric_data.dart';

/// Осветительный прибор (Requirement 7)
@immutable
class Fixture {
  final String id;
  final String model;
  final String manufacturer;
  final Point3D position;
  final double rotation; // горизонтальный поворот, градусы
  final double tilt; // вертикальный наклон, градусы
  final double power; // 0.0 - 1.0 (100%)
  final String? gelId; // ID геля из библиотеки
  final PhotometricData photometricData;
  final String? standId; // ID стойки, к которой прикреплён прибор
  final int? dmxUniverse;
  final int? dmxAddress;

  // ── Свойства движущегося прибора (Req 68.2) ──────────────────────────────

  /// Горизонтальный поворот головы (pan) в градусах (0–540).
  final double? pan;
  /// Разрешён ли этому прибору отбрасывать тени в 3D (приоритет выбора,
  /// лимит — в 3D-вьювере). По умолчанию true; старые файлы — true.
  final bool castShadow;

  /// Вертикальный наклон головы (tilt) в градусах.
  final double? headTilt;

  /// Угол зума в градусах (только для зум-приборов).
  final double? zoomAngle;

  /// Активный гобо (индекс или null если нет).
  final String? activeGobo;

  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;

  /// Stem модели каталога пака (assets/catalog/<stem>.json), если прибор
  /// поставлен из каталога; null — обычный прибор библиотеки.
  final String? catalogStem;

  /// Параметры рига модели каталога (Фаза C): prop → значение
  /// (см. rigProps манифеста). Пусто — значения по умолчанию манифеста.
  final Map<String, double> rigParams;

  /// Является ли прибор движущимся.
  bool get isMovingLight =>
      pan != null || headTilt != null || zoomAngle != null;

  const Fixture({
    required this.id,
    required this.model,
    this.manufacturer = '',
    required this.position,
    this.rotation = 0.0,
    this.tilt = 0.0,
    this.power = 1.0,
    this.gelId,
    required this.photometricData,
    this.standId,
    this.dmxUniverse,
    this.dmxAddress,
    this.pan,
    this.castShadow = true,
    this.headTilt,
    this.zoomAngle,
    this.activeGobo,
    this.floorId,
    this.catalogStem,
    this.rigParams = const {},
  });

  Fixture copyWith({
    String? id,
    String? model,
    String? manufacturer,
    Point3D? position,
    double? rotation,
    double? tilt,
    double? power,
    String? gelId,
    PhotometricData? photometricData,
    String? standId,
    int? dmxUniverse,
    int? dmxAddress,
    double? pan,
    bool? castShadow,
    double? headTilt,
    double? zoomAngle,
    String? activeGobo,
    String? floorId,
    String? catalogStem,
    Map<String, double>? rigParams,
    bool clearFloorId = false,
    bool clearStandId = false,
    bool clearGelId = false,
    bool clearPan = false,
    bool clearHeadTilt = false,
    bool clearZoomAngle = false,
    bool clearGobo = false,
  }) =>
      Fixture(
        id: id ?? this.id,
        model: model ?? this.model,
        manufacturer: manufacturer ?? this.manufacturer,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        tilt: tilt ?? this.tilt,
        power: power ?? this.power,
        gelId: clearGelId ? null : gelId ?? this.gelId,
        photometricData: photometricData ?? this.photometricData,
        standId: clearStandId ? null : standId ?? this.standId,
        dmxUniverse: dmxUniverse ?? this.dmxUniverse,
        dmxAddress: dmxAddress ?? this.dmxAddress,
        pan: clearPan ? null : pan ?? this.pan,
        castShadow: castShadow ?? this.castShadow,
        headTilt: clearHeadTilt ? null : headTilt ?? this.headTilt,
        zoomAngle: clearZoomAngle ? null : zoomAngle ?? this.zoomAngle,
        activeGobo: clearGobo ? null : activeGobo ?? this.activeGobo,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        catalogStem: catalogStem ?? this.catalogStem,
        rigParams: rigParams ?? this.rigParams,
      );

  factory Fixture.fromJson(Map<String, dynamic> json) => Fixture(
        id: json['id'] as String,
        model: json['model'] as String,
        manufacturer: json['manufacturer'] as String? ?? '',
        position: Point3D.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num).toDouble(),
        tilt: (json['tilt'] as num? ?? 0.0).toDouble(),
        power: (json['power'] as num).toDouble(),
        gelId: json['gelId'] as String?,
        photometricData: PhotometricData.fromJson(
            json['photometricData'] as Map<String, dynamic>),
        standId: json['standId'] as String?,
        dmxUniverse: json['dmxUniverse'] as int?,
        dmxAddress: json['dmxAddress'] as int?,
        pan: (json['pan'] as num?)?.toDouble(),
        castShadow: json['castShadow'] as bool? ?? true,
        headTilt: (json['headTilt'] as num?)?.toDouble(),
        zoomAngle: (json['zoomAngle'] as num?)?.toDouble(),
        activeGobo: json['activeGobo'] as String?,
        floorId: json['floorId'] as String?,
        catalogStem: json['catalogStem'] as String?,
        rigParams: _rigParamsFromJson(json['rigParams']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'model': model,
        'manufacturer': manufacturer,
        'position': position.toJson(),
        'rotation': rotation,
        'tilt': tilt,
        'power': power,
        'gelId': gelId,
        'photometricData': photometricData.toJson(),
        'standId': standId,
        'dmxUniverse': dmxUniverse,
        'dmxAddress': dmxAddress,
        if (pan != null) 'pan': pan,
        if (!castShadow) 'castShadow': false,
        if (headTilt != null) 'headTilt': headTilt,
        if (zoomAngle != null) 'zoomAngle': zoomAngle,
        if (activeGobo != null) 'activeGobo': activeGobo,
        if (floorId != null) 'floorId': floorId,
        if (catalogStem != null) 'catalogStem': catalogStem,
        if (rigParams.isNotEmpty) 'rigParams': rigParams,
      };

  @override
  bool operator ==(Object other) => other is Fixture && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Fixture($id, $model, ${(power * 100).round()}%)';
}

Map<String, double> _rigParamsFromJson(Object? value) {
  if (value is! Map) return const {};
  final result = <String, double>{};
  value.forEach((k, v) {
    if (v is num) result[k.toString()] = v.toDouble();
  });
  return result;
}
