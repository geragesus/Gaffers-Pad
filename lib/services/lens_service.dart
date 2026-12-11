import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/lens.dart';

export '../models/scene_objects/lens.dart' show Lens;

/// Service for loading and querying the professional cinema lens library.
///
/// Implements Requirements 37.1, 37.3, 37.4.
class LensService {
  List<Lens> _lenses = [];
  bool _loaded = false;

  /// Loads the lens library from the bundled asset.
  ///
  /// Safe to call multiple times; subsequent calls are no-ops.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final json = await rootBundle.loadString('assets/lenses/lenses.json');
      final list = jsonDecode(json) as List<dynamic>;
      _lenses =
          list.map((e) => Lens.fromJson(e as Map<String, dynamic>)).toList();
      _loaded = true;
    } catch (_) {
      _lenses = [];
    }
  }

  /// Loads and returns all lenses from the bundled asset.
  Future<List<Lens>> loadLenses() async {
    await load();
    return List.unmodifiable(_lenses);
  }

  /// All loaded lens entries.
  List<Lens> get lenses => List.unmodifiable(_lenses);

  /// Looks up a lens by its unique [id]. Returns `null` if not found.
  Lens? findById(String id) {
    try {
      return _lenses.firstWhere((l) => l.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Filters lenses by [query] matching name, manufacturer, or series.
  ///
  /// Returns all lenses when [query] is empty.
  List<Lens> searchLenses(String query) {
    if (query.isEmpty) return lenses;
    final q = query.toLowerCase();
    return _lenses
        .where((l) =>
            l.name.toLowerCase().contains(q) ||
            l.manufacturer.toLowerCase().contains(q) ||
            l.series.toLowerCase().contains(q))
        .toList();
  }

  /// Returns all lenses that cover [focalLength] mm.
  ///
  /// For primes, matches lenses whose [Lens.focalLength] equals [focalLength]
  /// (within ±0.5 mm tolerance).
  /// For zooms, matches lenses whose range contains [focalLength].
  List<Lens> filterByFocalLength(double focalLength) {
    return _lenses.where((l) {
      if (l.isZoom) {
        return focalLength >= l.focalLengthMin! &&
            focalLength <= l.focalLengthMax!;
      }
      return (l.focalLength! - focalLength).abs() <= 0.5;
    }).toList();
  }

  /// Returns all lenses from the given [manufacturer] (case-insensitive).
  List<Lens> filterByManufacturer(String manufacturer) {
    final m = manufacturer.toLowerCase();
    return _lenses.where((l) => l.manufacturer.toLowerCase() == m).toList();
  }
}

/// Provider for the [LensService] singleton.
final lensServiceProvider = Provider<LensService>((ref) => LensService());

/// Provider that loads and exposes the full lens library.
final lensLibraryProvider = FutureProvider<List<Lens>>((ref) async {
  final service = ref.read(lensServiceProvider);
  await service.load();
  return service.lenses;
});
