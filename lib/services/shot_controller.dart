import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/point3d.dart';
import '../models/project/camera_point.dart';
import '../models/project/shot.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_state.dart';
import 'animation_engine.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Состояние структуры проекта (сцены и шоты).
@immutable
class ProjectStructure {
  final List<SceneItem> scenes;
  final String? currentSceneId;
  final String? currentShotId;

  const ProjectStructure({
    this.scenes = const [],
    this.currentSceneId,
    this.currentShotId,
  });

  ProjectStructure copyWith({
    List<SceneItem>? scenes,
    String? currentSceneId,
    String? currentShotId,
    bool clearCurrentShot = false,
  }) =>
      ProjectStructure(
        scenes: scenes ?? this.scenes,
        currentSceneId: currentSceneId ?? this.currentSceneId,
        currentShotId:
            clearCurrentShot ? null : currentShotId ?? this.currentShotId,
      );

  SceneItem? get currentScene =>
      scenes.where((s) => s.id == currentSceneId).firstOrNull;

  Shot? get currentShot {
    final scene = currentScene;
    if (scene == null) return null;
    return scene.shots.where((s) => s.id == currentShotId).firstOrNull;
  }
}

/// Контроллер структуры проекта (сцены и шоты).
///
/// Реализует требования:
/// - 35.1–35.6: Создание, переключение, сохранение шотов
/// - 33.1–33.5: Навигация по сценам
class ShotController extends StateNotifier<ProjectStructure> {
  static const _uuid = Uuid();
  final Ref _ref;

  ShotController(this._ref) : super(const ProjectStructure()) {
    _initDefaultScene();
    // Общая локация (Шаг 5, замечание пользователя): правки геометрии живой
    // сцены (стены/проёмы/мебель/подложка/этажи) автоматически уезжают во все
    // кадры — удаление стены на «Локации» видно сразу в каждом кадре.
    _ref.listen<SceneState>(sceneControllerProvider, (prev, next) {
      if (prev == null || !_geometryDiffers(prev, next)) return;
      _syncGeometryToShots(next);
    });
  }

  static bool _geometryDiffers(SceneState a, SceneState b) =>
      !identical(a.walls, b.walls) ||
      !identical(a.openings, b.openings) ||
      !identical(a.furniture, b.furniture) ||
      !identical(a.floors, b.floors) ||
      !identical(a.timelineMarkers, b.timelineMarkers) ||
      !identical(a.replicas, b.replicas) ||
      a.replicaWordsPerSecond != b.replicaWordsPerSecond ||
      a.replicaBubblesEnabled != b.replicaBubblesEnabled ||
      !identical(a.characters, b.characters) ||
      !identical(a.bodyBlocks, b.bodyBlocks) ||
      a.locationType != b.locationType ||
      a.showGrid != b.showGrid ||
      a.snapStepM != b.snapStepM ||
      a.backgroundImagePath != b.backgroundImagePath ||
      a.backgroundImageScale != b.backgroundImageScale ||
      a.backgroundImageOffsetX != b.backgroundImageOffsetX ||
      a.backgroundImageOffsetY != b.backgroundImageOffsetY ||
      a.backgroundImageOpacity != b.backgroundImageOpacity;

  /// Размножить геометрию локации из живой сцены по всем кадрам.
  /// Камеры/приборы/актёры/стойки кадров не трогаются (это их собственные данные).
  void _syncGeometryToShots(SceneState next) {
    if (state.scenes.isEmpty) return;
    final scenes = [
      for (final scene in state.scenes)
        scene.copyWith(shots: [
          for (final shot in scene.shots)
            shot.copyWith(
              sceneState: shot.sceneState.copyWith(
                walls: next.walls,
                openings: next.openings,
                furniture: next.furniture,
                floors: next.floors,
                timelineMarkers: next.timelineMarkers,
                replicas: next.replicas,
                replicaWordsPerSecond: next.replicaWordsPerSecond,
                replicaBubblesEnabled: next.replicaBubblesEnabled,
                characters: next.characters,
                bodyBlocks: next.bodyBlocks,
                locationType: next.locationType,
                showGrid: next.showGrid,
                snapStepM: next.snapStepM,
                backgroundImagePath: next.backgroundImagePath,
                backgroundImageScale: next.backgroundImageScale,
                backgroundImageOffsetX: next.backgroundImageOffsetX,
                backgroundImageOffsetY: next.backgroundImageOffsetY,
                backgroundImageOpacity: next.backgroundImageOpacity,
              ),
            ),
        ]),
    ];
    state = state.copyWith(scenes: scenes);
  }

  /// Записать единую историю перед кадровой операцией (Шаг 2b):
  /// сцена до изменения + текущая структура — в общий UndoManager.
  void _recordBefore() {
    _ref
        .read(undoManagerProvider.notifier)
        .recordAction(_ref.read(sceneControllerProvider));
  }

  /// Восстановить структуру из снапшота общей истории (вызывается UndoManager).
  void restoreStructure(ProjectStructure structure) {
    state = structure;
  }

  void _initDefaultScene() {
    final scene = SceneItem(
      id: _uuid.v4(),
      name: 'Сцена 1',
    );
    state = state.copyWith(
      scenes: [scene],
      currentSceneId: scene.id,
    );
  }

  // ── Сцены ─────────────────────────────────────────────────────────────────

  /// Добавить новую сцену.
  void addScene(String name) {
    final scene = SceneItem(id: _uuid.v4(), name: name);
    state = state.copyWith(
      scenes: [...state.scenes, scene],
      currentSceneId: scene.id,
    );
  }

  /// Переименовать сцену.
  void renameScene(String sceneId, String newName) {
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    final updated = state.scenes[idx].copyWith(name: newName);
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(scenes: list);
  }

  /// Настройки сцены (R3): название, длительность, fps, локация, время суток, формат.
  void updateSceneSettings(
    String sceneId, {
    String? name,
    double? durationSeconds,
    int? fps,
    String? locationId,
    bool clearLocationId = false,
    String? timeOfDay,
    String? defaultFormat,
  }) {
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    _recordBefore();
    final updated = state.scenes[idx].copyWith(
      name: name,
      durationSeconds: durationSeconds,
      fps: fps,
      locationId: locationId,
      clearLocationId: clearLocationId,
      timeOfDay: timeOfDay,
      defaultFormat: defaultFormat,
    );
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(scenes: list);
  }

  /// Удалить сцену.
  void removeScene(String sceneId) {
    final list = state.scenes.where((s) => s.id != sceneId).toList();
    state = state.copyWith(
      scenes: list,
      currentSceneId: list.isNotEmpty ? list.first.id : null,
    );
  }

  // ── Шоты ──────────────────────────────────────────────────────────────────

  /// Переключиться на сцену (Req 35.1).
  ///
  /// Делает сцену активной и загружает первый кадр если есть.
  void switchToScene(String sceneId) {
    if (state.currentSceneId == sceneId) return;
    _saveCurrentShot();
    state = state.copyWith(currentSceneId: sceneId, clearCurrentShot: true);
    // Если в новой сцене есть кадры — переключаемся на первый
    final scene = state.currentScene;
    if (scene != null && scene.shots.isNotEmpty) {
      switchToShot(scene.shots.first.id);
    }
  }

  /// Добавить шот в текущую сцену.
  void addShot({String? number, String? description}) {
    _recordBefore();
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;

    // Сохраняем текущее состояние сцены в новый шот
    final currentScene = _ref.read(sceneControllerProvider);
    final shotNumber =
        number ?? '${(state.currentScene?.shots.length ?? 0) + 1}';

    final shot = Shot(
      id: _uuid.v4(),
      number: shotNumber,
      description: description ?? '',
      sceneState: currentScene,
    );

    _updateCurrentScene((s) => s.addShot(shot));
    state = state.copyWith(currentShotId: shot.id);
  }

  /// Добавить шот с заданным состоянием сцены (Req 30.1, 31.4).
  ///
  /// Используется при применении локации к новому шоту.
  /// Сохраняет текущий шот перед добавлением нового.
  void addShotWithState(
    SceneState sceneState, {
    String? number,
    String? description,
  }) {
    _recordBefore();
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;

    // Сохраняем текущий шот
    _saveCurrentShot();

    final shotNumber =
        number ?? '${(state.currentScene?.shots.length ?? 0) + 1}';

    final shot = Shot(
      id: _uuid.v4(),
      number: shotNumber,
      description: description ?? '',
      sceneState: sceneState,
    );

    _updateCurrentScene((s) => s.addShot(shot));
    state = state.copyWith(currentShotId: shot.id);

    // Переключаемся на состояние нового шота
    _ref.read(sceneControllerProvider.notifier).setState(sceneState);
  }

  /// Переключиться на шот (Req 35.6).
  ///
  /// Сохраняет текущее состояние сцены в текущий шот,
  /// затем загружает состояние выбранного шота.
  void switchToShot(String shotId) {
    // Сохраняем текущий шот
    _saveCurrentShot();

    // Находим новый шот
    final scene = state.currentScene;
    if (scene == null) return;
    final shot = scene.shots.where((s) => s.id == shotId).firstOrNull;
    if (shot == null) return;

    // Записываем в историю undo
    final current = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(current);

    // Загружаем состояние шота
    _ref.read(sceneControllerProvider.notifier).setState(shot.sceneState);
    state = state.copyWith(currentShotId: shotId);
  }

  /// Сохранить текущее состояние сцены в текущий шот.
  void _saveCurrentShot() {
    final shotId = state.currentShotId;
    if (shotId == null) return;

    final scene = state.currentScene;
    if (scene == null) return;

    final shotIdx = scene.shots.indexWhere((s) => s.id == shotId);
    if (shotIdx < 0) return;

    final currentSceneState = _ref.read(sceneControllerProvider);
    // Also save current animation to the shot
    final currentAnimation = _ref.read(sceneAnimationProvider);
    final updatedShot = scene.shots[shotIdx]
        .copyWith(sceneState: currentSceneState, animation: currentAnimation);

    _updateCurrentScene((s) => s.updateShotAt(shotIdx, updatedShot));
  }

  /// Удалить шот.
  void removeShot(String shotId) {
    _recordBefore();
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    _updateCurrentScene((s) => s.removeShotAt(idx));
    if (state.currentShotId == shotId) {
      state = state.copyWith(clearCurrentShot: true);
    }
  }

  /// Дублировать кадр после оригинала и выбрать копию (Шаг 2).
  void duplicateShot(String shotId) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    _recordBefore();
    final copy = scene.shots[idx].copyWith(id: _uuid.v4());
    final list = [...scene.shots]..insert(idx + 1, copy);
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: copy.id);
  }

  /// Создать кадр в точке [start] общего таймлайна (R4: «+ Кадр» ставит блок
  /// в ползунок, длина по умолчанию 3 с). Кадры сортируются по началу.
  String? addShotAtTime(double start, {double durationSeconds = 3}) {
    final scene = state.currentScene;
    if (scene == null) return null;
    _recordBefore();
    _saveCurrentShot();
    final currentScene = state.currentScene;
    if (currentScene == null) return null;
    var maxNumber = 0;
    for (final s in currentScene.shots) {
      final n = int.tryParse(s.number);
      if (n != null && n > maxNumber) maxNumber = n;
    }
    final from = state.currentShot;
    final live = _ref.read(sceneControllerProvider);
    final cam = from?.sceneState.cameras.firstOrNull ??
        live.cameras.firstOrNull ??
        Camera(
          id: 'shot-cam',
          name: 'Камера кадра',
          position: const Point3D(2.5, 3.5, 1.55),
          rotation: 180,
          focalLength: 35,
        );
    final clampedStart = start.clamp(0.0, 3600.0).toDouble();
    final shot = Shot(
      id: _uuid.v4(),
      number: '${maxNumber + 1}',
      durationSeconds: durationSeconds.clamp(0.5, 600).toDouble(),
      miseStart: clampedStart,
      format: from?.format ?? currentScene.defaultFormat,
      support: from?.support ?? shotSupportHandheld,
      sliderLength: from?.sliderLength ?? 3,
      craneMaxHeight: from?.craneMaxHeight ?? 8,
      type: from?.type ?? ShotType.medium,
      sceneState: live.copyWith(cameras: [cam]),
      cameraPoints: [
        CameraPoint(
          id: _uuid.v4(),
          time: 0,
          x: cam.position.x,
          y: cam.position.y,
          height: cam.position.z,
          yaw: cam.rotation,
          tilt: cam.tilt,
          focalLength: cam.focalLength,
        ),
      ],
    );
    final list = [...currentScene.shots, shot]
      ..sort((a, b) => a.miseStart.compareTo(b.miseStart));
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: shot.id);
    return shot.id;
  }

  /// Удалить несколько кадров одной записью истории (R2 мульти-выбор).
  void removeShots(List<String> shotIds) {
    if (shotIds.isEmpty) return;
    final scene = state.currentScene;
    if (scene == null || !scene.shots.any((s) => shotIds.contains(s.id))) {
      return;
    }
    _recordBefore();
    final remaining = [
      for (final s in scene.shots)
        if (!shotIds.contains(s.id)) s,
    ];
    _updateCurrentScene((s) => s.copyWith(shots: remaining));
    if (state.currentShotId != null &&
        shotIds.contains(state.currentShotId)) {
      if (remaining.isNotEmpty) {
        state = state.copyWith(currentShotId: remaining.first.id);
        _ref
            .read(sceneControllerProvider.notifier)
            .setState(remaining.first.sceneState);
      } else {
        state = state.copyWith(clearCurrentShot: true);
      }
    }
  }

  /// Дублировать несколько кадров одной записью истории (R2, вставка буфера).
  void duplicateShots(List<String> shotIds) {
    if (shotIds.isEmpty) return;
    final scene = state.currentScene;
    if (scene == null) return;
    final sources = [
      for (final id in shotIds)
        ...scene.shots.where((s) => s.id == id),
    ];
    if (sources.isEmpty) return;
    _recordBefore();
    final list = [...scene.shots];
    for (final src in sources) {
      final idx = list.indexWhere((s) => s.id == src.id);
      if (idx < 0) continue;
      list.insert(idx + 1, src.copyWith(id: _uuid.v4()));
    }
    _updateCurrentScene((s) => s.copyWith(shots: list));
  }

  /// Переместить кадр на одну позицию (delta −1/+1) в ленте (Шаг 2).
  void moveShot(String shotId, int delta) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= scene.shots.length) return;
    _recordBefore();
    final list = [...scene.shots];
    final item = list.removeAt(idx);
    list.insert(target, item);
    _updateCurrentScene((s) => s.copyWith(shots: list));
  }

  /// Обновить метаданные кадра (номер, описание, крупность, тайминг, формат).
  /// [record] = false — живой жест (drag): запись уже сделана первым вызовом.
  void updateShot(String shotId, Shot Function(Shot) transform,
      {bool record = true}) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    if (record) _recordBefore();
    _updateCurrentScene((s) => s.updateShotAt(idx, transform(s.shots[idx])));
  }

  /// Создать следующий кадр после [fromShotId] (Enter в полёте, Шаг 4):
  /// пустой кадр длительностью 3 с, его камера — [camera], первая точка
  /// камеры — в момент 0 на этой позе. Камера остаётся на месте (новый кадр
  /// становится текущим без смены живой сцены).
  String? createNextShot(String fromShotId, Camera camera) {
    final scene = state.currentScene;
    if (scene == null) return null;
    final idx = scene.shots.indexWhere((s) => s.id == fromShotId);
    if (idx < 0) return null;
    final from = scene.shots[idx];
    _recordBefore();
    var maxNumber = 0;
    for (final s in scene.shots) {
      final n = int.tryParse(s.number);
      if (n != null && n > maxNumber) maxNumber = n;
    }
    final shot = Shot(
      id: _uuid.v4(),
      number: '${maxNumber + 1}',
      description: '',
      durationSeconds: 3,
      type: from.type,
      miseStart: from.miseStart + from.durationSeconds,
      format: from.format,
      support: from.support,
      sliderLength: from.sliderLength,
      craneMaxHeight: from.craneMaxHeight,
      sceneState: _ref.read(sceneControllerProvider).copyWith(cameras: [camera]),
      cameraPoints: [
        CameraPoint(
          id: _uuid.v4(),
          time: 0,
          x: camera.position.x,
          y: camera.position.y,
          height: camera.position.z,
          yaw: camera.rotation,
          tilt: camera.tilt,
          focalLength: camera.focalLength,
        ),
      ],
    );
    final list = [...scene.shots]..insert(idx + 1, shot);
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: shot.id);
    return shot.id;
  }

  bool _focalGesture = false;
  int _focalToken = 0;

  /// Живая правка фокусного расстояния камеры текущего кадра (Z/X в полёте):
  /// серия быстрых изменений пишется в общую историю один раз за жест.
  void applyFocalLive(double focalMm) {
    final shot = state.currentShot;
    if (shot == null) return;
    final cam = shot.sceneState.cameras.firstOrNull;
    if (cam == null) return;
    if (!_focalGesture) {
      _recordBefore();
      _focalGesture = true;
    }
    final token = ++_focalToken;
    _updateCurrentScene((s) => s.updateShotAt(
          s.shots.indexWhere((e) => e.id == shot.id),
          shot.copyWith(
            sceneState: shot.sceneState.copyWith(cameras: [
              for (final c in shot.sceneState.cameras)
                c.id == cam.id ? c.copyWith(focalLength: focalMm) : c,
            ]),
          ),
        ));
    Future.delayed(const Duration(milliseconds: 800), () {
      if (token == _focalToken) _focalGesture = false;
    });
  }

  /// Загрузить структуру проекта из JSON (Req 12.4).  ///
  /// Ожидает формат: {'scenes': [...], 'currentSceneId': '...', 'currentShotId': '...'}.
  void loadFromJson(Map<String, dynamic> json) {
    _ref.read(undoManagerProvider.notifier).clear();
    try {
      final scenesJson = json['scenes'] as List<dynamic>? ?? [];
      final scenes = scenesJson
          .map((e) => SceneItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final currentSceneId = json['currentSceneId'] as String?;
      final currentShotId = json['currentShotId'] as String?;

      state = ProjectStructure(
        scenes: scenes,
        currentSceneId:
            currentSceneId ?? (scenes.isNotEmpty ? scenes.first.id : null),
        currentShotId: currentShotId,
      );
      _syncGeometryToShots(_ref.read(sceneControllerProvider));
    } catch (_) {
      // If loading fails, reset to default
      reset();
    }
  }

  /// Сбросить структуру проекта к начальному состоянию (Req 12.4).
  void reset() {
    _ref.read(undoManagerProvider.notifier).clear();
    state = const ProjectStructure();
    _initDefaultScene();
  }

  void _updateCurrentScene(SceneItem Function(SceneItem) transform) {
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    final updated = transform(state.scenes[idx]);
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(scenes: list);
  }
}

/// Провайдер контроллера структуры проекта.
final shotControllerProvider =
    StateNotifierProvider<ShotController, ProjectStructure>(
  (ref) => ShotController(ref),
);
