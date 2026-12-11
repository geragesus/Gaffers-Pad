/// Tests for .gpd format migration v1.1 -> v2.0 (Этап 1, DESIGN §6):
/// loading legacy files, backup before first v2 save, round-trip,
/// lighting override diff/apply.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_migration.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

Fixture _fixture(String id, double power) => Fixture(
      id: id,
      model: 'M-$id',
      manufacturer: 'T',
      position: const Point3D(0, 0, 3),
      power: power,
      photometricData: const PhotometricData(
        lumens: 1000,
        beamAngle: 45,
        fieldAngle: 60,
        colorTemperature: 3200,
      ),
    );

/// A realistic v1.1 payload: base scene with f1, one shot whose snapshot
/// changes f1's power and adds f2.
Map<String, dynamic> _v1Payload() {
  final baseWall =
      Wall(id: 'w1', start: const Point(0, 0), end: const Point(4, 0));
  final baseScene = SceneState(
    walls: [baseWall],
    actors: [Actor(id: 'a1', position: const Point(1, 1))],
    cameras: const [Camera(id: 'cam1', position: Point3D(0, 0, 1.5))],
    fixtures: [_fixture('f1', 0.5)],
  );
  final shotScene = SceneState(
    walls: [baseWall],
    cameras: const [Camera(id: 'cam1', position: Point3D(0, 0, 1.5))],
    fixtures: [_fixture('f1', 0.9), _fixture('f2', 0.3)],
  );
  return {
    'version': '1.1',
    'savedAt': '2026-01-01T00:00:00.000',
    'scene': baseScene.toJson(),
    'projectStructure': {
      'scenes': [
        {
          'id': 'sc1',
          'name': 'Сцена 1',
          'description': 'вечер',
          'shots': [
            {
              'id': 's1',
              'number': '1A',
              'description': 'общий план',
              'durationSeconds': 4.0,
              'type': 'wide',
              'sceneState': shotScene.toJson(),
              'animation': <String, dynamic>{},
            },
          ],
        },
      ],
      'currentSceneId': 'sc1',
      'currentShotId': 's1',
    },
    'schedule': <String, dynamic>{},
  };
}

void main() {
  group('migrateV1ToV2 (pure)', () {
    test('splits scene into location geometry + base lighting + mise actors',
        () {
      final v2 = migrateV1ToV2(_v1Payload());

      expect(v2['version'], '2.0');
      final locations = v2['locations'] as List;
      expect(locations, hasLength(1));
      final loc = locations.single as Map<String, dynamic>;
      expect((loc['geometry'] as Map)['walls'], hasLength(1));
      expect((loc['baseLighting'] as Map)['fixtures'], hasLength(1));

      final mise = (v2['miseScenes'] as List).single as Map<String, dynamic>;
      expect(mise['actors'], hasLength(1));
      expect((mise['actors'] as List).single['id'], 'a1');
    });

    test('shot becomes frame with scale, camera and lighting override', () {
      final v2 = migrateV1ToV2(_v1Payload());
      final shot = (v2['shots'] as List).single as Map<String, dynamic>;

      expect(shot['number'], '1A');
      expect(shot['scale'], 'общий');
      expect((shot['camera'] as Map)['id'], 'cam1');

      final override = shot['lightingOverride'] as Map<String, dynamic>;
      final changed = override['changed'] as List;
      expect(changed, hasLength(1));
      expect((changed.single as Map)['id'], 'f1');
      expect(((changed.single as Map)['fields'] as Map)['power'], 0.9);
      final added = override['added'] as List;
      expect(added, hasLength(1));
      expect((added.single as Map)['id'], 'f2');
    });

    test('applyLightingOverride reconstructs the shot fixture set', () {
      final v2 = migrateV1ToV2(_v1Payload());
      final loc = (v2['locations'] as List).single as Map<String, dynamic>;
      final base = ((loc['baseLighting'] as Map)['fixtures'] as List)
          .cast<Map<String, dynamic>>();
      final shot = (v2['shots'] as List).single as Map<String, dynamic>;

      final effective = applyLightingOverride(
          base, shot['lightingOverride'] as Map<String, dynamic>);

      expect(effective.map((f) => f['id']), ['f1', 'f2']);
      expect(effective.firstWhere((f) => f['id'] == 'f1')['power'], 0.9);
    });

    test('sceneFromV2 / structureFromV2 round-trip the essential content',
        () {
      final v2 = migrateV1ToV2(_v1Payload());

      final scene = sceneFromV2(v2);
      expect(scene.walls.single.id, 'w1');
      expect(scene.fixtures.single.id, 'f1');
      expect(scene.actors.single.id, 'a1');

      final structure = structureFromV2(v2);
      final scenes = structure['scenes'] as List;
      expect(scenes, hasLength(1));
      final shots = (scenes.single as Map)['shots'] as List;
      expect(shots, hasLength(1));
      final shotSceneJson =
          (shots.single as Map)['sceneState'] as Map<String, dynamic>;
      final shotScene = SceneState.fromJson(shotSceneJson);
      expect(shotScene.fixtures.map((f) => f.id), ['f1', 'f2']);
    });
  });

  group('file integration via serializer', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_migration_test_');
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    test('v1 file loads; first v2 save writes 2.0 and keeps a .bak copy',
        () async {
      final path = '${tmp.path}/legacy.gpd';
      await File(path).writeAsString(jsonEncode(_v1Payload()));

      final result = await ProjectDeserializer().load(path);
      expect(result.scene.walls.single.id, 'w1');
      expect(result.scene.fixtures.single.power, 0.5);

      await ProjectSerializer().save(result.scene, path,
          projectStructure: result.projectStructure,
          schedule: result.schedule);

      final saved =
          jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
      expect(saved['version'], '2.0');
      expect(saved['locations'], isNotNull);

      final backups = tmp
          .listSync()
          .where((e) => e.path.contains('.v1.1.bak.'))
          .toList();
      expect(backups, hasLength(1));
      final backupJson = jsonDecode(
          await File(backups.single.path).readAsString()) as Map<String, dynamic>;
      expect(backupJson['version'], '1.1');

      // Reloading the migrated file works and is stable.
      final reloaded = await ProjectDeserializer().load(path);
      expect(reloaded.scene.walls.single.id, 'w1');
      expect(reloaded.scene.fixtures.single.power, 0.5);
    });

    test('saving over a v2 file creates no extra backup', () async {
      final path = '${tmp.path}/fresh.gpd';
      final serializer = ProjectSerializer();
      await serializer.save(SceneState.empty(), path);
      await serializer.save(SceneState.empty(), path);

      final backups =
          tmp.listSync().where((e) => e.path.contains('.bak.')).toList();
      expect(backups, isEmpty);
    });

    test('unsupported future version is rejected with a clear error', () async {
      final path = '${tmp.path}/future.gpd';
      await File(path).writeAsString(jsonEncode({'version': '9.9'}));
      await expectLater(
        ProjectDeserializer().load(path),
        throwsA(isA<ProjectLoadException>()),
      );
    });
  });
}
