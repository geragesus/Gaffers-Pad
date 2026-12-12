import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/shot.dart';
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

  /// История структуры для undo кадровых операций (Шаг 2). Опреации сцены
  /// живут в UndoManager отдельно; Ctrl+Z при пустой сцене откатывает сюда.
  final List<ProjectStructure> _history = [];

  ShotController(this._ref) : super(const ProjectStructure()) {
    _initDefaultScene();
  }

  bool get canUndoStructure => _history.isNotEmpty;

  void _pushHistory() {
    _history.add(state);
    if (_history.length > 50) _history.removeAt(0);
  }

  /// Откат последнего кадрового действия (создание/удаление/дубль/порядок/правки).
  bool undoStructure() {
    if (_history.isEmpty) return false;
    final prev = _history.removeLast();
    state = prev;
    final shot = state.currentShot;
    if (shot != null) {
      _ref.read(sceneControllerProvider.notifier).setState(shot.sceneState);
    }
    return true;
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
    _pushHistory();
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
    _pushHistory();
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
    _pushHistory();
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
    _pushHistory();
    final copy = scene.shots[idx].copyWith(id: _uuid.v4());
    final list = [...scene.shots]..insert(idx + 1, copy);
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: copy.id);
  }

  /// Переместить кадр на одну позицию (delta −1/+1) в ленте (Шаг 2).
  void moveShot(String shotId, int delta) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= scene.shots.length) return;
    _pushHistory();
    final list = [...scene.shots];
    final item = list.removeAt(idx);
    list.insert(target, item);
    _updateCurrentScene((s) => s.copyWith(shots: list));
  }

  /// Обновить метаданные кадра (номер, описание, крупность, тайминг, формат).
  void updateShot(String shotId, Shot Function(Shot) transform) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    _pushHistory();
    _updateCurrentScene((s) => s.updateShotAt(idx, transform(s.shots[idx])));
  }

  /// Загрузить структуру проекта из JSON (Req 12.4).
  ///
  /// Ожидает формат: {'scenes': [...], 'currentSceneId': '...', 'currentShotId': '...'}.
  void loadFromJson(Map<String, dynamic> json) {
    _history.clear();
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
    } catch (_) {
      // If loading fails, reset to default
      reset();
    }
  }

  /// Сбросить структуру проекта к начальному состоянию (Req 12.4).
  void reset() {
    _history.clear();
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
