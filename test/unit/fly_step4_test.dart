/// Шаг 4: логика полёта — классификация клавиш, сэмплы траектории камеры,
/// исполнение K/Enter/стрелок через ShotController в общей истории.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/services/camera_path.dart';
import 'package:gaffers_pad/services/fly_state.dart';
import 'package:gaffers_pad/services/mise_playback.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';

void main() {
  group('decideFlyKey', () {
    test('все клавиши полёта классифицируются', () {
      expect(decideFlyKey('KeyK'), FlyEffect.createPoint);
      expect(decideFlyKey('Enter'), FlyEffect.createNextShot);
      expect(decideFlyKey('NumpadEnter'), FlyEffect.createNextShot);
      expect(decideFlyKey('ArrowLeft'), FlyEffect.seekDelta);
      expect(decideFlyKey('ArrowUp'), FlyEffect.prevPoint);
      expect(decideFlyKey('ArrowDown'), FlyEffect.nextPoint);
      expect(decideFlyKey('PageUp'), FlyEffect.prevShot);
      expect(decideFlyKey('PageDown'), FlyEffect.nextShot);
      expect(decideFlyKey('Space'), FlyEffect.togglePlay);
      expect(decideFlyKey('KeyP'), FlyEffect.togglePlay);
      expect(decideFlyKey('KeyO'), FlyEffect.playReverse);
      expect(decideFlyKey('Delete'), FlyEffect.deleteNearestPoint);
      expect(decideFlyKey('KeyW'), FlyEffect.none);
    });
  });

  group('neighborPointTime / nearestPointIndex', () {
    test('следующая и предыдущая точки строго по направлению', () {
      const times = [2.0, 5.0, 9.0];
      expect(neighborPointTime(times, 1.0, next: true), 2.0);
      expect(neighborPointTime(times, 2.0, next: true), 5.0);
      expect(neighborPointTime(times, 9.0, next: true), isNull);
      expect(neighborPointTime(times, 9.0, next: false), 5.0);
      expect(neighborPointTime(times, 2.0, next: false), isNull);
    });

    test('ближайшая точка для удаления', () {
      expect(nearestPointIndex(const [2.0, 5.0, 9.0], 6.4), 1);
      expect(nearestPointIndex(const [], 1), isNull);
    });
  });

  group('sampleCameraPath', () {
    const pts = [
      CameraPoint(id: 'a', time: 0, x: 0, y: 0, height: 1.5, yaw: 350, focalLength: 24),
      CameraPoint(id: 'b', time: 10, x: 10, y: 0, height: 2.5, yaw: 10, tilt: 20, focalLength: 85),
    ];

    test('одна точка — статичная поза в любой момент', () {
      final s = sampleCameraPath(const [pts0], 100)!;
      expect(s.x, 3);
      expect(s.focalLength, 35);
    });

    test('середина сегмента: smoothstep-половина, yaw кратчайшей дугой через 0', () {
      final s = sampleCameraPath(pts, 5)!;
      expect(s.x, closeTo(5, 1e-9));
      expect(s.height, closeTo(2.0, 1e-9));
      expect(s.yaw, closeTo(0, 1e-9));
      expect(s.tilt, closeTo(10, 1e-9));
      expect(s.focalLength, closeTo(54.5, 1e-9));
    });

    test('до первой и после последней — крайние позы', () {
      expect(sampleCameraPath(pts, -5)!.x, 0);
      expect(sampleCameraPath(pts, 999)!.x, 10);
      expect(sampleCameraPath(const [], 1), isNull);
    });
  });

  group('executeFlyKey в контейнере', () {
    ProviderContainer make() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    const pose = (x: 1.0, y: 2.0, z: 1.6, yaw: 90.0, pitch: 10.0, focal: 50.0);

    test('K ставит точку, повторный K в то же время заменяет, undo убирает', () {
      final c = make();
      final shots = c.read(shotControllerProvider.notifier);
      shots.addShot(number: '1');
      final read = c.read;

      executeFlyKey(read, 'KeyK', pose: pose);
      var shot = c.read(shotControllerProvider).currentShot!;
      expect(shot.cameraPoints.length, 1);
      expect(shot.cameraPoints.single.x, 1);
      expect(shot.cameraPoints.single.yaw, 90); // плановая конвенция без инверсии
      expect(shot.cameraPoints.single.tilt, 10);

      executeFlyKey(read, 'KeyK', pose: pose);
      shot = c.read(shotControllerProvider).currentShot!;
      expect(shot.cameraPoints.length, 1); // замена, не дубль

      c.read(undoManagerProvider.notifier).undo();
      shot = c.read(shotControllerProvider).currentShot!;
      expect(shot.cameraPoints.length, 1); // откат замены — точка ещё есть
      c.read(undoManagerProvider.notifier).undo();
      shot = c.read(shotControllerProvider).currentShot!;
      expect(shot.cameraPoints, isEmpty);
    });

    test('Enter создаёт следующий кадр с точкой камеры и длительностью 3 с', () {
      final c = make();
      final shots = c.read(shotControllerProvider.notifier);
      shots.addShot(number: '1');
      final firstId = c.read(shotControllerProvider).currentShotId;
      executeFlyKey(c.read, 'Enter', pose: pose);
      final structure = c.read(shotControllerProvider);
      expect(structure.currentScene!.shots.length, 2);
      expect(structure.currentShotId, isNot(firstId));
      final created = structure.currentShot!;
      expect(created.durationSeconds, 3);
      expect(created.miseStart, 5.0); // 0 + длительность исходного (5)
      expect(created.cameraPoints.length, 1);
      expect(created.cameraPoints.single.x, 1);
      expect(created.sceneState.cameras.single.focalLength, 50);
      expect(c.read(misePlaybackProvider).time, created.miseStart);
    });

    test('стрелки: кадр/секунда, PageDown/PageUp по кадрам, Delete точки', () {
      final c = make();
      final shots = c.read(shotControllerProvider.notifier);
      shots.addShot(number: '1');
      shots.addShot(number: '2');
      final read = c.read;

      executeFlyKey(read, 'ArrowRight');
      expect(c.read(misePlaybackProvider).time, closeTo(1 / 24, 1e-9));
      executeFlyKey(read, 'ArrowRight', shift: true);
      expect(c.read(misePlaybackProvider).time, closeTo(1 / 24 + 1, 1e-9));
      executeFlyKey(read, 'ArrowLeft');
      expect(c.read(misePlaybackProvider).time, closeTo(1.0, 1e-9));

      // PageUp — предыдущий кадр, PageDown — следующий.
      final cur = c.read(shotControllerProvider).currentShotId;
      executeFlyKey(read, 'PageUp');
      expect(c.read(shotControllerProvider).currentShotId, isNot(cur));
      executeFlyKey(read, 'PageDown');
      expect(c.read(shotControllerProvider).currentShotId, cur);

      executeFlyKey(read, 'KeyK', pose: pose);
      expect(c.read(shotControllerProvider).currentShot!.cameraPoints.length, 1);
      executeFlyKey(read, 'Delete');
      expect(c.read(shotControllerProvider).currentShot!.cameraPoints, isEmpty);
    });

    test('O запускает обратное проигрывание, повторное O останавливает', () {
      final c = make();
      executeFlyKey(c.read, 'KeyO');
      expect(c.read(misePlaybackProvider).playing, isTrue);
      expect(c.read(misePlaybackProvider).direction, -1);
      executeFlyKey(c.read, 'KeyO');
      expect(c.read(misePlaybackProvider).playing, isFalse);
    });

    test('applyFocalLive: серия изменений — одна запись undo', () {
      final c = make();
      final shots = c.read(shotControllerProvider.notifier);
      shots.addShot(number: '1');
      // Камера в снапшоте пуста — фокус применять не к чему.
      shots.applyFocalLive(85);
      expect(c.read(shotControllerProvider).currentShot!.sceneState.cameras, isEmpty);

      final liveCam = Camera(
        id: 'cam1',
        position: const Point3D(0, 0, 1.5),
        focalLength: 35,
      );
      c.read(sceneControllerProvider.notifier).setState(
            c.read(sceneControllerProvider).copyWith(cameras: [liveCam]),
          );
      shots.updateShot(
        c.read(shotControllerProvider).currentShotId!,
        (s) => s.copyWith(sceneState: s.sceneState.copyWith(cameras: [liveCam])),
      );
      shots.applyFocalLive(50);
      shots.applyFocalLive(85);
      var cam = c.read(shotControllerProvider).currentShot!.sceneState.cameras.first;
      expect(cam.focalLength, 85);
      c.read(undoManagerProvider.notifier).undo();
      cam = c.read(shotControllerProvider).currentShot!.sceneState.cameras.first;
      expect(cam.focalLength, 35);
    });
  });
}

const pts0 = CameraPoint(
  id: 'only',
  time: 0,
  x: 3,
  y: 4,
  height: 1.5,
  yaw: 90,
  focalLength: 35,
);
