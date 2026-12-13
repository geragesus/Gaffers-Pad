import '../models/geometry/dimensions.dart';
import '../models/geometry/point.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/actor.dart';
import '../models/scene_objects/actor_path.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/furniture.dart';
import '../models/scene_objects/opening.dart';
import '../models/scene_objects/replica.dart';
import '../models/scene_objects/photometric_data.dart';
import '../models/scene_objects/wall.dart';
import '../models/project/camera_point.dart';
import '../models/project/shot.dart';
import '../models/scene_state.dart';

/// Пример проекта «Кухня» для стартового экрана (Фаза 1 ночной очереди).
///
/// Комната 5×4 м с дверью и окном, стол и стулья, два актёра, три камеры
/// (кадры появятся в Фазе 4 — здесь это камеры сцены), два прибора на стойках.
/// Маршруты актёров появятся в Фазе 3 (см. QUESTIONS.md Q1).
SceneState buildExampleProject() {
  const back = Wall(
      id: 'example-wall-back', start: Point(0, 0), end: Point(5, 0));
  const right = Wall(
      id: 'example-wall-right', start: Point(5, 0), end: Point(5, 4));
  const front = Wall(
      id: 'example-wall-front', start: Point(5, 4), end: Point(0, 4));
  const left = Wall(
      id: 'example-wall-left', start: Point(0, 4), end: Point(0, 0));

  const photometric = PhotometricData(
    lumens: 5000,
    beamAngle: 45,
    fieldAngle: 60,
    colorTemperature: 5600,
    cri: 95,
  );

  return SceneState(
    walls: const [back, right, front, left],
    openings: const [
      Opening(
        id: 'example-door',
        wallId: 'example-wall-front',
        position: 1.0,
        width: 0.9,
        height: 2.05,
        type: OpeningType.door,
      ),
      Opening(
        id: 'example-window',
        wallId: 'example-wall-back',
        position: 2.5,
        width: 1.6,
        height: 1.3,
        sillHeight: 0.9,
        type: OpeningType.window,
      ),
    ],
    furniture: const [
      Furniture(
        id: 'example-table',
        type: 'furniture',
        name: 'Стол',
        position: Point(2.5, 2.0),
        size: Dimensions(1.4, 0.8),
        objectHeight: 0.75,
      ),
      Furniture(
        id: 'example-chair-1',
        type: 'furniture',
        name: 'Стул',
        position: Point(2.0, 1.2),
        size: Dimensions(0.45, 0.45),
        objectHeight: 0.9,
      ),
      Furniture(
        id: 'example-chair-2',
        type: 'furniture',
        name: 'Стул',
        position: Point(3.0, 2.8),
        rotation: 180,
        size: Dimensions(0.45, 0.45),
        objectHeight: 0.9,
      ),
      Furniture(
        id: 'example-cabinet',
        type: 'furniture',
        name: 'Шкаф',
        position: Point(0.95, 2.0),
        rotation: 90,
        size: Dimensions(0.6, 1.8),
        objectHeight: 2.0,
      ),
    ],
    actors: const [
      Actor(
        id: 'example-actor-f',
        name: 'Анна',
        position: Point(1.8, 1.6),
        rotation: 90,
        height: 1.68,
        modelVariant: 'f',
      ),
      Actor(
        id: 'example-actor-m',
        name: 'Борис',
        position: Point(3.3, 2.7),
        rotation: 270,
        height: 1.82,
      ),
    ],
    cameras: const [
      Camera(
        id: 'example-camera-1',
        name: 'Кадр 1',
        position: Point3D(0.6, 3.7, 1.55),
        rotation: 45,
        focalLength: 35,
      ),
      Camera(
        id: 'example-camera-2',
        name: 'Кадр 2',
        position: Point3D(4.6, 0.5, 1.55),
        rotation: 225,
        focalLength: 50,
      ),
      Camera(
        id: 'example-camera-3',
        name: 'Кадр 3',
        position: Point3D(2.5, 3.8, 1.2),
        rotation: 180,
        tilt: 6,
        focalLength: 24,
      ),
    ],
    replicas: const [
      Replica(
        id: 'example-replica-1',
        text: 'Анна, ты уже видела этот дом?',
        characterName: 'Анна',
        start: 1,
        duration: 2,
      ),
      Replica(
        id: 'example-replica-2',
        text: 'Видел. И он мне не нравится.',
        characterName: 'Борис',
        start: 5,
        duration: 2,
      ),
    ],
    actorPaths: [
      ActorPath(actorId: 'example-actor-f', points: retimePoints(const [
        PathPoint(id: 'example-path-f-1', x: 1.8, y: 1.6, time: 0),
        PathPoint(
            id: 'example-path-f-2', x: 3.0, y: 1.6, time: 0, pauseAfter: 2),
        PathPoint(id: 'example-path-f-3', x: 3.0, y: 2.6, time: 0),
      ])),
      ActorPath(actorId: 'example-actor-m', points: retimePoints(const [
        PathPoint(id: 'example-path-m-1', x: 3.3, y: 2.7, time: 0),
        PathPoint(id: 'example-path-m-2', x: 2.2, y: 2.7, time: 0),
      ])),
    ],
    fixtures: const [
      Fixture(
        id: 'example-fixture-1',
        model: 'Прибор (пример)',
        position: Point3D(0.8, 0.8, 2.2),
        rotation: 45,
        photometricData: photometric,
      ),
      Fixture(
        id: 'example-fixture-2',
        model: 'Прибор (пример)',
        position: Point3D(4.2, 0.8, 2.2),
        rotation: 135,
        photometricData: photometric,
      ),
    ],
  );
}

/// Структура примера (Шаг 2): одна сцена «Кухня» и три кадра на таймлайне
/// мизансцены (0–7 с, 7–14 с, 14–20 с). Снапшот кадра — сама сцена примера.
Map<String, dynamic> buildExampleStructure(SceneState scene) {
  CameraPoint camPoint(String id, double t, Camera c,
          {double? x, double? y, double? height}) =>
      CameraPoint(
        id: id,
        time: t,
        x: x ?? c.position.x,
        y: y ?? c.position.y,
        height: height ?? c.position.z,
        yaw: c.rotation,
        tilt: c.tilt,
        focalLength: c.focalLength,
      );
  Shot shot(
    String id,
    String number,
    ShotType type,
    double miseStart,
    double duration,
    String description,
    Camera camera, {
    String support = shotSupportHandheld,
    double sliderLength = 3,
    List<CameraPoint> points = const [],
  }) =>
      Shot(
        id: id,
        number: number,
        description: description,
        type: type,
        durationSeconds: duration,
        miseStart: miseStart,
        support: support,
        sliderLength: sliderLength,
        cameraPoints: points,
        sceneState: scene.copyWith(cameras: [camera]),
      );
  final shots = [
    shot('example-shot-1', '1', ShotType.wide, 0, 7,
        'Общий план кухни, Анна входит.', scene.cameras[0],
        support: shotSupportTripod,
        points: [camPoint('example-cam-1', 0, scene.cameras[0])]),
    shot('example-shot-2', '2', ShotType.medium, 7, 7,
        'Анна у стола, пауза.', scene.cameras[1],
        support: shotSupportSlider,
        sliderLength: 1.5,
        points: [
          camPoint('example-cam-2a', 0, scene.cameras[1]),
          camPoint('example-cam-2b', 2, scene.cameras[1], x: 3.8, y: 1.3),
        ]),
    shot('example-shot-3', '3', ShotType.closeUp, 14, 6,
        'Крупно: Борис смотрит на Анну.', scene.cameras[2],
        support: shotSupportCrane,
        points: [camPoint('example-cam-3', 0, scene.cameras[2])]),
  ];
  return {
    'scenes': [
      {
        'id': 'example-scene',
        'name': 'Кухня',
        'description': 'Пример сцены',
        'shots': shots.map((s) => s.toJson()).toList(),
      },
    ],
    'currentSceneId': 'example-scene',
    'currentShotId': 'example-shot-1',
  };
}
