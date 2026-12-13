/// Аудит таймлайна (2026-12-13): единая длительность с настройкой сцены.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/actor_path.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/views/widgets/mise_timeline.dart';

void main() {
  Shot shotAt(double start, double dur, List<CameraPoint> pts) => Shot(
        id: 's$start',
        number: '1',
        miseStart: start,
        durationSeconds: dur,
        cameraPoints: pts,
        sceneState: SceneState.empty(),
      );

  test('длительность сцены из настроек учитывается', () {
    expect(timelineDurationFor(const SceneState(), const [], 60), 60);
    expect(timelineDurationFor(const SceneState(), const [], 0), 5);
  });

  test('реплики, маршруты и кадры удлиняют таймлайн', () {
    final scene = SceneState(
      actorPaths: [
        ActorPath(actorId: 'a', points: [
          PathPoint(id: 'p1', x: 0, y: 0, time: 0),
          PathPoint(id: 'p2', x: 1, y: 0, time: 12),
        ]),
      ],
      replicas: [
        Replica(id: 'r', text: 'x', characterName: 'A', start: 20, duration: 3),
      ],
    );
    final shots = [
      shotAt(30, 4, [
        CameraPoint(
            id: 'c', time: 2, x: 0, y: 0, height: 1.6, yaw: 0, focalLength: 35),
      ]),
    ];
    // max(60 сцены нет, маршрут 12, реплика 23, кадр 34, точка 32) = 34.
    expect(timelineDurationFor(scene, shots, 0), 34);
    expect(timelineDurationFor(scene, shots, 90), 90);
  });
}
