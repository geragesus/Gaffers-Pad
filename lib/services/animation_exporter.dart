import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/animation/keyframe.dart';
import '../models/scene_state.dart';
import '../views/canvas/canvas_painter.dart';
import '../views/canvas/canvas_state.dart';

/// Настройки экспорта анимации в видео.
class AnimationExportSettings {
  /// Разрешение видео.
  final AnimationResolution resolution;

  /// Частота кадров.
  final AnimationFrameRate frameRate;

  /// Длительность анимации в секундах.
  final double duration;

  /// Уровень качества видео.
  final AnimationQuality quality;

  const AnimationExportSettings({
    this.resolution = AnimationResolution.hd1080,
    this.frameRate = AnimationFrameRate.fps24,
    this.duration = 10.0,
    this.quality = AnimationQuality.medium,
  });

  /// Ширина кадра в пикселях (Req 60.3).
  int get widthPx {
    switch (resolution) {
      case AnimationResolution.hd720:
        return 1280;
      case AnimationResolution.hd1080:
        return 1920;
      case AnimationResolution.uhd4k:
        return 3840;
    }
  }

  /// Высота кадра в пикселях (Req 60.3).
  int get heightPx {
    switch (resolution) {
      case AnimationResolution.hd720:
        return 720;
      case AnimationResolution.hd1080:
        return 1080;
      case AnimationResolution.uhd4k:
        return 2160;
    }
  }

  /// Частота кадров в секунду (Req 60.4).
  double get fps {
    switch (frameRate) {
      case AnimationFrameRate.fps24:
        return 24.0;
      case AnimationFrameRate.fps25:
        return 25.0;
      case AnimationFrameRate.fps30:
        return 30.0;
      case AnimationFrameRate.fps60:
        return 60.0;
    }
  }

  /// Значение CRF для ffmpeg (ниже = лучше качество).
  int get ffmpegCrf {
    switch (quality) {
      case AnimationQuality.low:
        return 35;
      case AnimationQuality.medium:
        return 23;
      case AnimationQuality.high:
        return 15;
    }
  }

  /// Общее количество кадров.
  int get totalFrames => (duration * fps).round();
}

/// Разрешение видео (Requirement 60.3).
enum AnimationResolution {
  /// 1280×720
  hd720,

  /// 1920×1080
  hd1080,

  /// 3840×2160
  uhd4k;

  /// Отображаемое название.
  String get label {
    switch (this) {
      case hd720:
        return '720p (1280×720)';
      case hd1080:
        return '1080p (1920×1080)';
      case uhd4k:
        return '4K (3840×2160)';
    }
  }
}

/// Частота кадров видео (Requirement 60.4).
enum AnimationFrameRate {
  fps24,
  fps25,
  fps30,
  fps60;

  /// Отображаемое название.
  String get label {
    switch (this) {
      case fps24:
        return '24 fps';
      case fps25:
        return '25 fps';
      case fps30:
        return '30 fps';
      case fps60:
        return '60 fps';
    }
  }
}

/// Уровень качества видео.
enum AnimationQuality {
  low,
  medium,
  high;

  /// Отображаемое название.
  String get label {
    switch (this) {
      case low:
        return 'Низкое';
      case medium:
        return 'Среднее';
      case high:
        return 'Высокое';
    }
  }
}

/// Результат экспорта.
class AnimationExportResult {
  /// Успешно ли завершён экспорт.
  final bool success;

  /// Путь к выходному файлу (при успехе).
  final String? outputPath;

  /// Сообщение об ошибке (при неудаче).
  final String? errorMessage;

  /// Успешный результат.
  const AnimationExportResult.success(String path)
      : success = true,
        outputPath = path,
        errorMessage = null;

  /// Неудачный результат с сообщением об ошибке.
  const AnimationExportResult.failure(String message)
      : success = false,
        outputPath = null,
        errorMessage = message;
}

/// Экспортёр анимации в MP4.
///
/// Реализует требования:
/// - 60.1: Рендеринг всех кадров анимации с заданной частотой
/// - 60.2: Кодирование кадров в MP4 с помощью ffmpeg
class AnimationExporter {
  /// Экспортировать анимацию в MP4.
  ///
  /// [animation] — анимация сцены с треками и ключевыми кадрами.
  /// [baseScene] — базовое состояние сцены.
  /// [settings] — настройки экспорта (разрешение, fps, длительность, качество).
  /// [outputPath] — путь для записи MP4.
  /// [onProgress] — callback с прогрессом: (текущий кадр, всего кадров).
  Future<AnimationExportResult> export({
    required SceneAnimation animation,
    required SceneState baseScene,
    required AnimationExportSettings settings,
    required String outputPath,
    void Function(int current, int total)? onProgress,
  }) async {
    final totalFrames = settings.totalFrames;
    if (totalFrames <= 0) {
      return const AnimationExportResult.failure(
          'Длительность анимации должна быть больше 0');
    }

    // Создаём временную директорию для PNG-кадров
    final tempDir = await getTemporaryDirectory();
    final framesDir = Directory(
      '${tempDir.path}/anim_export_${DateTime.now().millisecondsSinceEpoch}',
    );
    await framesDir.create(recursive: true);

    try {
      // Рендерим каждый кадр (Req 60.1)
      for (var frame = 0; frame < totalFrames; frame++) {
        final time = frame / settings.fps;

        // Вычисляем состояние сцены в заданный момент времени
        final sceneAtTime = _computeSceneAtTime(
          baseScene: baseScene,
          animation: animation,
          time: time,
        );

        // Рендерим кадр в PNG
        final pngBytes = await _renderFrame(
          scene: sceneAtTime,
          width: settings.widthPx,
          height: settings.heightPx,
        );

        // Сохраняем кадр с нумерованным именем (шаблон для ffmpeg)
        final frameName = 'frame_${frame.toString().padLeft(6, '0')}.png';
        final frameFile = File('${framesDir.path}/$frameName');
        await frameFile.writeAsBytes(pngBytes);

        onProgress?.call(frame + 1, totalFrames);
      }

      // Кодируем кадры в MP4 с помощью ffmpeg (Req 60.2)
      final ffmpegResult = await _encodeWithFfmpeg(
        framesDir: framesDir,
        outputPath: outputPath,
        fps: settings.fps,
        crf: settings.ffmpegCrf,
      );

      return ffmpegResult;
    } catch (e) {
      return AnimationExportResult.failure('Ошибка экспорта: $e');
    } finally {
      // Очищаем временные файлы
      try {
        await framesDir.delete(recursive: true);
      } catch (_) {
        // Игнорируем ошибки очистки
      }
    }
  }

  // ── Вычисление состояния сцены ─────────────────────────────────────────

  /// Вычислить состояние сцены в заданный момент времени.
  SceneState _computeSceneAtTime({
    required SceneState baseScene,
    required SceneAnimation animation,
    required double time,
  }) {
    var updatedScene = baseScene;
    for (final track in animation.tracks) {
      final value = _interpolate(track, time);
      if (value == null) continue;
      updatedScene = _applyTrackValue(updatedScene, track, value);
    }
    return updatedScene;
  }

  /// Интерполировать значение трека в момент [time].
  double? _interpolate(AnimationTrack track, double time) {
    if (track.keyframes.isEmpty) return null;
    if (track.keyframes.length == 1) return track.keyframes.first.value;

    Keyframe? prev;
    Keyframe? next;

    for (final kf in track.keyframes) {
      if (kf.time <= time) prev = kf;
      if (kf.time > time && next == null) next = kf;
    }

    if (prev == null) return track.keyframes.first.value;
    if (next == null) return track.keyframes.last.value;

    final span = next.time - prev.time;
    if (span < 1e-9) return prev.value;
    final t = (time - prev.time) / span;
    final easedT = _applyEasing(t, prev.interpolation);
    return prev.value + (next.value - prev.value) * easedT;
  }

  double _applyEasing(double t, InterpolationType type) {
    switch (type) {
      case InterpolationType.linear:
        return t;
      case InterpolationType.easeIn:
        return t * t;
      case InterpolationType.easeOut:
        return 1 - (1 - t) * (1 - t);
      case InterpolationType.easeInOut:
        return t < 0.5 ? 2 * t * t : 1 - math.pow(-2 * t + 2, 2) / 2;
      case InterpolationType.step:
        return t < 1.0 ? 0.0 : 1.0;
    }
  }

  /// Применить значение трека к сцене.
  SceneState _applyTrackValue(
      SceneState scene, AnimationTrack track, double value) {
    final fixtureIdx = scene.fixtures.indexWhere((f) => f.id == track.objectId);
    if (fixtureIdx >= 0) {
      final fixture = scene.fixtures[fixtureIdx];
      switch (track.property) {
        case 'power':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(power: value.clamp(0.0, 1.0)));
        case 'rotation':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(rotation: value));
        case 'tilt':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(tilt: value));
        case 'position.x':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(x: value)));
        case 'position.y':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(y: value)));
        case 'position.z':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(z: value)));
      }
    }
    return scene;
  }

  // ── Рендеринг кадра ────────────────────────────────────────────────────

  /// Рендерить один кадр анимации в PNG-байты.
  ///
  /// Использует CanvasPainter для off-screen рендеринга сцены.
  Future<Uint8List> _renderFrame({
    required SceneState scene,
    required int width,
    required int height,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    // Подбираем zoom так, чтобы 20 метров сцены помещалось по ширине кадра.
    // Базовый масштаб: 100 px/m при zoom=1.0.
    const ppm = 100.0;
    const targetSceneWidth = 20.0; // метров
    final zoom = width / (targetSceneWidth * ppm);

    final viewport = CanvasViewport(zoom: zoom);
    final painter = CanvasPainter(
      viewport: viewport,
      scene: scene,
    );

    painter.paint(canvas, Size(width.toDouble(), height.toDouble()));

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    if (byteData == null) {
      throw StateError('Не удалось закодировать кадр в PNG');
    }

    return byteData.buffer.asUint8List();
  }

  // ── Кодирование ffmpeg ─────────────────────────────────────────────────

  /// Кодировать PNG-кадры в MP4 с помощью ffmpeg (Req 60.2).
  Future<AnimationExportResult> _encodeWithFfmpeg({
    required Directory framesDir,
    required String outputPath,
    required double fps,
    required int crf,
  }) async {
    final ffmpegPath = await _findFfmpeg();
    if (ffmpegPath == null) {
      return const AnimationExportResult.failure(
        'ffmpeg не найден. Установите ffmpeg и убедитесь, что он доступен '
        'в PATH, или поместите ffmpeg.exe рядом с приложением.',
      );
    }

    final inputPattern = '${framesDir.path}/frame_%06d.png';
    final fpsStr = fps.toStringAsFixed(3);

    final args = [
      '-y', // Перезаписать без подтверждения
      '-framerate', fpsStr, // Входная частота кадров
      '-i', inputPattern, // Входной паттерн кадров
      '-c:v', 'libx264', // Кодек H.264
      '-pix_fmt', 'yuv420p', // Совместимый пиксельный формат
      '-crf', crf.toString(), // Качество (Constant Rate Factor)
      '-movflags', '+faststart', // Для веб-совместимости
      outputPath,
    ];

    try {
      final result = await Process.run(ffmpegPath, args);

      if (result.exitCode != 0) {
        final stderr = result.stderr.toString();
        return AnimationExportResult.failure(
          'ffmpeg завершился с ошибкой (код ${result.exitCode}):\n$stderr',
        );
      }

      return AnimationExportResult.success(outputPath);
    } on ProcessException catch (e) {
      return AnimationExportResult.failure(
        'Ошибка запуска ffmpeg: ${e.message}',
      );
    }
  }

  /// Найти путь к ffmpeg.
  ///
  /// Ищет сначала рядом с исполняемым файлом приложения, затем в PATH.
  Future<String?> _findFfmpeg() async {
    // 1. Рядом с exe (для бандлованного ffmpeg)
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final bundled = File('${exeDir.path}${Platform.pathSeparator}ffmpeg.exe');
      if (await bundled.exists()) return bundled.path;
    } catch (_) {
      // Не удалось получить путь к exe
    }

    // 2. В PATH через where (Windows)
    try {
      final result = await Process.run('where', ['ffmpeg']);
      if (result.exitCode == 0) {
        final lines = result.stdout.toString().trim().split('\n');
        if (lines.isNotEmpty) {
          final path = lines.first.trim();
          if (path.isNotEmpty) return path;
        }
      }
    } catch (_) {
      // where не сработал
    }

    // 3. Просто "ffmpeg" — пусть ОС ищет в PATH
    try {
      final test = await Process.run('ffmpeg', ['-version']);
      if (test.exitCode == 0) return 'ffmpeg';
    } catch (_) {
      // ffmpeg не найден
    }

    return null;
  }
}

/// Провайдер экспортёра анимации.
final animationExporterProvider =
    Provider<AnimationExporter>((_) => AnimationExporter());
