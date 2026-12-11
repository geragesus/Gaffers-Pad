import 'package:flutter/foundation.dart';

/// Фотометрические данные осветительного прибора (Requirement 19)
@immutable
class PhotometricData {
  final double lumens;         // световой поток
  final double beamAngle;      // угол пучка (50% интенсивности), градусы
  final double fieldAngle;     // угол поля (10% интенсивности), градусы
  final int colorTemperature;  // цветовая температура, Кельвин
  final double cri;            // индекс цветопередачи, 0-100

  const PhotometricData({
    required this.lumens,
    required this.beamAngle,
    required this.fieldAngle,
    required this.colorTemperature,
    this.cri = 95.0,
  });

  PhotometricData copyWith({
    double? lumens,
    double? beamAngle,
    double? fieldAngle,
    int? colorTemperature,
    double? cri,
  }) =>
      PhotometricData(
        lumens: lumens ?? this.lumens,
        beamAngle: beamAngle ?? this.beamAngle,
        fieldAngle: fieldAngle ?? this.fieldAngle,
        colorTemperature: colorTemperature ?? this.colorTemperature,
        cri: cri ?? this.cri,
      );

  factory PhotometricData.fromJson(Map<String, dynamic> json) =>
      PhotometricData(
        lumens: (json['lumens'] as num).toDouble(),
        beamAngle: (json['beamAngle'] as num).toDouble(),
        fieldAngle: (json['fieldAngle'] as num).toDouble(),
        colorTemperature: json['colorTemperature'] as int,
        cri: (json['cri'] as num? ?? 95.0).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'lumens': lumens,
        'beamAngle': beamAngle,
        'fieldAngle': fieldAngle,
        'colorTemperature': colorTemperature,
        'cri': cri,
      };

  @override
  bool operator ==(Object other) =>
      other is PhotometricData &&
      other.lumens == lumens &&
      other.beamAngle == beamAngle &&
      other.fieldAngle == fieldAngle &&
      other.colorTemperature == colorTemperature &&
      other.cri == cri;

  @override
  int get hashCode =>
      Object.hash(lumens, beamAngle, fieldAngle, colorTemperature, cri);
}
