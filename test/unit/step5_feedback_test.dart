/// Шаг 5 (замечания пользователя): общая локация во всех кадрах,
/// камера кадра следует за полётом, блоки кадров на таймлайне.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/fly_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

void main() {
  ProviderContainer make() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  test('правка локации (удаление стены) видна во всех кадрах сразу', () {
    final c = make();
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));

    var shots = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots.every((s) => s.sceneState.walls.length == 4), isTrue);

    // Удаляем заднюю стену из живой сцены (как на вкладке «Локация»).
    c.read(sceneControllerProvider.notifier).update(
          (s) => s.copyWith(walls: s.walls.where((w) => w.id != 'example-wall-back').toList()),
        );

    shots = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots.every((s) => s.sceneState.walls.length == 3), isTrue);
    expect(
        shots.every((s) => s.sceneState.walls.any((w) => w.id == 'example-wall-back') == false),
        isTrue);
  });

  test('K двигает и объект камеры кадра, а не только точку', () {
    final c = make();
    final shots = c.read(shotControllerProvider.notifier);
    shots.addShot(number: '1');
    const pose = (x: 1.0, y: 2.0, z: 1.6, yaw: 90.0, pitch: 10.0, focal: 50.0);
    executeFlyKey(c.read, 'KeyK', pose: pose);
    final shot = c.read(shotControllerProvider).currentShot!;
    expect(shot.sceneState.cameras.length, 1);
    final cam = shot.sceneState.cameras.single;
    expect(cam.position, const Point3D(1, 2, 1.6));
    expect(cam.rotation, 90);
    expect(cam.tilt, 10);
    expect(cam.focalLength, 50);
  });

  test('applyPoseToShotCamera: пустая сцена получает камеру; существующая — обновляется', () {
    const point = CameraPoint(
      id: 'p',
      time: 0,
      x: 1,
      y: 2,
      height: 1.8,
      yaw: 45,
      tilt: 5,
      focalLength: 85,
    );
    final created = applyPoseToShotCamera(const SceneState(), point);
    expect(created.cameras.single.position, const Point3D(1, 2, 1.8));
    expect(created.cameras.single.focalLength, 85);

    final withCam = SceneState(cameras: created.cameras);
    final moved = applyPoseToShotCamera(
        withCam, point.copyWith(x: 3, yaw: 90));
    expect(moved.cameras.single.position.x, 3);
    expect(moved.cameras.single.rotation, 90);
    expect(moved.cameras.single.id, created.cameras.single.id);
  });
}
