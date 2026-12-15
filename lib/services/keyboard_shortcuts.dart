import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'scene_controller.dart';
import 'selection_controller.dart';
import 'timeline_keys.dart';
import 'object_actions.dart';
import 'tools/wall_tool.dart';
import 'undo_manager.dart';
import 'animation_engine.dart';
import 'mise_playback.dart';
import 'fly_state.dart';

// activeToolProvider и ActiveTool объявлены в canvas_view.dart,
// но для использования здесь импортируем через отдельный провайдер.
// Используем late import чтобы избежать циклических зависимостей.
import '../views/app_section.dart';
import '../views/canvas/canvas_view.dart'
    show
        activeToolProvider,
        ActiveTool,
        noteToolActiveProvider,
        measurementToolProvider,
        sketchToolActiveProvider,
        furnitureToolProvider,
        wallLengthInputProvider,
        underlayCalibrationProvider,
        calibrationPointsProvider;
import '../views/view3d/view3d_widget.dart'
    show
        viewModeProvider,
        nextViewModeOnF4,
        ViewMode,
        heavy3DProvider,
        placeFurniture3DProvider;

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

    // ── Полёт активен: инструменты отключены, клавиши — в полёт (Шаг 4) ──
    if (ref.read(flyRuntimeProvider).active) {
      if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.tab) {
        ref.read(flyExitRequestProvider.notifier).state =
            ref.read(flyExitRequestProvider) + 1;
        return KeyEventResult.handled;
      }
      if (ctrl &&
          (key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight)) {
        final prev = ref.read(flyKeyRequestProvider);
        ref.read(flyKeyRequestProvider.notifier).state = (
          code: key == LogicalKeyboardKey.arrowLeft ? 'CtrlLeft' : 'CtrlRight',
          shift: shift,
          n: (prev?.n ?? 0) + 1,
        );
        return KeyEventResult.handled;
      }
      if (!ctrl && !HardwareKeyboard.instance.isAltPressed) {
        final code = _flyCodeOf(key);
        if (code != null) {
          final prev = ref.read(flyKeyRequestProvider);
          ref.read(flyKeyRequestProvider.notifier).state = (
            code: code,
            shift: shift,
            n: (prev?.n ?? 0) + 1,
          );
        }
        return KeyEventResult.handled;
      }
      // Ctrl-комбинации (undo/save) работают как обычно ниже.
    } else if (key == LogicalKeyboardKey.tab &&
        !_isEditingText() &&
        ref.read(viewModeProvider) != ViewMode.plan) {
      ref.read(flyEnterRequestProvider.notifier).state =
          ref.read(flyEnterRequestProvider) + 1;
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.pageDown) {
      if (_isEditingText()) return KeyEventResult.ignored;
      final code = switch (key) {
        LogicalKeyboardKey.home => 'Home',
        LogicalKeyboardKey.end => 'End',
        LogicalKeyboardKey.pageUp => 'PageUp',
        _ => 'PageDown',
      };
      executeFlyKey(ref.read, code);
      return KeyEventResult.handled;
    }
    if (ctrl &&
        (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.arrowRight) &&
        !_isEditingText()) {
      executeFlyKey(
        ref.read,
        key == LogicalKeyboardKey.arrowLeft ? 'CtrlLeft' : 'CtrlRight',
      );
      return KeyEventResult.handled;
    }

    // ── Esc внутри кадра: выход на общий таймлайн (R4) ────────────────────
    if (key == LogicalKeyboardKey.escape &&
        ref.read(storyboardInsideShotProvider) &&
        ref.read(appSectionProvider) == AppSection.board) {
      ref.read(storyboardInsideShotProvider.notifier).state = false;
      return KeyEventResult.handled;
    }

    // ── Escape: всегда возвращаемся к инструменту «Выделение» ──────────
    if (key == LogicalKeyboardKey.escape) {
      ref.read(activeToolProvider.notifier).state = ActiveTool.select;
      ref.read(measurementToolProvider.notifier).state = null;
      ref.read(noteToolActiveProvider.notifier).state = false;
      ref.read(sketchToolActiveProvider.notifier).state = false;
      ref.read(furnitureToolProvider.notifier).state = null;
      ref.read(placeFurniture3DProvider.notifier).state = null;
      ref.read(wallLengthInputProvider.notifier).state = null;
      ref.read(underlayCalibrationProvider.notifier).state = false;
      ref.read(calibrationPointsProvider.notifier).state = const [];
      return KeyEventResult.handled;
    }

    // ── Ctrl+Z: Undo (единая история сцены и кадров, Шаг 2b) ─────────────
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

    // ── Ctrl+D: дублировать выделение (Этап 2) ──────────────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyD) {
      if (_isEditingText()) return KeyEventResult.ignored;
      _duplicateSelected(ref);
      return KeyEventResult.handled;
    }

    // ── Ctrl+L: блокировка/снятие блокировки (Этап 2) ───────────────────
    if (ctrl && !shift && key == LogicalKeyboardKey.keyL) {
      if (_isEditingText()) return KeyEventResult.ignored;
      _toggleLock(ref);
      return KeyEventResult.handled;
    }

    // ── Точная длина стены при рисовании (Этап 2) ───────────────────────
    // Идёт, пока есть preview-стена: цифры набирают длину, Enter завершает
    // стену с этой длиной, Backspace стирает цифру.
    if (!ctrl &&
        ref.read(activeToolProvider) == ActiveTool.wall &&
        !_isEditingText()) {
      final scene = ref.read(sceneControllerProvider);
      if (WallTool.findPreviewIndex(scene) >= 0) {
        final handled = _handleWallLengthKey(event, ref);
        if (handled) return KeyEventResult.handled;
      }
    }

    // ── F4: переключить вид План ↔ 3D ─────────────────────────────────────
    if (key == LogicalKeyboardKey.f4 && !_isEditingText()) {
      ref.read(viewModeProvider.notifier).state =
          nextViewModeOnF4(ref.read(viewModeProvider));
      return KeyEventResult.handled;
    }

    // ── F9: Easy Ease выбранных ключей таймлайна (AE) — приоритет над тяжёлым 3D ──
    if (key == LogicalKeyboardKey.f9 && toggleEaseOnSelectedKeys(ref)) {
      return KeyEventResult.handled;
    }

    // ── F9: тяжёлая сцена в 3D-виде (когда фокус в Flutter; когда фокус
    // в WebView, F9 приходит через мост как heavyKey) ───────────────────
    if (key == LogicalKeyboardKey.f9 &&
        ref.read(viewModeProvider) != ViewMode.plan) {
      ref.read(heavy3DProvider.notifier).state =
          !ref.read(heavy3DProvider);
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
        case LogicalKeyboardKey.keyP:
          // Путь актёра (Этап 4) — только в Мизансцене.
          if (ref.read(appSectionProvider) == AppSection.mise) {
            ref.read(activeToolProvider.notifier).state =
                ActiveTool.actorPath;
            return KeyEventResult.handled;
          }
          break;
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
      // Ключи таймлайна удаляются раньше объектов (AE-семантика).
      if (deleteSelectedTimelineKeys(ref)) {
        return KeyEventResult.handled;
      }
      _deleteSelected(ref);
      return KeyEventResult.handled;
    }

    // ── Escape: снять выделение (сначала ключи таймлайна) ──────────────────
    if (key == LogicalKeyboardKey.escape) {
      if (ref.read(timelineKeySelectionProvider).isNotEmpty) {
        ref.read(timelineKeySelectionProvider.notifier).state = const {};
        return KeyEventResult.handled;
      }
      ref.read(selectionControllerProvider.notifier).clearSelection();
      return KeyEventResult.handled;
    }

    // ── PageUp/PageDown: соседний ключ; Home/End: начало/конец (AE) ───────
    if (!_isEditingText()) {
      if (key == LogicalKeyboardKey.pageUp) {
        if (jumpToNeighborKey(ref, -1)) return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.pageDown) {
        if (jumpToNeighborKey(ref, 1)) return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.home) {
        ref.read(misePlaybackProvider.notifier).seek(0);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.end) {
        ref.read(misePlaybackProvider.notifier).seek(timelineEndTime(ref));
        return KeyEventResult.handled;
      }
    }

    // ── Space: Play/Pause (в Мизансцене — таймлайн мизансцены) ────────────
    if (!ctrl && !shift && key == LogicalKeyboardKey.space) {
      if (_isEditingText()) return KeyEventResult.ignored;
      if (ref.read(appSectionProvider) == AppSection.mise) {
        ref.read(misePlaybackProvider.notifier).toggle();
        return KeyEventResult.handled;
      }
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

  /// Логическая клавиша → физический код полёта (по положению, RU-раскладка ок).
  String? _flyCodeOf(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyK) return 'KeyK';
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return 'Enter';
    }
    if (key == LogicalKeyboardKey.arrowLeft) return 'ArrowLeft';
    if (key == LogicalKeyboardKey.arrowRight) return 'ArrowRight';
    if (key == LogicalKeyboardKey.arrowUp) return 'ArrowUp';
    if (key == LogicalKeyboardKey.arrowDown) return 'ArrowDown';
    if (key == LogicalKeyboardKey.pageUp) return 'PageUp';
    if (key == LogicalKeyboardKey.pageDown) return 'PageDown';
    if (key == LogicalKeyboardKey.keyP) return 'KeyP';
    if (key == LogicalKeyboardKey.keyO) return 'KeyO';
    if (key == LogicalKeyboardKey.delete) return 'Delete';
    if (key == LogicalKeyboardKey.home) return 'Home';
    if (key == LogicalKeyboardKey.end) return 'End';
    if (key == LogicalKeyboardKey.space) return 'Space';
    return null;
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

  /// Дублировать выделение одним undo, выделить копии.
  void _duplicateSelected(WidgetRef ref) {
    final selection = ref.read(selectionControllerProvider);
    if (selection.isEmpty) return;
    final current = ref.read(sceneControllerProvider);
    final (nextScene, copies) =
        duplicateSelectedObjects(current, selection.selected);
    if (copies.isEmpty) return;
    ref.read(undoManagerProvider.notifier).recordAction(current);
    ref.read(sceneControllerProvider.notifier).setState(nextScene);
    ref.read(selectionControllerProvider.notifier).selectMultiple(copies);
  }

  /// Переключить блокировку выделенных стен/проёмов/мебели.
  void _toggleLock(WidgetRef ref) {
    final selection = ref.read(selectionControllerProvider);
    if (selection.isEmpty) return;
    final current = ref.read(sceneControllerProvider);
    final next = toggleLockSelected(current, selection.selected);
    if (identical(next, current)) return;
    ref.read(undoManagerProvider.notifier).recordAction(current);
    ref.read(sceneControllerProvider.notifier).setState(next);
  }

  /// Клавиши точного ввода длины стены. True — клавиша обработана здесь.
  bool _handleWallLengthKey(KeyEvent event, WidgetRef ref) {
    final key = event.logicalKey;
    var buffer = ref.read(wallLengthInputProvider) ?? '';

    String? digit;
    switch (key) {
      case LogicalKeyboardKey.digit0:
      case LogicalKeyboardKey.numpad0:
        digit = '0';
      case LogicalKeyboardKey.digit1:
      case LogicalKeyboardKey.numpad1:
        digit = '1';
      case LogicalKeyboardKey.digit2:
      case LogicalKeyboardKey.numpad2:
        digit = '2';
      case LogicalKeyboardKey.digit3:
      case LogicalKeyboardKey.numpad3:
        digit = '3';
      case LogicalKeyboardKey.digit4:
      case LogicalKeyboardKey.numpad4:
        digit = '4';
      case LogicalKeyboardKey.digit5:
      case LogicalKeyboardKey.numpad5:
        digit = '5';
      case LogicalKeyboardKey.digit6:
      case LogicalKeyboardKey.numpad6:
        digit = '6';
      case LogicalKeyboardKey.digit7:
      case LogicalKeyboardKey.numpad7:
        digit = '7';
      case LogicalKeyboardKey.digit8:
      case LogicalKeyboardKey.numpad8:
        digit = '8';
      case LogicalKeyboardKey.digit9:
      case LogicalKeyboardKey.numpad9:
        digit = '9';
      case LogicalKeyboardKey.period:
      case LogicalKeyboardKey.numpadDecimal:
      case LogicalKeyboardKey.comma:
        digit = buffer.contains('.') ? null : '.';
      default:
        break;
    }

    if (digit != null) {
      buffer += digit;
      ref.read(wallLengthInputProvider.notifier).state = buffer;
      final len = double.tryParse(buffer);
      if (len != null && len > 0) {
        ref.read(sceneControllerProvider.notifier).update(
            (s) => WallTool.setPreviewLength(s, len));
      }
      return true;
    }

    if (key == LogicalKeyboardKey.backspace) {
      if (buffer.isEmpty) return false;
      buffer = buffer.substring(0, buffer.length - 1);
      ref.read(wallLengthInputProvider.notifier).state =
          buffer.isEmpty ? null : buffer;
      return true;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      final len = double.tryParse(buffer);
      if (len == null || len <= 0) return buffer.isNotEmpty;
      final current = ref.read(sceneControllerProvider);
      final previewIdx = WallTool.findPreviewIndex(current);
      if (previewIdx < 0) return true;
      // Один undo на рисование целиком: снимок — сцена без preview-стены.
      final before = current.removeWallAt(previewIdx);
      ref.read(undoManagerProvider.notifier).recordAction(before);
      ref.read(sceneControllerProvider.notifier).update((s) {
        final withLen = WallTool.setPreviewLength(s, len);
        return WallTool.finalizePreview(withLen, const Uuid().v4());
      });
      ref.read(wallLengthInputProvider.notifier).state = null;
      return true;
    }

    // Пока длина набирается, прочие печатные клавиши не переключают инструменты.
    return buffer.isNotEmpty;
  }

  /// Удалить все выбранные объекты из сцены.
  void _deleteSelected(WidgetRef ref) {
    final selection = ref.read(selectionControllerProvider);
    if (selection.isEmpty) return;

    final current = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(current);

    ref.read(sceneControllerProvider.notifier).update(
          (scene) => deleteSelectedObjects(scene, selection.selected),
        );

    ref.read(selectionControllerProvider.notifier).clearSelection();
  }
}
