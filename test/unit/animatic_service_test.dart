/// Фаза A аниматика: план кадров, таймкод, команда ffmpeg, экспорт
/// с фейк-захватом (настоящий ffmpeg, если найден), отмена, PNG-режим.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/animatic_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

Shot _shot(String id, String number, double miseStart, double duration) =>
    Shot(
      id: id,
      number: number,
      miseStart: miseStart,
      durationSeconds: duration,
      sceneState: SceneState.empty(),
    );

ProjectStructure _structure() => ProjectStructure(
      scenes: [
        SceneItem(id: 's1', name: 'Сцена 1', shots: [
          _shot('a', '1', 0, 2),
          _shot('b', '2', 2, 1),
        ]),
        SceneItem(id: 's2', name: 'Сцена 2', shots: [
          _shot('c', '3', 0, 1.5),
        ]),
      ],
      currentSceneId: 's1',
      currentShotId: 'a',
    );

Future<Uint8List> _solidPng(int w, int h) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF336699),
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  test('план кадров: round(duration*fps), паузы дублями конца кадра', () {
    final shots = [
      _shot('a', '1', 0, 2),
      _shot('b', '2', 2, 1),
    ];
    final plan = buildAnimaticFramePlan(shots, fps: 24, pauseBetweenShots: 0.5);
    expect(plan, hasLength(48 + 12 + 24));
    expect(plan.first.time, 0);
    expect(plan[47].time, closeTo(47 / 24, 0.0001));
    expect(plan[48].isPauseDuplicate, isTrue);
    expect(plan[48].time, 2.0);
    expect(plan[60].shot.id, 'b');
    expect(plan[60].time, 2.0);
    expect(plan.last.time, closeTo(2 + 23 / 24, 0.0001));
  });

  test('таймкод мм:сс:кк', () {
    expect(animaticTimecode(0, 24), '00:00:00');
    expect(animaticTimecode(3.5, 24), '00:03:12');
    expect(animaticTimecode(65, 24), '01:05:00');
  });

  test('области: кадр / сцена / проект', () {
    final s = _structure();
    expect(
        selectAnimaticShots(s, AnimaticScope.shot, shotId: 'b').single.id, 'b');
    expect(
        selectAnimaticShots(s, AnimaticScope.scene, sceneId: 's1')
            .map((e) => e.id),
        ['a', 'b']);
    expect(selectAnimaticShots(s, AnimaticScope.project).map((e) => e.id),
        ['a', 'b', 'c']);
    expect(selectAnimaticShots(s, AnimaticScope.shot, shotId: 'нет'), isEmpty);
  });

  test('команда ffmpeg собирается верно', () {
    final args = buildFfmpegArgs(
        framesDir: '/tmp/f', outputPath: '/tmp/o.mp4', fps: 24, crf: 18);
    expect(args, containsAllInOrder(['-framerate', '24.000']));
    expect(args.join(' '), contains('frame_%06d.png'));
    expect(args, containsAllInOrder(['-c:v', 'libx264']));
    expect(args.last, '/tmp/o.mp4');
  });

  group('экспорт', () {
    late Directory tmp;
    late Uint8List png;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_animatic_');
      png = await _solidPng(64, 36);
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    Future<Uint8List?> fakeCapture({
      required double time,
      required Shot shot,
      required int width,
      required int height,
      required bool fixturesVisible,
      String? overlayLabel,
      String? overlaySubtitle,
    }) async =>
        png;

    test('capture == null — честный отказ', () async {
      final result = await exportAnimatic(
        shots: [_shot('a', '1', 0, 1)],
        capture: null,
        settings: const AnimaticSettings(widthPx: 64),
        outputPath: '${tmp.path}/a.mp4',
      );
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('3D-вид не готов'));
    });

    test('MP4 собирается настоящим ffmpeg, длительность совпадает', () async {
      final ffmpeg = await findFfmpegExecutable(null);
      if (ffmpeg == null) {
        markTestSkipped('ffmpeg не найден в окружении');
        return;
      }
      final out = '${tmp.path}/anim.mp4';
      final result = await exportAnimatic(
        shots: [_shot('a', '1', 0, 0.5)],
        capture: fakeCapture,
        settings: const AnimaticSettings(widthPx: 64, fps: 24),
        outputPath: out,
        tempParentDir: tmp,
      );
      expect(result.success, isTrue, reason: result.errorMessage ?? '');
      expect(await File(out).exists(), isTrue);
      expect(await File(out).length(), greaterThan(1000));

      try {
        final probe = await Process.run('ffprobe', [
          '-v', 'error', '-show_entries', 'format=duration',
          '-of', 'csv=p=0', out,
        ]);
        if (probe.exitCode == 0) {
          final dur = double.tryParse(probe.stdout.toString().trim());
          expect(dur, isNotNull);
          expect(dur!, closeTo(0.5, 0.2));
        }
      } catch (_) {
        // ffprobe недоступен — длительность не проверяем.
      }
    });

    test('отмена между кадрами: файл не появляется', () async {
      var calls = 0;
      Future<Uint8List?> counting({
        required double time,
        required Shot shot,
        required int width,
        required int height,
        required bool fixturesVisible,
        String? overlayLabel,
        String? overlaySubtitle,
      }) async {
        calls++;
        return png;
      }

      final out = '${tmp.path}/cancelled.mp4';
      final result = await exportAnimatic(
        shots: [_shot('a', '1', 0, 2)],
        capture: counting,
        settings: const AnimaticSettings(widthPx: 64, fps: 24),
        outputPath: out,
        shouldCancel: () => calls >= 3,
        tempParentDir: tmp,
      );
      expect(result.success, isFalse);
      expect(result.errorMessage, contains('отменён'));
      expect(await File(out).exists(), isFalse);
    });

    test('без ffmpeg — PNG-последовательность рядом с выходом', () async {
      final out = '${tmp.path}/anim.mp4';
      final result = await exportAnimatic(
        shots: [_shot('a', '1', 0, 0.5)],
        capture: fakeCapture,
        settings: const AnimaticSettings(
          widthPx: 64,
          fps: 24,
          ffmpegPath: '/nonexistent/ffmpeg-x.exe',
        ),
        outputPath: out,
      );
      expect(result.success, isTrue);
      expect(result.isPngSequence, isTrue);
      final dir = Directory(result.outputPath!);
      expect(await dir.exists(), isTrue);
      final frames =
          dir.listSync().where((e) => e.path.endsWith('.png')).toList();
      expect(frames, hasLength(12));
      expect(await File(out).exists(), isFalse);
    });
  });
}
