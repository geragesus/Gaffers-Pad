/// Экспорт сцены для 3D-вида (Этап 3б): форма JSON моста Dart↔JS.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/view3d_scene_export.dart';

void main() {
  test('export содержит стены/проёмы/мебель/приборы/актёров/камеры и выделение', () {
    const scene = SceneState(
      walls: [
        Wall(id: 'w1', start: Point(0, 0), end: Point(4, 0)),
        Wall(id: '__preview__', start: Point(0, 0), end: Point(1, 1)),
      ],
      furniture: [
        Furniture(
          id: 'f1',
          type: 'furniture',
          name: 'Стол',
          position: Point(1, 2),
          rotation: 30,
          size: Dimensions(1.4, 0.8),
          objectHeight: 0.75,
        ),
      ],
      fixtures: const [
        Fixture(
          id: 'fx1',
          model: 'Amaran 200x',
          position: Point3D(1, 2, 1.6),
          rotation: 45,
          photometricData: PhotometricData(
            lumens: 10000,
            beamAngle: 30,
            fieldAngle: 50,
            colorTemperature: 5600,
          ),
        ),
      ],
      actors: const [
        Actor(id: 'a1', name: 'Анна', position: Point(0, 1), height: 1.7),
        Actor(
            id: 'a2',
            name: 'Борис',
            position: Point(2, 1),
            modelVariant: 'f'),
      ],
      cameras: const [
        Camera(
          id: 'c1',
          name: 'Камера 1',
          position: Point3D(3, 3, 1.5),
          rotation: 180,
          focalLength: 35,
        ),
      ],
    );

    final out = exportSceneFor3D(scene, {'f1'});

    // Preview-стена рисования не экспортируется.
    expect((out['walls'] as List).length, 1);
    final wall = (out['walls'] as List).single as Map;
    expect(wall['x2'], 4.0);
    expect(out['selectedIds'], ['f1']);

    final furn = (out['furniture'] as List).single as Map;
    expect(furn['name'], 'Стол');
    expect(furn['width'], 1.4);
    expect(furn['depth'], 0.8);
    expect(furn['height'], 0.75);
    expect(furn['rotation'], 30);

    final fx = (out['fixtures'] as List).single as Map;
    expect(fx['z'], 1.6);
    expect(fx['rotation'], 45);

    final cam = (out['cameras'] as List).single as Map;
    expect(cam['focalLength'], 35);
    expect(cam['z'], 1.5);

    final actors = out['actors'] as List;
    expect((actors[0] as Map)['model'], 'm');
    expect((actors[1] as Map)['model'], 'f');
  });

  test('пустая сцена экспортирует пустые списки', () {
    final out = exportSceneFor3D(const SceneState(), const {});
    expect(out['walls'], isEmpty);
    expect(out['selectedIds'], isEmpty);
    expect(out['cameraPoints'], isEmpty);
  });

  test('точки камеры экспортируются с режимом отрезка (Шаг 5)', () {
    final out = exportSceneFor3D(
      const SceneState(),
      const {},
      cameraPoints: const [
        CameraPoint(
          id: 'p1',
          time: 7,
          x: 4.6,
          y: 0.5,
          height: 1.55,
          yaw: 225,
          tilt: 4,
          focalLength: 50,
          segmentMode: camSegmentLinear,
        ),
      ],
    );
    final pts = out['cameraPoints'] as List;
    expect(pts.length, 1);
    final p = pts.single as Map;
    expect(p['time'], 7.0);
    expect(p['segmentMode'], 'linear');
    expect(p['focalLength'], 50.0);
  });

  group('отбор источников теней (Фаза 2)', () {
    test('приоритет: разрешённые, ближе к камере, мощнее; лимит и размер карты', () {
      final far = (id: 'far', x: 50.0, y: 50.0, power: 1.0, enabled: true);
      final nearWeak = (id: 'nearWeak', x: 1.0, y: 1.0, power: 0.1, enabled: true);
      final nearStrong = (id: 'nearStrong', x: 1.0, y: 2.0, power: 0.9, enabled: true);
      final disabledNear = (id: 'off', x: 0.0, y: 0.0, power: 1.0, enabled: false);

      final few = selectShadowFixtures(
        [far, nearWeak, nearStrong, disabledNear],
        camX: 0,
        camY: 0,
      );
      expect(few.ids, {'nearWeak', 'nearStrong', 'far'});
      expect(few.mapSize, 1024);

      final manySpecs = [
        for (var i = 0; i < 12; i++)
          (id: 'f$i', x: i.toDouble(), y: 0.0, power: 1.0, enabled: true),
        disabledNear,
      ];
      final many = selectShadowFixtures(manySpecs, camX: 100, camY: 0);
      // Лимит 8: ближайшие к камере (x=11..4), отключённый никогда не попадает.
      expect(many.ids.length, 8);
      expect(many.ids, containsAll(['f11', 'f10', 'f4']));
      expect(many.ids, isNot(contains('f0')));
      expect(many.ids, isNot(contains('off')));
      expect(many.mapSize, 512);
    });
  });
}
