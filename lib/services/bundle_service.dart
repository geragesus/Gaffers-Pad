import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/geometry/point.dart';
import '../models/project/bundle.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Сервис библиотеки бандлов оборудования.
///
/// Управляет сохранением, загрузкой и размещением бандлов.
///
/// Реализует требования 69.1–69.5:
/// - 69.1: Сохранение выбранных объектов как именованного бандла
/// - 69.2: Хранение объектов с относительными позициями и свойствами
/// - 69.3: Библиотека бандлов с UI управления
/// - 69.4: Размещение всех объектов с сохранением относительных позиций
/// - 69.5: Назначение новых ID при размещении
class BundleService {
  final Ref _ref;
  List<Bundle> _bundles = [];
  bool _loaded = false;

  BundleService(this._ref);

  Future<String> get _libraryPath async {
    final dir = await getApplicationDocumentsDirectory();
    final libDir = Directory('${dir.path}/GaffersPad/bundles');
    if (!libDir.existsSync()) libDir.createSync(recursive: true);
    return '${libDir.path}/bundles.json';
  }

  /// Загрузить библиотеку бандлов из файла.
  Future<void> load() async {
    if (_loaded) return;
    try {
      final path = await _libraryPath;
      final file = File(path);
      if (file.existsSync()) {
        final jsonList = jsonDecode(await file.readAsString()) as List<dynamic>;
        _bundles = jsonList
            .map((e) => Bundle.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      _loaded = true;
    } catch (_) {
      _bundles = [];
      _loaded = true;
    }
  }

  /// Сохранить библиотеку бандлов в файл.
  Future<void> _save() async {
    final path = await _libraryPath;
    final json = _bundles.map((b) => b.toJson()).toList();
    await File(path).writeAsString(jsonEncode(json));
  }

  /// Все бандлы.
  List<Bundle> get bundles => List.unmodifiable(_bundles);

  /// Сохранить выбранные объекты текущей сцены как бандл (Req 69.1, 69.2).
  ///
  /// [name] — имя бандла.
  /// [description] — описание (опционально).
  /// [selectedIds] — множество ID выбранных объектов (приборы, стойки, флаги).
  Future<Bundle> saveAsBundle(
    String name, {
    String description = '',
    required Set<String> selectedIds,
  }) async {
    final scene = _ref.read(sceneControllerProvider);
    final bundle = Bundle.fromSelectedObjects(
      name: name,
      description: description,
      scene: scene,
      selectedIds: selectedIds,
    );
    _bundles.add(bundle);
    await _save();
    return bundle;
  }

  /// Добавить готовый бандл в библиотеку (используется при загрузке проекта).
  Future<void> addBundle(Bundle bundle) async {
    // Избегаем дублирования по ID
    _bundles.removeWhere((b) => b.id == bundle.id);
    _bundles.add(bundle);
    await _save();
  }

  /// Загрузить список бандлов напрямую (используется при загрузке проекта).
  void loadFromList(List<Bundle> bundles) {
    _bundles = List.of(bundles);
    _loaded = true;
  }

  /// Разместить бандл на сцене в точке [dropPoint] (Req 69.4, 69.5).
  ///
  /// Создаёт все объекты бандла с новыми ID и добавляет их в сцену.
  void placeBundle(Bundle bundle, Point dropPoint) {
    final current = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(current);
    _ref
        .read(sceneControllerProvider.notifier)
        .update((scene) => bundle.placeInScene(scene, dropPoint));
  }

  /// Разместить бандл в центре текущего вида сцены.
  ///
  /// Использует точку (0, 0) как центр сцены по умолчанию.
  void placeBundleAtCenter(Bundle bundle) {
    placeBundle(bundle, const Point(0, 0));
  }

  /// Удалить бандл из библиотеки.
  Future<void> remove(String id) async {
    _bundles.removeWhere((b) => b.id == id);
    await _save();
  }

  /// Поиск бандлов по имени/описанию.
  List<Bundle> search(String query) {
    if (query.isEmpty) return bundles;
    final q = query.toLowerCase();
    return _bundles
        .where((b) =>
            b.name.toLowerCase().contains(q) ||
            b.description.toLowerCase().contains(q))
        .toList();
  }

  /// Экспорт всех бандлов в JSON-список (для сохранения в проекте).
  List<Map<String, dynamic>> toJsonList() =>
      _bundles.map((b) => b.toJson()).toList();
}

/// Провайдер сервиса бандлов.
final bundleServiceProvider = Provider<BundleService>(
  (ref) => BundleService(ref),
);
