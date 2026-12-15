/// Аниматик из камеры кадра (Фаза A, PROMPT_ANIMATIC_SEEDANCE §2):
/// детерминированный покадровый рендер из живого 3D-вида (камера кадра,
/// траектория, позы актёров, свет по ключам) → PNG-последовательность →
/// ffmpeg MP4. Без ffmpeg кадры сохраняются PNG-последовательностью.
/// Отмена — между кадрами; ошибка честная, файл не появляется частично.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/project/shot.dart';
import 'shot_controller.dart';

/// Покадровый захват из 3D-вида: выставляет время/камеру/позы/свет и
/// возвращает PNG. Регистрирует живой View3DWidget по готовности;
/// null в [animaticCaptureFnProvider] — вид не смонтирован.
typedef AnimaticCaptureFn = Future<Uint8List?> Function({
  required double time,
  required Shot shot,
  required int width,
  required int height,
  required bool fixturesVisible,
  String? overlayLabel,
  String? overlaySubtitle,
});

final animaticCaptureFnProvider =
    StateProvider<AnimaticCaptureFn?>((ref) => null);

/// Область аниматика: один кадр, сцена или весь проект.
enum AnimaticScope { shot, scene, project }

/// Настройки аниматика (Фаза A: 720p/1080p, 24 fps по умолчанию,
/// формат кадра — из настроек кадра; оверлеи и приборы — по умолчанию выкл).
class AnimaticSettings {
  final int widthPx;
  final double fps;
  final bool showShotLabel;
  final bool showSubtitles;
  final bool showFixtures;
  final double pauseBetweenShots;
  final String? ffmpegPath;
  final int crf;

  const AnimaticSettings({
    this.widthPx = 1280,
    this.fps = 24,
    this.showShotLabel = false,
    this.showSubtitles = false,
    this.showFixtures = false,
    this.pauseBetweenShots = 0,
    this.ffmpegPath,
    this.crf = 18,
  });
}

/// Один кадр выходного видео: откуда снимать и на какое время ставить сцену.
class AnimaticFrameSpec {
  final Shot shot;
  final double time;
  final bool isPauseDuplicate;

  const AnimaticFrameSpec({
    required this.shot,
    required this.time,
    this.isPauseDuplicate = false,
  });
}

/// Результат экспорта аниматика.
class AnimaticExportResult {
  final bool success;
  final String? outputPath;
  final bool isPngSequence;
  final String? errorMessage;

  const AnimaticExportResult({
    required this.success,
    this.outputPath,
    this.isPngSequence = false,
    this.errorMessage,
  });

  const AnimaticExportResult.failure(String message)
      : success = false,
        outputPath = null,
        isPngSequence = false,
        errorMessage = message;
}

/// Кадры области аниматика в порядке раскадровки.
List<Shot> selectAnimaticShots(
  ProjectStructure structure,
  AnimaticScope scope, {
  String? shotId,
  String? sceneId,
}) {
  switch (scope) {
    case AnimaticScope.shot:
      for (final scene in structure.scenes) {
        for (final shot in scene.shots) {
          if (shot.id == shotId) return [shot];
        }
      }
      return const [];
    case AnimaticScope.scene:
      final scene = structure.scenes.where((s) => s.id == sceneId).firstOrNull;
      return scene?.shots ?? const [];
    case AnimaticScope.project:
      return [
        for (final scene in structure.scenes) ...scene.shots,
      ];
  }
}

/// План кадров: `round(duration*fps)` на кадр, паузы между кадрами —
/// дубли последнего кадра предыдущего (картинка замирает).
List<AnimaticFrameSpec> buildAnimaticFramePlan(
  List<Shot> shots, {
  required double fps,
  required double pauseBetweenShots,
}) {
  final specs = <AnimaticFrameSpec>[];
  for (var i = 0; i < shots.length; i++) {
    final shot = shots[i];
    final count = (shot.durationSeconds * fps).round().clamp(1, 1 << 20);
    for (var k = 0; k < count; k++) {
      specs.add(AnimaticFrameSpec(
          shot: shot, time: shot.miseStart + k / fps));
    }
    if (i < shots.length - 1 && pauseBetweenShots > 0) {
      final pauseFrames = (pauseBetweenShots * fps).round();
      for (var k = 0; k < pauseFrames; k++) {
        specs.add(AnimaticFrameSpec(
          shot: shot,
          time: shot.miseStart + shot.durationSeconds,
          isPauseDuplicate: true,
        ));
      }
    }
  }
  return specs;
}

/// Таймкод `мм:сс:кк` локального времени кадра.
String animaticTimecode(double tLocal, double fps) {
  final t = tLocal.clamp(0, 360000);
  final totalFrames = (t * fps).round();
  final ff = totalFrames % fps.round();
  final totalSeconds = totalFrames ~/ fps.round();
  final ss = totalSeconds % 60;
  final mm = totalSeconds ~/ 60;
  String pad(int v) => v.toString().padLeft(2, '0');
  return '${pad(mm)}:${pad(ss)}:${pad(ff)}';
}

/// Аргументы ffmpeg для сборки MP4 из PNG-последовательности (чистая функция).
List<String> buildFfmpegArgs({
  required String framesDir,
  required String outputPath,
  required double fps,
  required int crf,
}) =>
    [
      '-y',
      '-framerate',
      fps.toStringAsFixed(3),
      '-i',
      '$framesDir/frame_%06d.png',
      '-c:v',
      'libx264',
      '-pix_fmt',
      'yuv420p',
      '-crf',
      crf.toString(),
      '-movflags',
      '+faststart',
      outputPath,
    ];

/// Найти ffmpeg: явный путь из настроек, рядом с exe, затем PATH.
Future<String?> findFfmpegExecutable(String? overridePath) async {
  if (overridePath != null && overridePath.isNotEmpty) {
    return await File(overridePath).exists() ? overridePath : null;
  }
  try {
    final exeDir = File(Platform.resolvedExecutable).parent;
    final bundled = File('${exeDir.path}${Platform.pathSeparator}ffmpeg.exe');
    if (await bundled.exists()) return bundled.path;
  } catch (_) {}
  try {
    final result = await Process.run('where', ['ffmpeg']);
    if (result.exitCode == 0) {
      final lines = result.stdout.toString().trim().split('\n');
      if (lines.isNotEmpty && lines.first.trim().isNotEmpty) {
        return lines.first.trim();
      }
    }
  } catch (_) {}
  try {
    final test = await Process.run('ffmpeg', ['-version']);
    if (test.exitCode == 0) return 'ffmpeg';
  } catch (_) {}
  return null;
}

/// Экспорт аниматика по списку кадров [shots] (порядок = порядок видео).
Future<AnimaticExportResult> exportAnimatic({
  required List<Shot> shots,
  required AnimaticCaptureFn? capture,
  required AnimaticSettings settings,
  required String outputPath,
  void Function(int current, int total)? onProgress,
  bool Function()? shouldCancel,
  Directory? tempParentDir,
}) async {
  if (shots.isEmpty) {
    return const AnimaticExportResult.failure(
        'Нет кадров для аниматика. Сначала создайте кадры в раскадровке.');
  }
  if (capture == null) {
    return const AnimaticExportResult.failure(
        '3D-вид не готов: откройте раздел «Раскадровка» с видом 3D, '
        'дождитесь загрузки сцены и повторите экспорт.');
  }
  final plan = buildAnimaticFramePlan(
    shots,
    fps: settings.fps,
    pauseBetweenShots: settings.pauseBetweenShots,
  );
  if (plan.isEmpty) {
    return const AnimaticExportResult.failure('Пустой план кадров аниматика.');
  }

  final ffmpeg = await findFfmpegExecutable(settings.ffmpegPath);
  final keepFrames = ffmpeg == null;
  final Directory framesDir;
  if (keepFrames) {
    final base = outputPath.replaceFirst(RegExp(r'\.[^./\\]+$'), '');
    framesDir = Directory('${base}_frames');
    await framesDir.create(recursive: true);
    // Старые кадры прошлого запуска не должны попасть в последовательность.
    await for (final e in framesDir.list()) {
      if (e is File && e.path.endsWith('.png')) await e.delete();
    }
  } else {
    final baseDir = tempParentDir ?? await getTemporaryDirectory();
    framesDir = Directory(
        '${baseDir.path}/animatic_${DateTime.now().millisecondsSinceEpoch}');
    await framesDir.create(recursive: true);
  }
  var keep = false;

  try {
    for (var i = 0; i < plan.length; i++) {
      if (shouldCancel?.call() ?? false) {
        return const AnimaticExportResult.failure(
            'Экспорт аниматика отменён пользователем.');
      }
      final spec = plan[i];
      final shot = spec.shot;
      final aspect = shotAspectFromFormat(shot.format);
      var w = settings.widthPx;
      var h = (w / aspect).round();
      if (w.isOdd) w -= 1;
      if (h.isOdd) h -= 1;
      if (h < 2) h = 2;
      final local = (spec.time - shot.miseStart).clamp(0.0, 360000.0);
      final label = settings.showShotLabel
          ? 'Кадр ${shot.number} · ${animaticTimecode(local, settings.fps)}'
          : null;
      String? subtitle;
      if (settings.showSubtitles) {
        final lines = [
          for (final r in shot.sceneState.replicas)
            if (local >= r.start && local < r.end)
              r.characterName.trim().isEmpty
                  ? r.text.trim()
                  : '${r.characterName.trim()}: ${r.text.trim()}',
        ].where((l) => l.isNotEmpty).toList();
        if (lines.isNotEmpty) subtitle = lines.join(' ');
      }
      // Повторы одиночного кадра: захват из живого WebView может спорадически
      // не ответить вовремя (GC/парсинг GLB) — кадр не повод ронять экспорт.
      Uint8List? bytes;
      for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
        bytes = await capture(
          time: spec.time,
          shot: shot,
          width: w,
          height: h,
          fixturesVisible: settings.showFixtures,
          overlayLabel: label,
          overlaySubtitle: subtitle,
        );
        if (bytes == null && attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
      }
      if (bytes == null) {
        return AnimaticExportResult.failure(
            'Кадр ${i + 1} из ${plan.length} не получен от 3D-вида. '
            'Экспорт остановлен, файл не создан.');
      }
      final name = 'frame_${i.toString().padLeft(6, '0')}.png';
      await File('${framesDir.path}/$name').writeAsBytes(bytes, flush: true);
      onProgress?.call(i + 1, plan.length);
    }

    if (ffmpeg == null) {
      keep = true;
      return AnimaticExportResult(
        success: true,
        outputPath: framesDir.path,
        isPngSequence: true,
        errorMessage: 'ffmpeg не найден в PATH и не указан в настройках — '
            'сохранена PNG-последовательность кадров (${plan.length} шт.) '
            'в папку ${framesDir.path}. Установите ffmpeg, чтобы получить MP4.',
      );
    }

    final args = buildFfmpegArgs(
      framesDir: framesDir.path,
      outputPath: outputPath,
      fps: settings.fps,
      crf: settings.crf,
    );
    final result = await Process.run(ffmpeg, args);
    if (result.exitCode != 0) {
      final stderr = result.stderr.toString();
      final tail =
          stderr.length > 600 ? stderr.substring(stderr.length - 600) : stderr;
      return AnimaticExportResult.failure(
          'ffmpeg завершился с ошибкой (код ${result.exitCode}):\n$tail');
    }
    return AnimaticExportResult(success: true, outputPath: outputPath);
  } catch (e) {
    return AnimaticExportResult.failure('Ошибка экспорта аниматика: $e');
  } finally {
    if (!keep) {
      try {
        await framesDir.delete(recursive: true);
      } catch (_) {}
    }
  }
}
