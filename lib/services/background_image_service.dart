import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'scene_controller.dart';
import 'undo_manager.dart';

/// Сервис импорта и управления фоновым изображением.
///
/// Реализует требования:
/// - 4.1: Импорт JPG/PNG через файловый диалог
/// - 4.2: Загрузка изображения в состояние сцены
class BackgroundImageService {
  final Ref _ref;

  BackgroundImageService(this._ref);

  /// Открыть диалог выбора файла и импортировать изображение.
  Future<bool> importImage() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'],
      dialogTitle: 'Выбрать фоновое изображение',
    );

    if (result == null || result.files.isEmpty) return false;

    final path = result.files.first.path;
    if (path == null) return false;

    // Проверяем что файл существует
    if (!File(path).existsSync()) return false;

    // Записываем в историю undo
    final currentScene = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(currentScene);

    // Обновляем сцену
    _ref.read(sceneControllerProvider.notifier).update(
          (s) => s.setBackgroundImage(path: path),
        );

    return true;
  }

  /// Удалить фоновое изображение.
  void removeImage() {
    final currentScene = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(currentScene);
    _ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.removeBackgroundImage());
  }
}

/// Провайдер сервиса фонового изображения.
final backgroundImageServiceProvider = Provider<BackgroundImageService>(
  (ref) => BackgroundImageService(ref),
);

/// Провайдер загруженного изображения (кэш).
final backgroundImageProvider = StateProvider<ui.Image?>((ref) => null);
