import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../models/scene_state.dart';
import '../scene_controller.dart';

/// Базовый интерфейс для всех инструментов редактора.
///
/// Каждый инструмент обрабатывает события указателя и изменяет сцену
/// через [SceneController].
abstract class Tool {
  const Tool();

  /// Название инструмента для отображения в UI
  String get name;

  /// Иконка инструмента
  IconData get icon;

  /// Курсор мыши при активном инструменте
  MouseCursor get cursor => SystemMouseCursors.precise;

  /// Нажатие кнопки мыши / начало касания
  void onPointerDown(PointerDownEvent event, ToolContext context) {}

  /// Движение указателя
  void onPointerMove(PointerMoveEvent event, ToolContext context) {}

  /// Отпускание кнопки мыши / конец касания
  void onPointerUp(PointerUpEvent event, ToolContext context) {}

  /// Отмена жеста
  void onPointerCancel(PointerCancelEvent event, ToolContext context) {}

  /// Scroll/wheel event (for rotation, zoom, etc.)
  void onPointerSignal(PointerSignalEvent event, ToolContext context) {}

  /// Нажатие клавиши (для горячих клавиш)
  void onKeyDown(KeyEvent event, ToolContext context) {}
}

/// Контекст, передаваемый инструменту при обработке событий.
class ToolContext {
  /// Текущее состояние сцены
  final SceneState scene;

  /// Функция обновления сцены
  final void Function(SceneState newScene) updateScene;

  /// Размер холста в пикселях
  final Size canvasSize;

  /// Функция конвертации экранных координат в мировые (метры)
  final Offset Function(Offset screenPoint) screenToWorld;

  /// Функция конвертации мировых координат в экранные
  final Offset Function(Offset worldPoint) worldToScreen;

  /// Optional callback called when a new object is placed.
  /// [objectId] — id of the placed object, [objectType] — 'fixture'|'camera'|'actor'
  final void Function(String objectId, String objectType)? onObjectPlaced;

  const ToolContext({
    required this.scene,
    required this.updateScene,
    required this.canvasSize,
    required this.screenToWorld,
    required this.worldToScreen,
    this.onObjectPlaced,
  });
}
