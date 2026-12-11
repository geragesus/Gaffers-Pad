import 'package:flutter/foundation.dart';

/// A professional cinema lens from the lens library.
///
/// Supports both prime lenses (single [focalLength]) and zoom lenses
/// ([focalLengthMin] / [focalLengthMax] range).
///
/// Implements Requirements 37.1, 37.3, 37.4.
@immutable
class Lens {
  /// Unique identifier, e.g. "canon-cne-50mm".
  final String id;

  /// Manufacturer name, e.g. "Canon", "Zeiss", "Cooke", "Sigma".
  final String manufacturer;

  /// Product series, e.g. "CN-E", "CP.3", "S4/i", "Cine".
  final String series;

  /// Human-readable product name.
  final String name;

  /// Focal length in mm for prime lenses; null for zoom lenses.
  final double? focalLength;

  /// Minimum focal length in mm for zoom lenses; null for primes.
  final double? focalLengthMin;

  /// Maximum focal length in mm for zoom lenses; null for primes.
  final double? focalLengthMax;

  /// Maximum aperture expressed as a T-stop value.
  final double maxAperture;

  /// Minimum aperture expressed as a T-stop value.
  final double minAperture;

  /// Minimum focus distance in metres.
  final double minFocusDistance;

  /// Sensor format coverage, e.g. "Full Frame", "Super 35".
  final String formatCoverage;

  /// Weight in kilograms.
  final double weight;

  /// Human-readable description.
  final String description;

  /// Creates a [Lens] with the given properties.
  ///
  /// Supply either [focalLength] (prime) or both [focalLengthMin] and
  /// [focalLengthMax] (zoom).
  const Lens({
    required this.id,
    required this.manufacturer,
    required this.series,
    required this.name,
    this.focalLength,
    this.focalLengthMin,
    this.focalLengthMax,
    required this.maxAperture,
    required this.minAperture,
    required this.minFocusDistance,
    required this.formatCoverage,
    required this.weight,
    required this.description,
  }) : assert(
          focalLength != null ||
              (focalLengthMin != null && focalLengthMax != null),
          'Provide focalLength for primes or focalLengthMin/focalLengthMax for zooms',
        );

  /// Returns `true` when this is a zoom lens (has a focal length range).
  bool get isZoom => focalLengthMin != null && focalLengthMax != null;

  /// The effective focal length for FOV calculations.
  ///
  /// For primes this is [focalLength].
  /// For zooms this is the harmonic mean of [focalLengthMin] and
  /// [focalLengthMax], which gives a representative mid-range focal length.
  double get effectiveFocalLength {
    if (!isZoom) return focalLength!;
    return 2 *
        focalLengthMin! *
        focalLengthMax! /
        (focalLengthMin! + focalLengthMax!);
  }

  /// Deserialises a [Lens] from a JSON map.
  factory Lens.fromJson(Map<String, dynamic> json) {
    return Lens(
      id: json['id'] as String,
      manufacturer: json['manufacturer'] as String,
      series: json['series'] as String,
      name: json['name'] as String,
      focalLength: (json['focalLength'] as num?)?.toDouble(),
      focalLengthMin: (json['focalLengthMin'] as num?)?.toDouble(),
      focalLengthMax: (json['focalLengthMax'] as num?)?.toDouble(),
      maxAperture: (json['maxAperture'] as num).toDouble(),
      minAperture: (json['minAperture'] as num).toDouble(),
      minFocusDistance: (json['minFocusDistance'] as num).toDouble(),
      formatCoverage: json['formatCoverage'] as String,
      weight: (json['weight'] as num).toDouble(),
      description: json['description'] as String? ?? '',
    );
  }

  /// Serialises this instance to a JSON-compatible map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'manufacturer': manufacturer,
        'series': series,
        'name': name,
        if (focalLength != null) 'focalLength': focalLength,
        if (focalLengthMin != null) 'focalLengthMin': focalLengthMin,
        if (focalLengthMax != null) 'focalLengthMax': focalLengthMax,
        'maxAperture': maxAperture,
        'minAperture': minAperture,
        'minFocusDistance': minFocusDistance,
        'formatCoverage': formatCoverage,
        'weight': weight,
        'description': description,
      };

  /// Returns a copy with the given fields replaced.
  Lens copyWith({
    String? id,
    String? manufacturer,
    String? series,
    String? name,
    double? focalLength,
    double? focalLengthMin,
    double? focalLengthMax,
    double? maxAperture,
    double? minAperture,
    double? minFocusDistance,
    String? formatCoverage,
    double? weight,
    String? description,
  }) =>
      Lens(
        id: id ?? this.id,
        manufacturer: manufacturer ?? this.manufacturer,
        series: series ?? this.series,
        name: name ?? this.name,
        focalLength: focalLength ?? this.focalLength,
        focalLengthMin: focalLengthMin ?? this.focalLengthMin,
        focalLengthMax: focalLengthMax ?? this.focalLengthMax,
        maxAperture: maxAperture ?? this.maxAperture,
        minAperture: minAperture ?? this.minAperture,
        minFocusDistance: minFocusDistance ?? this.minFocusDistance,
        formatCoverage: formatCoverage ?? this.formatCoverage,
        weight: weight ?? this.weight,
        description: description ?? this.description,
      );

  @override
  bool operator ==(Object other) => other is Lens && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    if (isZoom) {
      return 'Lens($id, $manufacturer $name $focalLengthMin-${focalLengthMax}mm T$maxAperture)';
    }
    return 'Lens($id, $manufacturer $name ${focalLength}mm T$maxAperture)';
  }
}
