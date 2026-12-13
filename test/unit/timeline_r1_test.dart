/// R1 (PROMPT_TIMELINE_REWORK.md): модель времени — локальные ключи камеры,
/// длительность и FPS сцены, миграция глобальных точек v1 в локальные.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/project_migration.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

void main() {
  group('SceneItem: длительность и FPS сцены (R1)', () {
    test('старый JSON без полей: 60 с и 24 fps; дефолты не пишутся', () {
      final scene = SceneItem.fromJson({
        'id': 's1',
        'name': 'Сцена',
        'shots': <dynamic>[],
      });
      expect(scene.durationSeconds, 60);
      expect(scene.fps, 24);
      expect(scene.toJson().containsKey('durationSeconds'), isFalse);
      expect(scene.toJson().containsKey('fps'), isFalse);

      const custom = SceneItem(
        id: 's2',
        name: 'Другая',
        durationSeconds: 90,
        fps: 25,
      );
      final back = SceneItem.fromJson(custom.toJson());
      expect(back.durationSeconds, 90);
      expect(back.fps, 25);
    });
  });

  group('миграция глобальных точек v1 в локальные (R1)', () {
    test('v1 кадр с miseStart=7 и точками 7/9 с становится локальным 0/2', () {
      final oldShot = Shot(
        id: 'shot1',
        number: '1',
        miseStart: 7,
        durationSeconds: 7,
        sceneState: const SceneState(),
        cameraPoints: const [
          CameraPoint(id: 'a', time: 7, x: 1, y: 1, height: 1.5, yaw: 0, focalLength: 35),
          CameraPoint(id: 'b', time: 9, x: 2, y: 1, height: 1.5, yaw: 10, focalLength: 35),
        ],
      );
      final v1 = {
        'version': '1.1',
        'scene': const SceneState().toJson(),
        'projectStructure': {
          'scenes': [
            {
              'id': 'scene1',
              'name': 'Сцена 1',
              'shots': [oldShot.toJson()],
            },
          ],
          'currentSceneId': 'scene1',
          'currentShotId': 'shot1',
        },
      };

      final v2 = migrateV1ToV2(v1);
      final structure = structureFromV2(v2);
      final scene = SceneItem.fromJson(
          (structure['scenes'] as List).first as Map<String, dynamic>);
      expect(scene.durationSeconds, 60);
      expect(scene.fps, 24);

      final shot = scene.shots.single;
      expect(shot.miseStart, 7);
      expect(shot.cameraPoints.map((p) => p.time), [0.0, 2.0]);
    });

    test('нативное сохранение локальных точек не сдвигает их повторно', () async {
      final serializer = ProjectSerializer();
      final path = 'docs/examples/kitchen-example.gpd';
      final scene = buildExampleProject();
      await serializer.save(scene, path,
          projectStructure: buildExampleStructure(scene));
      final loaded = await ProjectDeserializer().load(path);
      final scenes = (loaded.projectStructure?['scenes'] as List?) ?? [];
      final shots = (scenes.first as Map)['shots'] as List;
      final second = shots[1] as Map;
      final points = (second['cameraPoints'] as List)
          .map((e) => ((e as Map)['time'] as num).toDouble())
          .toList();
      expect(points, [0.0, 2.0]);
      expect(((scenes.first as Map)['durationSeconds'] ?? 60), 60);
      await File(path).delete().catchError((_) => File(path));
    });
  });
}
