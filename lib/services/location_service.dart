import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/project/location.dart';
import '../models/scene_state.dart';
import 'scene_controller.dart';
import 'shot_controller.dart';
import 'undo_manager.dart';

/// Сервис библиотеки локаций.
///
/// Реализует требования 30.1–30.5, 51.1–51.3.
class LocationService {
  static const _uuid = Uuid();
  final Ref _ref;
  List<Location> _locations = [];
  bool _loaded = false;

  LocationService(this._ref);

  Future<String> get _libraryPath async {
    final dir = await getApplicationDocumentsDirectory();
    final libDir = Directory('${dir.path}/GaffersPad/locations');
    if (!libDir.existsSync()) libDir.createSync(recursive: true);
    return '${libDir.path}/locations.json';
  }

  /// Загрузить библиотеку локаций.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final path = await _libraryPath;
      final file = File(path);
      if (file.existsSync()) {
        final json = jsonDecode(await file.readAsString()) as List<dynamic>;
        _locations = json
            .map((e) => Location.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      _loaded = true;
    } catch (_) {
      _locations = [];
      _loaded = true;
    }
  }

  Future<void> _save() async {
    final path = await _libraryPath;
    final json = _locations.map((l) => l.toJson()).toList();
    await File(path).writeAsString(jsonEncode(json));
  }

  /// Все локации.
  List<Location> get locations => List.unmodifiable(_locations);

  /// Сохранить текущую сцену как локацию (Req 30.2).
  Future<Location> saveCurrentAsLocation(String name,
      {String description = '', List<String> tags = const []}) async {
    final scene = _ref.read(sceneControllerProvider);
    final location = Location(
      id: _uuid.v4(),
      name: name,
      description: description,
      tags: tags,
      walls: scene.walls,
      openings: scene.openings,
      furniture: scene.furniture,
      createdAt: DateTime.now(),
    );
    _locations.add(location);
    await _save();
    return location;
  }

  /// Применить локацию к текущей сцене (Req 30.1, 30.4, 30.5).
  ///
  /// Загружает только геометрию (стены, проёмы, мебель),
  /// не затрагивая приборы, актёров и камеры.
  void applyLocation(Location location) {
    final current = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(current);

    _ref.read(sceneControllerProvider.notifier).update(
          (s) => s.copyWith(
            walls: location.walls,
            openings: location.openings,
            furniture: location.furniture,
          ),
        );
  }

  /// Применить локацию к новому шоту (Req 30.1, 30.4, 30.5, 31.4).
  ///
  /// Создаёт новый **чистый** шот, содержащий только геометрию локации
  /// (стены, проёмы, мебель). Приборы, актёры, камеры, стойки и флаги
  /// из текущей сцены в новый шот НЕ переносятся (Req 31.4).
  void applyLocationToNewShot(Location location,
      {String? shotNumber, String? description}) {
    // Создаём чистое состояние сцены только с геометрией локации.
    // Все остальные поля (fixtures, actors, cameras, stands, flags)
    // остаются пустыми — новый шот начинается с чистого листа (Req 31.4).
    final newSceneState = SceneState(
      walls: location.walls,
      openings: location.openings,
      furniture: location.furniture,
    );

    // Добавляем новый шот с этим состоянием сцены
    _ref.read(shotControllerProvider.notifier).addShotWithState(
          newSceneState,
          number: shotNumber,
          description: description ?? 'Локация: ${location.name}',
        );
  }

  /// Поиск локаций по имени/описанию и тегам (Req 30.4, 51.2–51.3).
  ///
  /// [query] — текстовый поиск по имени и описанию.
  /// [tags] — список тегов для фильтрации.
  /// [tagFilterMode] — режим фильтрации тегов:
  ///   - [TagFilterMode.and]: локация должна содержать ВСЕ указанные теги.
  ///   - [TagFilterMode.or]: локация должна содержать ХОТЯ БЫ ОДИН из тегов.
  List<Location> search(
    String query, {
    List<String> tags = const [],
    TagFilterMode tagFilterMode = TagFilterMode.and,
  }) {
    var result = _locations;

    if (query.isNotEmpty) {
      final q = query.toLowerCase();
      result = result
          .where((l) =>
              l.name.toLowerCase().contains(q) ||
              l.description.toLowerCase().contains(q))
          .toList();
    }

    if (tags.isNotEmpty) {
      result = switch (tagFilterMode) {
        TagFilterMode.and =>
          result.where((l) => tags.every((t) => l.tags.contains(t))).toList(),
        TagFilterMode.or =>
          result.where((l) => tags.any((t) => l.tags.contains(t))).toList(),
      };
    }

    return result;
  }

  /// Удалить локацию.
  Future<void> remove(String id) async {
    _locations.removeWhere((l) => l.id == id);
    await _save();
  }
}

/// Режим фильтрации тегов при поиске локаций.
///
/// - [and]: локация должна содержать ВСЕ указанные теги (пересечение).
/// - [or]: локация должна содержать ХОТЯ БЫ ОДИН из тегов (объединение).
enum TagFilterMode { and, or }

/// Провайдер сервиса локаций.
final locationServiceProvider = Provider<LocationService>(
  (ref) => LocationService(ref),
);
