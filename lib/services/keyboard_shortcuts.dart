import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'scene_controller.dart';
import 'selection_controller.dart';
import 'undo_manager.dart';
import 'animation_engine.dart';

// activeToolProvider и ActiveTool объявлены в canvas_view.dart,
// но для использования здесь импортируем через отдельный провайдер.
// Используем late import чтобы избежать циклических зависимостей.
import '../views/canvas/canvas_view.dart'
    show activeToolProvider, ActiveTool, noteToolActiveProvider;

/// Обработчик горячих клавиш приложения.
///
/// Реализует требования 14.1–14.5:
/// - Ctrl+S: сохранить
/// - Ctrl+O: открыть
/// - Ctrl+Z: отменить
/// - Ctrl+Y / Ctrl+Shift+Z: повторить
/// - Delete: удалить выбранный объект
/// - Ctrl+D: дублировать
/// - W, O, A, C, F: переключение инструментов
/// - +/-: зум
/// - 0: сбросить вид
class AppKeyboardShortcuts extends ConsumerWidget {
  final Widget child;
  final VoidCallback? onSave;
  final VoidCallback? onOpen;
  final VoidCallback? onNew;

  /// Callback для переключения инструмента измерения (клавиша M).
  final VoidCallback? onToggleMeasure;

  /// Callback для переключения инструмента быстрого наброска (клавиша S, Req 74.1).
  final VoidCallback? onToggleSketch;

  const AppKeyboardShortcuts({
    super.key,
    required this.child,
    this.onSave,
    this.onOpen,
    this.onNew,
    this.onToggleMeasure,
    this.onToggleSketch,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) => _handleKey(event, ref, context),
      child: child,
    );
  }

  KeyEventResult _handleKey(
      KeyEvent event, WidgetRef ref, BuildContext context) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;

    // ── Ctrl+Z: Undo ──────────────────────────────────────────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyZ) {
      ref.read(undoManagerProvider.notifier).undo();
      return KeyEventResult.handled;
    }

    // ── Ctrl+Y / Ctrl+Shift+Z: Redo ───────────────────────────────────────
    if ((ctrl && key == LogicalKeyboardKey.keyY) ||
        (ctrl && shift && key == LogicalKeyboardKey.keyZ)) {
      ref.read(undoManagerProvider.notifier).redo();
      return KeyEventResult.handled;
    }

    // ── Ctrl+S: Save ──────────────────────────────────────────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyS) {
      onSave?.call();
      return KeyEventResult.handled;
    }

    // ── Ctrl+O: Open ──────────────────────────────────────────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyO) {
      onOpen?.call();
      return KeyEventResult.handled;
    }

    // ── Ctrl+N: New ───────────────────────────────────────────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyN) {
      onNew?.call();
      return KeyEventResult.handled;
    }

    // ── M: Переключить инструмент измерения (Req 58.1) ───────────────────
    if (!ctrl && !shift && key == LogicalKeyboardKey.keyM) {
      if (_isEditingText()) return KeyEventResult.ignored;
      onToggleMeasure?.call();
      return KeyEventResult.handled;
    }

    // ── S: Переключить инструмент быстрого наброска (Req 74.1) ───────────
    if (!ctrl && !shift && key == LogicalKeyboardKey.keyS) {
      if (_isEditingText()) return KeyEventResult.ignored;
      onToggleSketch?.call();
      return KeyEventResult.handled;
    }

    // ── Инструменты редактора (Req 14.2) ──────────────────────────────────
    if (!ctrl && !shift && !_isEditingText()) {
      switch (key) {
        case LogicalKeyboardKey.keyV:
          ref.read(activeToolProvider.notifier).state = ActiveTool.select;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyW:
          ref.read(activeToolProvider.notifier).state = ActiveTool.wall;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyD:
          ref.read(activeToolProvider.notifier).state = ActiveTool.door;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyO:
          ref.read(activeToolProvider.notifier).state = ActiveTool.window;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyF:
          ref.read(activeToolProvider.notifier).state = ActiveTool.fixture;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyA:
          ref.read(activeToolProvider.notifier).state = ActiveTool.actor;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyC:
          ref.read(activeToolProvider.notifier).state = ActiveTool.camera;
          return KeyEventResult.handled;
        case LogicalKeyboardKey.keyN:
          ref.read(noteToolActiveProvider.notifier).state =
              !ref.read(noteToolActiveProvider);
          return KeyEventResult.handled;
        default:
          break;
      }
    }

    // ── Delete: удалить выбранный объект (ТОЛЬКО Delete, не Backspace) ──────
    if (key == LogicalKeyboardKey.delete) {
      // Проверяем что фокус не в текстовом поле
      final primaryFocus = FocusManager.instance.primaryFocus;
      if (primaryFocus != null) {
        // Если фокус в EditableText — не удаляем объект
        if (primaryFocus.context?.widget is EditableText) {
          return KeyEventResult.ignored;
        }
      }
      _deleteSelected(ref);
      return KeyEventResult.handled;
    }

    // ── Escape: снять выделение ───────────────────────────────────────────
    if (key == LogicalKeyboardKey.escape) {
      ref.read(selectionControllerProvider.notifier).clearSelection();
      return KeyEventResult.handled;
    }

    // ── Space: Play/Pause таймлайна ───────────────────────────────────────
    if (!ctrl && !shift && key == LogicalKeyboardKey.space) {
      if (_isEditingText()) return KeyEventResult.ignored;
      final engineNotifier = ref.read(animationEngineProvider.notifier);
      final isPlaying = ref.read(animationEngineProvider).isPlaying;
      if (isPlaying) {
        engineNotifier.pause();
      } else {
        engineNotifier.play();
      }
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  /// Проверяет, находится ли фокус в текстовом поле ввода.
  ///
  /// Если да — не перехватываем буквенные клавиши и Delete/Backspace.
  bool _isEditingText() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    final ctx = focus.context;
    if (ctx == null) return false;
    // EditableText — базовый виджет для TextField, TextFormField и т.д.
    return ctx.widget is EditableText;
  }

  /// Удалить все выбранные объекты из сцены.
  void _deleteSelected(WidgetRef ref) {
    final selection = ref.read(selectionControllerProvider);
    if (selection.isEmpty) return;

    final current = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(current);

    ref.read(sceneControllerProvider.notifier).update((scene) {
      var s = scene;
      for (final obj in selection.selected) {
        switch (obj.type) {
          case SelectionType.wall:
            s = s.removeWallAt(obj.index);
          case SelectionType.opening:
            s = s.removeOpeningAt(obj.index);
          case SelectionType.fixture:
            s = s.removeFixtureAt(obj.index);
          case SelectionType.actor:
            s = s.removeActorAt(obj.index);
          case SelectionType.camera:
            s = s.removeCameraAt(obj.index);
          case SelectionType.stand:
            s = s.removeStandAt(obj.index);
          case SelectionType.furniture:
            s = s.removeFurnitureAt(obj.index);
          case SelectionType.note:
            s = s.removeNoteAt(obj.index);
        }
      }
      return s;
    });

    ref.read(selectionControllerProvider.notifier).clearSelection();
  }
}
