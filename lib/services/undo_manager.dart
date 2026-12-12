import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_state.dart';
import 'scene_controller.dart';
import 'selection_controller.dart';
import 'shot_controller.dart';

/// Единый снапшот проекта для общей истории отмены (Шаг 2b):
/// состояние сцены + структура проекта (сцены/кадры). Расширение следующими
/// подсистемами (камеры, свет по кадрам, сценарий, карточки): добавить поля
/// сюда и заполнять их в [_snapshotNow] — без новых очередей undo.
typedef ProjectSnapshot = ({SceneState scene, ProjectStructure structure});

/// Состояние истории undo/redo.
@immutable
class UndoState {
  /// Стек отменённых действий (undo)
  final List<ProjectSnapshot> undoStack;

  /// Стек повторённых действий (redo)
  final List<ProjectSnapshot> redoStack;

  const UndoState({
    this.undoStack = const [],
    this.redoStack = const [],
  });

  /// Можно ли отменить
  bool get canUndo => undoStack.isNotEmpty;

  /// Можно ли повторить
  bool get canRedo => redoStack.isNotEmpty;

  UndoState copyWith({
    List<ProjectSnapshot>? undoStack,
    List<ProjectSnapshot>? redoStack,
  }) =>
      UndoState(
        undoStack: undoStack ?? this.undoStack,
        redoStack: redoStack ?? this.redoStack,
      );
}

/// Менеджер истории undo/redo.
///
/// Реализует требования:
/// - 16.1: Стек истории до 50 действий
/// - 16.2: Отмена последнего действия
/// - 16.3: Повтор отменённого действия
/// - 16.4: Undo/redo через Ctrl+Z / Ctrl+Y
/// - 16.5: Очистка redo при новом действии
class UndoManager extends StateNotifier<UndoState> {
  static const int _maxHistory = 50;

  final Ref _ref;

  /// Уже записана ли история для текущего pointer-жеста (drag/рисование).
  bool _gestureRecorded = false;

  /// Сцена до начала анимационного preview (воспроизведение/scrub пишет
  /// интерполированные позы в живую сцену). Пока preview активен, записи
  /// в историю обязаны снапшотить именно её, а не интерполированную позу.
  SceneState? _previewBaseline;

  UndoManager(this._ref) : super(const UndoState());

  /// Начало pointer-жеста: разрешить одну запись в историю на весь жест.
  void beginGesture() => _gestureRecorded = false;

  /// Конец pointer-жеста.
  void endGesture() => _gestureRecorded = false;

  /// Записать предыдущее состояние только один раз за жест — повторные
  /// pointer-move того же drag/рисования историю не засоряют.
  void recordActionOncePerGesture(SceneState previousState) {
    if (_gestureRecorded) return;
    _gestureRecorded = true;
    recordAction(previousState);
  }

  /// Отметить начало анимационного preview: [sceneBeforePreview] — сцена
  /// до применения первой интерполированной позы.
  void notePreviewScene(SceneState sceneBeforePreview) {
    _previewBaseline ??= sceneBeforePreview;
  }

  /// Снапшот текущего проекта: сцена задаётся вызывающим (до-изменение),
  /// структура читается из ShotController в момент записи (тоже до-изменение,
  /// т.к. recordAction вызывается перед применением правки).
  ProjectSnapshot _snapshotNow(SceneState scene) => (
        scene: scene,
        structure: _ref.read(shotControllerProvider),
      );

  /// Зафиксировать текущее состояние перед изменением.
  ///
  /// Вызывать ПЕРЕД применением изменения к сцене или структуре.
  void recordAction(SceneState previousState) {
    final scene = _previewBaseline ?? previousState;
    _previewBaseline = null;
    final snapshot = _snapshotNow(scene);
    final undoStack = [...state.undoStack, snapshot];

    // Ограничиваем размер стека (Req 16.1)
    final trimmed = undoStack.length > _maxHistory
        ? undoStack.sublist(undoStack.length - _maxHistory)
        : undoStack;

    // Очищаем redo при новом действии (Req 16.5)
    state = state.copyWith(
      undoStack: trimmed,
      redoStack: [],
    );
  }

  /// Восстанавливаемая сцена не должна неожиданно менять активный этаж:
  /// переключение этажа не пишется в историю, поэтому сохраняем текущий
  /// activeFloorId, если такой этаж есть в восстанавливаемой сцене.
  /// Иначе выбираем существующий этаж (первый), а если этажей нет — null.
  SceneState _preserveActiveFloor(SceneState target, SceneState current) {
    final activeId = current.activeFloorId;
    if (activeId == null || target.floors.any((f) => f.id == activeId)) {
      return target.activeFloorId == activeId
          ? target
          : target.setActiveFloor(activeId);
    }
    final fallback = target.floors.isEmpty ? null : target.floors.first.id;
    return target.setActiveFloor(fallback);
  }

  /// Отменить последнее действие (Req 16.2). Единая шкала: сцена и структура.
  void undo() {
    if (!state.canUndo) return;

    final SceneState currentScene =
        _previewBaseline ?? _ref.read(sceneControllerProvider);
    _previewBaseline = null;
    final undoStack = [...state.undoStack];
    final previous = undoStack.removeLast();

    state = state.copyWith(
      undoStack: undoStack,
      redoStack: [...state.redoStack, _snapshotNow(currentScene)],
    );

    final restored = _preserveActiveFloor(previous.scene, currentScene);
    _ref.read(sceneControllerProvider.notifier).setState(restored);
    _ref.read(shotControllerProvider.notifier).restoreStructure(previous.structure);
    _ref.read(selectionControllerProvider.notifier).pruneToScene(restored);
  }

  /// Повторить отменённое действие (Req 16.3).
  void redo() {
    if (!state.canRedo) return;

    final SceneState currentScene =
        _previewBaseline ?? _ref.read(sceneControllerProvider);
    _previewBaseline = null;
    final redoStack = [...state.redoStack];
    final next = redoStack.removeLast();

    state = state.copyWith(
      undoStack: [...state.undoStack, _snapshotNow(currentScene)],
      redoStack: redoStack,
    );

    final restored = _preserveActiveFloor(next.scene, currentScene);
    _ref.read(sceneControllerProvider.notifier).setState(restored);
    _ref.read(shotControllerProvider.notifier).restoreStructure(next.structure);
    _ref.read(selectionControllerProvider.notifier).pruneToScene(restored);
  }

  /// Очистить всю историю.
  void clear() {
    _previewBaseline = null;
    _gestureRecorded = false;
    state = const UndoState();
  }
}

/// Провайдер менеджера undo/redo.
final undoManagerProvider = StateNotifierProvider<UndoManager, UndoState>(
  (ref) => UndoManager(ref),
);
