import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// CIE 1931 chromaticity coordinates (x, y) representing a colour in the
/// CIE xyY colour space.  Both values are in the range [0.0, 1.0].
///
/// Manufacturer spectral data is stored in this form so that it can later be
/// converted to device-specific colour profiles (sRGB, DCI-P3, etc.).
@immutable
class CIECoordinates {
  /// CIE x chromaticity coordinate (0.0 – 1.0).
  final double x;

  /// CIE y chromaticity coordinate (0.0 – 1.0).
  final double y;

  const CIECoordinates({required this.x, required this.y});

  /// Creates a [CIECoordinates] from a JSON map.
  factory CIECoordinates.fromJson(Map<String, dynamic> json) => CIECoordinates(
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
      );

  /// Serialises this instance to a JSON-compatible map.
  Map<String, dynamic> toJson() => {'x': x, 'y': y};

  /// Returns a copy with the given fields replaced.
  CIECoordinates copyWith({double? x, double? y}) =>
      CIECoordinates(x: x ?? this.x, y: y ?? this.y);

  @override
  bool operator ==(Object other) =>
      other is CIECoordinates && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'CIECoordinates(x: $x, y: $y)';
}

/// An optical colour gel used on a lighting fixture.
///
/// Stores manufacturer specifications as required by Requirement 75.1,
/// including CIE 1931 chromaticity coordinates.
@immutable
class Gel {
  /// Unique identifier (e.g. "lee-201").
  final String id;

  /// Manufacturer name (e.g. "Lee", "Rosco").
  final String manufacturer;

  /// Manufacturer product code (e.g. "201", "3114").
  final String productCode;

  /// Human-readable product name.
  final String name;

  /// sRGB display colour approximation.
  final Color color;

  /// CIE 1931 xy chromaticity coordinates – the primary manufacturer spec.
  final CIECoordinates cieColor;

  /// Light transmission factor (0.0 – 1.0).
  final double transmission;

  /// Colour temperature shift in Kelvin (positive = cooler, negative = warmer).
  final int colorTempShift;

  const Gel({
    required this.id,
    required this.manufacturer,
    required this.productCode,
    required this.name,
    required this.color,
    required this.cieColor,
    required this.transmission,
    required this.colorTempShift,
  });

  /// Deserialises a [Gel] from a JSON map.
  factory Gel.fromJson(Map<String, dynamic> json) {
    final hexStr = (json['colorHex'] as String).replaceFirst('#', '');
    final colorValue = int.parse('FF$hexStr', radix: 16);

    final cieJson = json['cieCoordinates'] as Map<String, dynamic>?;
    final cieColor = cieJson != null
        ? CIECoordinates.fromJson(cieJson)
        : _approximateCIEFromHex(hexStr);

    return Gel(
      id: json['id'] as String,
      manufacturer: json['manufacturer'] as String,
      productCode: json['code'] as String,
      name: json['name'] as String,
      color: Color(colorValue),
      cieColor: cieColor,
      transmission: (json['transmission'] as num).toDouble(),
      colorTempShift: (json['colorTemperatureShift'] as num).toInt(),
    );
  }

  /// Serialises this instance to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    final argb = color.toARGB32();
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    final hex =
        '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}'
            .toUpperCase();
    return {
      'id': id,
      'manufacturer': manufacturer,
      'code': productCode,
      'name': name,
      'colorHex': hex,
      'cieCoordinates': cieColor.toJson(),
      'transmission': transmission,
      'colorTemperatureShift': colorTempShift,
    };
  }

  /// Returns a copy with the given fields replaced.
  Gel copyWith({
    String? id,
    String? manufacturer,
    String? productCode,
    String? name,
    Color? color,
    CIECoordinates? cieColor,
    double? transmission,
    int? colorTempShift,
  }) =>
      Gel(
        id: id ?? this.id,
        manufacturer: manufacturer ?? this.manufacturer,
        productCode: productCode ?? this.productCode,
        name: name ?? this.name,
        color: color ?? this.color,
        cieColor: cieColor ?? this.cieColor,
        transmission: transmission ?? this.transmission,
        colorTempShift: colorTempShift ?? this.colorTempShift,
      );

  /// Applies gel transmission to a lumen value.
  double applyToLumens(double lumens) => lumens * transmission;

  /// Calculates resulting colour temperature after applying this gel.
  int resultColorTemp(int sourceColorTemp) =>
      (sourceColorTemp + colorTempShift).clamp(1000, 20000);

  @override
  bool operator ==(Object other) => other is Gel && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Gel($id, $name, transmission: $transmission)';
}

/// Rough CIE xy approximation from an sRGB hex string.
///
/// Used as a fallback when `cieCoordinates` is absent from legacy JSON data.
/// Converts the hex colour to a linear sRGB value then applies the standard
/// sRGB-to-XYZ D65 matrix to derive chromaticity coordinates.
CIECoordinates _approximateCIEFromHex(String hex) {
  final r = int.parse(hex.substring(0, 2), radix: 16) / 255.0;
  final g = int.parse(hex.substring(2, 4), radix: 16) / 255.0;
  final b = int.parse(hex.substring(4, 6), radix: 16) / 255.0;

  // Linearise sRGB (simplified gamma approximation).
  double lin(double c) =>
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) * ((c + 0.055) / 1.055);
  final rl = lin(r);
  final gl = lin(g);
  final bl = lin(b);

  // sRGB D65 to XYZ matrix (IEC 61966-2-1).
  final X = 0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl;
  final Y = 0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl;
  final Z = 0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl;

  final sum = X + Y + Z;
  if (sum == 0) {
    return const CIECoordinates(x: 0.3127, y: 0.3290); // D65 white point
  }

  return CIECoordinates(
    x: double.parse((X / sum).toStringAsFixed(4)),
    y: double.parse((Y / sum).toStringAsFixed(4)),
  );
}
