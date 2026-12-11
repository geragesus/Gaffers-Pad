import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_state.dart';
import 'scene_controller.dart';

/// Состояние истории undo/redo.
@immutable
class UndoState {
  /// Стек отменённых действий (undo)
  final List<SceneState> undoStack;

  /// Стек повторённых действий (redo)
  final List<SceneState> redoStack;

  const UndoState({
    this.undoStack = const [],
    this.redoStack = const [],
  });

  /// Можно ли отменить
  bool get canUndo => undoStack.isNotEmpty;

  /// Можно ли повторить
  bool get canRedo => redoStack.isNotEmpty;

  UndoState copyWith({
    List<SceneState>? undoStack,
    List<SceneState>? redoStack,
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

  UndoManager(this._ref) : super(const UndoState());

  /// Зафиксировать текущее состояние сцены перед изменением.
  ///
  /// Вызывать ПЕРЕД применением изменения к сцене.
  void recordAction(SceneState previousState) {
    final undoStack = [...state.undoStack, previousState];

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

  /// Отменить последнее действие (Req 16.2).
  void undo() {
    if (!state.canUndo) return;

    final currentScene = _ref.read(sceneControllerProvider);
    final undoStack = [...state.undoStack];
    final previousScene = undoStack.removeLast();

    state = state.copyWith(
      undoStack: undoStack,
      redoStack: [...state.redoStack, currentScene],
    );

    _ref.read(sceneControllerProvider.notifier).setState(previousScene);
  }

  /// Повторить отменённое действие (Req 16.3).
  void redo() {
    if (!state.canRedo) return;

    final currentScene = _ref.read(sceneControllerProvider);
    final redoStack = [...state.redoStack];
    final nextScene = redoStack.removeLast();

    state = state.copyWith(
      undoStack: [...state.undoStack, currentScene],
      redoStack: redoStack,
    );

    _ref.read(sceneControllerProvider.notifier).setState(nextScene);
  }

  /// Очистить всю историю.
  void clear() {
    state = const UndoState();
  }
}

/// Провайдер менеджера undo/redo.
final undoManagerProvider = StateNotifierProvider<UndoManager, UndoState>(
  (ref) => UndoManager(ref),
);
