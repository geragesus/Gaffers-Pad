import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/scene_state.dart';
import '../models/animation/keyframe.dart';
import '../models/project/bundle.dart';
import 'animation_engine.dart';
import 'bundle_service.dart';
import 'production_schedule.dart';
import 'project_migration.dart';
import 'scene_controller.dart';
import 'selection_controller.dart';
import 'shot_controller.dart';
import 'undo_manager.dart';
import 'version_manager.dart';

/// Формат файла проекта.
const _projectExtension = '.gpd';

/// Сериализатор проекта — сохраняет SceneState, ProjectStructure и
/// ProductionSchedule в JSON-файл.
///
/// Реализует требования:
/// - 12.1: Сериализация всех объектов сцены в JSON
/// - 12.2: Сохранение пути к фоновому изображению
/// - 61.1–61.5: Сохранение производственного расписания
class ProjectSerializer {
  /// Сохранить проект в файл [filePath].
  ///
  /// Включает текущую сцену, структуру проекта (сцены/шоты) и
  /// производственное расписание.
  Future<void> save(
    SceneState scene,
    String filePath, {
    Map<String, dynamic>? projectStructure,
    Map<String, dynamic>? schedule,
    List<Map<String, dynamic>>? bundles,
    List<Map<String, dynamic>>? versions,
  }) async {
    // Запись всегда в v2.0 (см. project_migration.dart). Если целевой файл
    // ещё в формате v1 — сначала его резервная копия.
    await ensureV1Backup(filePath);
    final data = buildV2(
      sceneJson: scene.toJson(),
      structureJson: projectStructure,
      schedule: schedule,
      bundles: bundles == null || bundles.isEmpty ? null : bundles,
      versions: versions == null || versions.isEmpty ? null : versions,
      cameraPointsAreLocal: true,
    );
    final json = const JsonEncoder.withIndent('  ').convert(data);
    await _writeAtomically(filePath, json);
  }

  /// Атомарная запись: сначала во временный файл в той же папке, затем
  /// переименование на целевой путь. При сбое целевой файл не повреждается,
  /// временный файл убирается, ошибка пробрасывается вызывающему.
  Future<void> _writeAtomically(String filePath, String content) async {
    final tmpPath = '$filePath.$pid.tmp';
    final tmpFile = File(tmpPath);
    try {
      await tmpFile.writeAsString(content, encoding: utf8, flush: true);
      try {
        await tmpFile.rename(filePath);
      } on FileSystemException {
        // Windows нередко отказывается переименовывать поверх существующего
        // файла — тогда удаляем цель и повторяем. Если цель — каталог,
        // File.exists() вернёт false и мы пробросим исходную ошибку.
        final target = File(filePath);
        if (!await target.exists()) rethrow;
        await target.delete();
        await tmpFile.rename(filePath);
      }
    } catch (_) {
      try {
        if (await tmpFile.exists()) await tmpFile.delete();
      } catch (_) {
        // Чистка временного файла не должна маскировать исходную ошибку.
      }
      rethrow;
    }
  }

  /// Получить директорию документов для сохранения проектов.
  Future<String> getDefaultSaveDirectory() async {
    final dir = await getApplicationDocumentsDirectory();
    final projectsDir = Directory('${dir.path}/GaffersPad');
    if (!projectsDir.existsSync()) {
      projectsDir.createSync(recursive: true);
    }
    return projectsDir.path;
  }

  /// Сформировать имя файла по умолчанию.
  String defaultFileName() {
    final now = DateTime.now();
    return 'project_${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}$_projectExtension';
  }
}

/// Результат загрузки проекта.
class ProjectLoadResult {
  /// Состояние сцены.
  final SceneState scene;

  /// Структура проекта (сцены/шоты), если присутствует.
  final Map<String, dynamic>? projectStructure;

  /// Производственное расписание, если присутствует.
  final Map<String, dynamic>? schedule;

  /// Бандлы оборудования, если присутствуют.
  final List<Map<String, dynamic>>? bundles;

  /// Список версий проекта, если присутствуют (Req 49.1–49.5).
  final List<dynamic>? versions;

  /// Создать результат загрузки.
  const ProjectLoadResult({
    required this.scene,
    this.projectStructure,
    this.schedule,
    this.bundles,
    this.versions,
  });
}

/// Десериализатор проекта — загружает SceneState из JSON-файла.
///
/// Реализует требования:
/// - 12.4: Десериализация JSON в SceneState
/// - 12.5: Валидация структуры JSON
/// - 12.6: Обработка отсутствующего фонового изображения
/// - 61.1: Загрузка производственного расписания
class ProjectDeserializer {
  /// Загрузить проект из файла [filePath].
  ///
  /// Возвращает [ProjectLoadResult] или бросает [ProjectLoadException].
  Future<ProjectLoadResult> load(String filePath) async {
    final file = File(filePath);
    if (!file.existsSync()) {
      throw ProjectLoadException('Файл не найден: $filePath');
    }

    final jsonStr = await file.readAsString(encoding: utf8);
    late Map<String, dynamic> data;
    try {
      data = jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      throw ProjectLoadException('Ошибка чтения JSON: $e');
    }

    // Валидация версии (Req 12.5)
    final String? version;
    try {
      version = data['version'] as String?;
    } catch (e) {
      throw ProjectLoadException('Неверный тип версии формата файла: $e');
    }
    if (version == null) {
      throw const ProjectLoadException(
          'Неверный формат файла: отсутствует версия');
    }

    // Формат v2.0 (Этап 1): сцена и структура собираются миграционным
    // модулем из locations/scriptScenes/shots.
    if (version == projectVersionV2) {
      try {
        var v2Scene = sceneFromV2(data);
        if (v2Scene.backgroundImagePath != null &&
            !File(v2Scene.backgroundImagePath!).existsSync()) {
          v2Scene = v2Scene.removeBackgroundImage();
        }
        final bundlesRaw = data['bundles'] as List<dynamic>?;
        return ProjectLoadResult(
          scene: v2Scene,
          projectStructure: structureFromV2(data),
          schedule: (data['schedule'] as Map?)?.cast<String, dynamic>(),
          bundles:
              bundlesRaw?.map((e) => (e as Map).cast<String, dynamic>()).toList(),
          versions: data['versions'] as List<dynamic>?,
        );
      } catch (e) {
        if (e is ProjectLoadException) rethrow;
        throw ProjectLoadException('Ошибка загрузки проекта v2: $e');
      }
    }

    if (!version.startsWith('1.')) {
      throw ProjectLoadException(
          'Неподдерживаемая версия формата файла: $version');
    }

    SceneState scene;
    try {
      final sceneJson = data['scene'] as Map<String, dynamic>?;
      if (sceneJson == null) {
        throw const ProjectLoadException(
            'Неверный формат файла: отсутствует сцена');
      }
      scene = SceneState.fromJson(sceneJson);
    } on ProjectLoadException {
      rethrow;
    } catch (e) {
      throw ProjectLoadException('Ошибка загрузки сцены: $e');
    }

    // Проверяем фоновое изображение (Req 12.6)
    if (scene.backgroundImagePath != null &&
        !File(scene.backgroundImagePath!).existsSync()) {
      // Изображение не найдено — убираем путь, но не падаем
      scene = scene.removeBackgroundImage();
    }

    final Map<String, dynamic>? projectStructure;
    final Map<String, dynamic>? schedule;
    final List<Map<String, dynamic>>? bundles;
    final List<dynamic>? versions;
    try {
      projectStructure = data['projectStructure'] as Map<String, dynamic>?;
      schedule = data['schedule'] as Map<String, dynamic>?;
      final bundlesRaw = data['bundles'] as List<dynamic>?;
      bundles = bundlesRaw?.map((e) => e as Map<String, dynamic>).toList();
      versions = data['versions'] as List<dynamic>?;
    } catch (e) {
      throw ProjectLoadException('Ошибка загрузки секций проекта v1: $e');
    }

    return ProjectLoadResult(
      scene: scene,
      projectStructure: projectStructure,
      schedule: schedule,
      bundles: bundles,
      versions: versions,
    );
  }
}

/// Исключение при загрузке проекта.
class ProjectLoadException implements Exception {
  /// Сообщение об ошибке.
  final String message;

  /// Создать исключение с сообщением об ошибке.
  const ProjectLoadException(this.message);

  @override
  String toString() => 'ProjectLoadException: $message';
}

/// Исключение при сохранении проекта.
class ProjectSaveException implements Exception {
  /// Сообщение об ошибке.
  final String message;

  /// Создать исключение с сообщением об ошибке.
  const ProjectSaveException(this.message);

  @override
  String toString() => 'ProjectSaveException: $message';
}

/// Сервис сохранения/загрузки проекта.
///
/// Сохраняет SceneState, ProjectStructure и ProductionSchedule в одном файле.
class ProjectService {
  final Ref _ref;
  final _serializer = ProjectSerializer();
  final _deserializer = ProjectDeserializer();

  /// Путь к последнему открытому файлу.
  String? currentFilePath;

  /// Создать сервис проекта.
  ProjectService(this._ref);

  /// Сохранить проект в [filePath] (или в текущий файл если null).
  ///
  /// Включает сцену, структуру проекта (сцены/шоты) и
  /// производственное расписание.
  ///
  /// Бросает [ProjectSaveException] при любой ошибке записи — вызывающий
  /// обязан показать её пользователю, а не сообщать об успешном сохранении.
  Future<void> save({String? filePath}) async {
    final path = filePath ?? currentFilePath;
    if (path == null) {
      throw const ProjectSaveException(
          'Не указан путь к файлу проекта');
    }

    try {
      final scene = _ref.read(sceneControllerProvider);
      final structure = _ref.read(shotControllerProvider);
      final schedule = _ref.read(productionScheduleProvider);
      final bundleService = _ref.read(bundleServiceProvider);
      final versionManager = _ref.read(versionManagerProvider.notifier);

      // Сериализуем структуру проекта (включая сценарий, Фаза 2)
      final structureJson = {
        'scenes': structure.scenes.map((s) => s.toJson()).toList(),
        'currentSceneId': structure.currentSceneId,
        'currentShotId': structure.currentShotId,
        'scriptScenes': structure.scriptScenes.map((s) => s.toJson()).toList(),
        if (structure.characterCards.isNotEmpty ||
            structure.locationCards.isNotEmpty ||
            structure.propCards.isNotEmpty)
          'cards': {
            'characters':
                structure.characterCards.map((c) => c.toJson()).toList(),
            'locations':
                structure.locationCards.map((c) => c.toJson()).toList(),
            'props': structure.propCards.map((c) => c.toJson()).toList(),
          },
        if (structure.baseLightingFixtures.isNotEmpty ||
            structure.baseLightingStands.isNotEmpty)
          'baseLighting': {
            'fixtures':
                structure.baseLightingFixtures.map((f) => f.toJson()).toList(),
            'stands':
                structure.baseLightingStands.map((s) => s.toJson()).toList(),
          },
      };

      await _serializer.save(
        scene,
        path,
        projectStructure: structureJson,
        schedule: schedule.toJson(),
        bundles:
            bundleService.bundles.isEmpty ? null : bundleService.toJsonList(),
        versions: versionManager.toJsonList(),
      );
      currentFilePath = path;
    } on ProjectSaveException {
      rethrow;
    } catch (e) {
      throw ProjectSaveException('Ошибка сохранения проекта: $e');
    }
  }

  /// Загрузить проект из [filePath].
  ///
  /// Восстанавливает сцену, структуру проекта и производственное расписание.
  ///
  /// Бросает [ProjectLoadException] с реальным сообщением при ошибке —
  /// вызывающий обязан показать её пользователю.
  Future<void> load(String filePath) async {
    try {
      final result = await _deserializer.load(filePath);

      // История undo от прежнего проекта не должна переноситься в новый:
      // Ctrl+Z после открытия не должен воскрешать чужую сцену.
      _ref.read(undoManagerProvider.notifier).clear();

      // Восстанавливаем сцену
      _ref.read(sceneControllerProvider.notifier).setState(result.scene);

      // Сцена полностью заменена — выделение от прежней сцены недопустимо.
      _ref
          .read(selectionControllerProvider.notifier)
          .pruneToScene(result.scene);

      // Восстанавливаем структуру проекта (сцены/шоты)
      if (result.projectStructure != null) {
        _loadProjectStructure(result.projectStructure!);
      }

      // Восстанавливаем производственное расписание
      if (result.schedule != null) {
        try {
          final schedule = ProductionSchedule.fromJson(result.schedule!);
          _ref.read(productionScheduleProvider.notifier).state = schedule;
        } catch (_) {
          // Если расписание не удалось загрузить — игнорируем
        }
      }

      // Восстанавливаем бандлы (Req 69.2)
      if (result.bundles != null) {
        try {
          final bundles =
              result.bundles!.map((b) => Bundle.fromJson(b)).toList();
          _ref.read(bundleServiceProvider).loadFromList(bundles);
        } catch (_) {
          // Если бандлы не удалось загрузить — игнорируем
        }
      }

      // Восстанавливаем версии проекта (Req 49.1–49.5)
      if (result.versions != null) {
        try {
          _ref
              .read(versionManagerProvider.notifier)
              .loadFromJson(result.versions!);
        } catch (_) {
          // Если версии не удалось загрузить — игнорируем
        }
      }

      currentFilePath = filePath;
    } on ProjectLoadException {
      rethrow;
    } catch (e) {
      throw ProjectLoadException('Ошибка загрузки проекта: $e');
    }
  }

  void _loadProjectStructure(Map<String, dynamic> json) {
    try {
      final controller = _ref.read(shotControllerProvider.notifier);
      controller.loadFromJson(json);
    } catch (_) {
      // Если структуру не удалось загрузить — игнорируем
    }
  }

  /// Создать новый пустой проект.
  void newProject() {
    _ref.read(undoManagerProvider.notifier).clear();
    _ref.read(sceneControllerProvider.notifier).setState(SceneState.empty());
    _ref
        .read(selectionControllerProvider.notifier)
        .pruneToScene(SceneState.empty());
    _ref.read(shotControllerProvider.notifier).reset();
    _ref.read(versionManagerProvider.notifier).reset();
    // Reset animation timeline
    _ref.read(sceneAnimationProvider.notifier).state = const SceneAnimation();
    currentFilePath = null;
  }

  /// Директория для сохранения проектов по умолчанию.
  Future<String> get defaultSaveDirectory =>
      _serializer.getDefaultSaveDirectory();

  /// Имя файла по умолчанию.
  String get defaultFileName => _serializer.defaultFileName();
}

/// Провайдер сервиса проекта.
final projectServiceProvider = Provider<ProjectService>(
  (ref) => ProjectService(ref),
);
