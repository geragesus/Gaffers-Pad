import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../geometry/point3d.dart';
import 'lens.dart';

/// Размер сенсора камеры
enum SensorSize {
  fullFrame, // 36x24 мм
  super35, // 24.89x18.66 мм
  apsc, // 23.6x15.7 мм
  mft, // 17.3x13 мм
}

extension SensorSizeExtension on SensorSize {
  double get widthMm {
    switch (this) {
      case SensorSize.fullFrame:
        return 36.0;
      case SensorSize.super35:
        return 24.89;
      case SensorSize.apsc:
        return 23.6;
      case SensorSize.mft:
        return 17.3;
    }
  }

  double get heightMm {
    switch (this) {
      case SensorSize.fullFrame:
        return 24.0;
      case SensorSize.super35:
        return 18.66;
      case SensorSize.apsc:
        return 15.7;
      case SensorSize.mft:
        return 13.0;
    }
  }

  /// Кружок нерезкости (CoC) в мм
  double get circleOfConfusion {
    switch (this) {
      case SensorSize.fullFrame:
        return 0.029;
      case SensorSize.super35:
        return 0.019;
      case SensorSize.apsc:
        return 0.019;
      case SensorSize.mft:
        return 0.015;
    }
  }

  String get displayName {
    switch (this) {
      case SensorSize.fullFrame:
        return 'Full Frame';
      case SensorSize.super35:
        return 'Super 35';
      case SensorSize.apsc:
        return 'APS-C';
      case SensorSize.mft:
        return 'MFT';
    }
  }
}

/// Камера на сцене (Requirement 6)
@immutable
class Camera {
  final String id;
  final String name;
  final Point3D position;
  final double rotation; // градусы (yaw)
  /// Наклон вниз положительный, градусы (Шаг 3). 0 — горизонтально.
  final double tilt;
  final double focalLength; // мм
  final double aperture; // f-stop
  final int iso;
  final double shutterAngle; // градусы
  final SensorSize sensorSize;
  final String? lensId;

  /// Assigned lens object; takes precedence over manual [focalLength] and
  /// [aperture] settings when present (Requirements 37.2, 37.5).
  final Lens? lens;

  /// ID этажа, к которому принадлежит объект (null = виден на всех этажах)
  final String? floorId;

  /// Stem модели каталога пака, если камера поставлена из каталога.
  final String? catalogStem;

  const Camera({
    required this.id,
    this.name = 'Камера',
    required this.position,
    this.rotation = 0.0,
    this.tilt = 0.0,
    this.focalLength = 50.0,
    this.aperture = 2.8,
    this.iso = 800,
    this.shutterAngle = 180.0,
    this.sensorSize = SensorSize.fullFrame,
    this.lensId,
    this.lens,
    this.floorId,
    this.catalogStem,
  });

  /// Угол обзора (FOV) по горизонтали в градусах
  double get fieldOfView =>
      2 *
      math.atan(sensorSize.widthMm / (2 * effectiveFocalLength)) *
      180 /
      math.pi;

  /// Вертикальный угол обзора, градусы.
  double get verticalFieldOfView =>
      2 *
      math.atan(sensorSize.heightMm / (2 * effectiveFocalLength)) *
      180 /
      math.pi;

  /// Диагональный угол обзора, градусы.
  double get diagonalFieldOfView {
    final d = math.sqrt(sensorSize.widthMm * sensorSize.widthMm +
        sensorSize.heightMm * sensorSize.heightMm);
    return 2 * math.atan(d / (2 * effectiveFocalLength)) * 180 / math.pi;
  }

  /// Effective focal length used for FOV and DoF calculations.
  ///
  /// Returns the assigned [lens] focal length when a lens is present
  /// (Requirement 37.2), otherwise the camera's manual [focalLength].
  double get effectiveFocalLength =>
      lens != null ? lens!.effectiveFocalLength : focalLength;

  /// Effective aperture used for DoF calculations.
  ///
  /// Returns the assigned [lens] maximum aperture (T-stop) when a lens is
  /// present (Requirement 37.5), otherwise the camera's manual [aperture].
  double get effectiveAperture => lens != null ? lens!.maxAperture : aperture;

  Camera copyWith({
    String? id,
    String? name,
    Point3D? position,
    double? rotation,
    double? tilt,
    double? focalLength,
    double? aperture,
    int? iso,
    double? shutterAngle,
    SensorSize? sensorSize,
    String? lensId,
    Lens? lens,
    bool clearLens = false,
    String? floorId,
    String? catalogStem,
    bool clearFloorId = false,
  }) =>
      Camera(
        id: id ?? this.id,
        name: name ?? this.name,
        position: position ?? this.position,
        rotation: rotation ?? this.rotation,
        tilt: tilt ?? this.tilt,
        focalLength: focalLength ?? this.focalLength,
        aperture: aperture ?? this.aperture,
        iso: iso ?? this.iso,
        shutterAngle: shutterAngle ?? this.shutterAngle,
        sensorSize: sensorSize ?? this.sensorSize,
        lensId: lensId ?? this.lensId,
        lens: clearLens ? null : lens ?? this.lens,
        floorId: clearFloorId ? null : floorId ?? this.floorId,
        catalogStem: catalogStem ?? this.catalogStem,
      );

  factory Camera.fromJson(Map<String, dynamic> json) => Camera(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Камера',
        position: Point3D.fromJson(json['position'] as Map<String, dynamic>),
        rotation: (json['rotation'] as num).toDouble(),
        tilt: (json['tilt'] as num? ?? 0).toDouble(),
        focalLength: (json['focalLength'] as num).toDouble(),
        aperture: (json['aperture'] as num).toDouble(),
        iso: json['iso'] as int,
        shutterAngle: (json['shutterAngle'] as num? ?? 180.0).toDouble(),
        sensorSize: SensorSize.values.firstWhere(
          (e) => e.name == json['sensorSize'],
          orElse: () => SensorSize.fullFrame,
        ),
        lensId: json['lensId'] as String?,
        floorId: json['floorId'] as String?,
        catalogStem: json['catalogStem'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'position': position.toJson(),
        'rotation': rotation,
        if (tilt != 0) 'tilt': tilt,
        'focalLength': focalLength,
        'aperture': aperture,
        'iso': iso,
        'shutterAngle': shutterAngle,
        'sensorSize': sensorSize.name,
        'lensId': lensId,
        if (floorId != null) 'floorId': floorId,
        if (catalogStem != null) 'catalogStem': catalogStem,
      };

  @override
  bool operator ==(Object other) => other is Camera && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'Camera($id, ${effectiveFocalLength}мм f/$effectiveAperture)'; // ignore: unnecessary_brace_in_string_interps
}
