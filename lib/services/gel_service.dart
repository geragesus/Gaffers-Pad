import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/gel.dart';

export '../models/scene_objects/gel.dart' show CIECoordinates, Gel;

/// A gel entry loaded from the gel library asset.
///
/// Stores all manufacturer specifications including CIE 1931 chromaticity
/// coordinates as required by Requirement 75.1.
class GelEntry {
  /// Unique identifier, e.g. "lee-201".
  final String id;

  /// Manufacturer product code, e.g. "201".
  final String code;

  /// Human-readable product name.
  final String name;

  /// Manufacturer name ("Lee" or "Rosco").
  final String manufacturer;

  /// sRGB display colour approximation.
  final Color color;

  /// CIE 1931 xy chromaticity coordinates (manufacturer specification).
  final CIECoordinates cieColor;

  /// Light transmission factor (0.0 – 1.0).
  final double transmission;

  /// Light loss expressed in photographic stops.
  final double stopLoss;

  /// Colour temperature shift in Kelvin (positive = cooler, negative = warmer).
  final int colorTemperatureShift;

  const GelEntry({
    required this.id,
    required this.code,
    required this.name,
    required this.manufacturer,
    required this.color,
    required this.cieColor,
    required this.transmission,
    required this.stopLoss,
    required this.colorTemperatureShift,
  });

  /// Deserialises a [GelEntry] from a JSON map.
  factory GelEntry.fromJson(Map<String, dynamic> json) {
    final hexStr = (json['colorHex'] as String).replaceFirst('#', '');
    final colorValue = int.parse('FF$hexStr', radix: 16);

    final cieJson = json['cieCoordinates'] as Map<String, dynamic>?;
    final cieColor = cieJson != null
        ? CIECoordinates.fromJson(cieJson)
        : _approximateCIEFromHex(hexStr);

    return GelEntry(
      id: json['id'] as String,
      code: json['code'] as String,
      name: json['name'] as String,
      manufacturer: json['manufacturer'] as String,
      color: Color(colorValue),
      cieColor: cieColor,
      transmission: (json['transmission'] as num).toDouble(),
      stopLoss: (json['stopLoss'] as num).toDouble(),
      colorTemperatureShift: json['colorTemperatureShift'] as int,
    );
  }

  /// Converts this entry to the [Gel] domain model.
  Gel toGel() => Gel(
        id: id,
        manufacturer: manufacturer,
        productCode: code,
        name: name,
        color: color,
        cieColor: cieColor,
        transmission: transmission,
        colorTempShift: colorTemperatureShift,
      );

  /// Applies gel transmission to a lumen value.
  double applyToLumens(double lumens) => lumens * transmission;

  /// Calculates resulting colour temperature after applying this gel.
  int resultColorTemp(int sourceColorTemp) =>
      (sourceColorTemp + colorTemperatureShift).clamp(1000, 20000);
}

/// Rough CIE xy approximation from an sRGB hex string.
///
/// Used as a fallback when `cieCoordinates` is absent from legacy JSON data.
CIECoordinates _approximateCIEFromHex(String hex) {
  final r = int.parse(hex.substring(0, 2), radix: 16) / 255.0;
  final g = int.parse(hex.substring(2, 4), radix: 16) / 255.0;
  final b = int.parse(hex.substring(4, 6), radix: 16) / 255.0;

  double lin(double c) =>
      c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) * ((c + 0.055) / 1.055);
  final rl = lin(r);
  final gl = lin(g);
  final bl = lin(b);

  final X = 0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl;
  final Y = 0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl;
  final Z = 0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl;

  final sum = X + Y + Z;
  if (sum == 0) return const CIECoordinates(x: 0.3127, y: 0.3290);

  return CIECoordinates(
    x: double.parse((X / sum).toStringAsFixed(4)),
    y: double.parse((Y / sum).toStringAsFixed(4)),
  );
}

/// Service for loading and querying the gel library.
///
/// Implements requirements 43.1–43.5.
class GelService {
  List<GelEntry> _gels = [];
  bool _loaded = false;

  /// Loads the gel library from the bundled asset.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final json = await rootBundle.loadString('assets/gels/gels.json');
      final list = jsonDecode(json) as List<dynamic>;
      _gels = list
          .map((e) => GelEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      _loaded = true;
    } catch (_) {
      _gels = [];
    }
  }

  /// All loaded gel entries.
  List<GelEntry> get gels => List.unmodifiable(_gels);

  /// Looks up a gel by its unique [id].  Returns `null` if not found.
  GelEntry? findById(String id) {
    try {
      return _gels.firstWhere((g) => g.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Filters gels by [query] matching name, product code, or manufacturer.
  List<GelEntry> search(String query) {
    if (query.isEmpty) return gels;
    final q = query.toLowerCase();
    return _gels
        .where((g) =>
            g.name.toLowerCase().contains(q) ||
            g.code.toLowerCase().contains(q) ||
            g.manufacturer.toLowerCase().contains(q))
        .toList();
  }
}

/// Provider for the [GelService] singleton.
final gelServiceProvider = Provider<GelService>((ref) => GelService());

/// Provider that loads and exposes the full gel library.
final gelsLibraryProvider = FutureProvider<List<GelEntry>>((ref) async {
  final service = ref.read(gelServiceProvider);
  await service.load();
  return service.gels;
});
