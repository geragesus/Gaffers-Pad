import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/photometric_data.dart';
import '../models/geometry/point3d.dart';
import 'ies_parser.dart';

/// Запись в библиотеке приборов.
class FixtureLibraryEntry {
  final String id;
  final String model;
  final String manufacturer;
  final String category;
  final int wattage;
  final PhotometricData photometricData;

  // ── Свойства движущегося прибора (Req 68.1) ───────────────────────────────

  /// Диапазон панорамирования (pan) в градусах (0 = прибор не движется).
  final double panRange;

  /// Диапазон наклона (tilt) в градусах (0 = прибор не движется).
  final double tiltRange;

  /// Минимальный угол зума в градусах.
  final double zoomMin;

  /// Максимальный угол зума в градусах.
  final double zoomMax;

  /// Список доступных гобо (пустой список = нет гобо-колеса).
  final List<String> gobos;

  /// Является ли прибор движущимся (есть pan или tilt).
  bool get isMovingLight => panRange > 0 || tiltRange > 0;

  const FixtureLibraryEntry({
    required this.id,
    required this.model,
    required this.manufacturer,
    required this.category,
    required this.wattage,
    required this.photometricData,
    this.panRange = 0,
    this.tiltRange = 0,
    this.zoomMin = 0,
    this.zoomMax = 0,
    this.gobos = const [],
  });

  factory FixtureLibraryEntry.fromJson(Map<String, dynamic> json) =>
      FixtureLibraryEntry(
        id: json['id'] as String,
        model: json['model'] as String,
        manufacturer: json['manufacturer'] as String,
        category: json['category'] as String,
        wattage: json['wattage'] as int,
        photometricData: PhotometricData.fromJson(
            json['photometricData'] as Map<String, dynamic>),
        panRange: (json['panRange'] as num? ?? 0).toDouble(),
        tiltRange: (json['tiltRange'] as num? ?? 0).toDouble(),
        zoomMin: (json['zoomMin'] as num? ?? 0).toDouble(),
        zoomMax: (json['zoomMax'] as num? ?? 0).toDouble(),
        gobos: (json['gobos'] as List<dynamic>? ?? [])
            .map((e) => e as String)
            .toList(),
      );

  /// Создать экземпляр Fixture из этой записи библиотеки.
  Fixture toFixture({
    required String id,
    required Point3D position,
    double rotation = 0.0,
  }) {
    // Для движущихся приборов задаём начальное положение:
    // pan = 0 (центр диапазона), headTilt = 0, zoomAngle = середина диапазона
    final double? pan = isMovingLight ? 0.0 : null;
    final double? headTilt = isMovingLight ? 0.0 : null;
    final double? zoomAngle = (zoomMax > zoomMin)
        ? (zoomMin + zoomMax) / 2
        : (zoomMax > 0 ? zoomMax : null);
    final String? activeGobo = gobos.isNotEmpty ? gobos.first : null;

    return Fixture(
      id: id,
      model: model,
      manufacturer: manufacturer,
      position: position,
      rotation: rotation,
      photometricData: photometricData,
      pan: pan,
      headTilt: headTilt,
      zoomAngle: isMovingLight ? zoomAngle : null,
      activeGobo: isMovingLight ? activeGobo : null,
    );
  }
}

/// Менеджер библиотек (приборы, стойки, гели).
///
/// Реализует требование 25.5: загрузка и поиск по библиотеке.
class LibraryManager {
  List<FixtureLibraryEntry> _fixtures = [];
  bool _loaded = false;

  /// Предупреждения последнего импорта IES (подставленные значения, AUDIT C16).
  List<String> lastIesWarnings = const [];

  /// Загрузить библиотеку приборов из assets.
  ///
  /// Загружает как стандартные приборы (fixtures.json), так и
  /// приборы с подвижной головой (moving_lights.json) (Req 68.1).
  Future<void> loadFixtures() async {
    if (_loaded) return;
    try {
      // Загружаем стандартные приборы
      final jsonStr =
          await rootBundle.loadString('assets/fixtures/fixtures.json');
      final list = jsonDecode(jsonStr) as List<dynamic>;
      final standard = list
          .map((e) => FixtureLibraryEntry.fromJson(e as Map<String, dynamic>))
          .toList();

      // Загружаем приборы с подвижной головой (Req 68.1)
      List<FixtureLibraryEntry> movingLights = [];
      try {
        final mlJsonStr =
            await rootBundle.loadString('assets/fixtures/moving_lights.json');
        final mlList = jsonDecode(mlJsonStr) as List<dynamic>;
        movingLights = mlList
            .map((e) => FixtureLibraryEntry.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        // moving_lights.json не найден — игнорируем
      }

      _fixtures = [...standard, ...movingLights];
      _loaded = true;
    } catch (e) {
      _fixtures = [];
    }
  }

  /// Все приборы в библиотеке.
  List<FixtureLibraryEntry> get fixtures => List.unmodifiable(_fixtures);

  /// Поиск приборов по запросу (модель, производитель, категория).
  List<FixtureLibraryEntry> searchFixtures(String query) {
    if (query.isEmpty) return fixtures;
    final q = query.toLowerCase();
    return _fixtures.where((f) {
      return f.model.toLowerCase().contains(q) ||
          f.manufacturer.toLowerCase().contains(q) ||
          f.category.toLowerCase().contains(q);
    }).toList();
  }

  /// Фильтр по категории.
  List<FixtureLibraryEntry> filterByCategory(String category) {
    return _fixtures
        .where((f) => f.category.toLowerCase() == category.toLowerCase())
        .toList();
  }

  /// Все уникальные категории.
  List<String> get categories {
    return _fixtures.map((f) => f.category).toSet().toList()..sort();
  }

  /// Найти прибор по ID.
  FixtureLibraryEntry? findById(String id) {
    try {
      return _fixtures.firstWhere((f) => f.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Импортировать прибор из IES-файла (Req 67.5).
  ///
  /// Парсит файл, создаёт [FixtureLibraryEntry] и добавляет его в библиотеку.
  /// Возвращает добавленную запись.
  Future<FixtureLibraryEntry> importFromIes(
    String filePath, {
    String? customName,
    String manufacturer = 'Пользовательский',
    String category = 'Импортированные',
  }) async {
    final parser = IesParser();
    final iesData = await parser.parse(filePath);
    lastIesWarnings = iesData.warnings;

    // Извлекаем имя из пути к файлу если не задано
    final fileName = filePath.split(Platform.pathSeparator).last;
    final name = customName ??
        fileName.replaceAll('.ies', '').replaceAll('_', ' ').trim();

    const uuid = Uuid();
    final entry = FixtureLibraryEntry(
      id: 'ies_${uuid.v4()}',
      model: name,
      manufacturer: manufacturer,
      category: category,
      wattage: (iesData.lumens / 100).round().clamp(1, 100000),
      photometricData: iesData.toPhotometricData(),
    );

    _fixtures.add(entry);
    return entry;
  }
}

/// Провайдер менеджера библиотек.
final libraryManagerProvider = Provider<LibraryManager>((ref) {
  return LibraryManager();
});

/// Провайдер загруженных приборов (Future).
final fixturesLibraryProvider =
    FutureProvider<List<FixtureLibraryEntry>>((ref) async {
  final manager = ref.read(libraryManagerProvider);
  await manager.loadFixtures();
  return manager.fixtures;
});
