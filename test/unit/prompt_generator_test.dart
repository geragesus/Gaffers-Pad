/// Фаза D аниматика: генератор промптов — движение камеры, маршруты,
/// сборка промпта из данных кадра, лимиты/сегменты, экспорт пакета.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/project/cards.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/actor_path.dart';
import 'package:gaffers_pad/models/scene_objects/character_record.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/prompt_generator_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

CameraPoint _cp(String id, double t, double x, double y,
        {double yaw = 0, double tilt = 0, double h = 1.55, double focal = 35}) =>
    CameraPoint(
        id: id, time: t, x: x, y: y, height: h, yaw: yaw, tilt: tilt, focalLength: focal);

Shot _shot(List<CameraPoint> points, {double duration = 4}) => Shot(
      id: 'sh1',
      number: '1',
      durationSeconds: duration,
      support: shotSupportTripod,
      sceneState: SceneState.empty(),
      cameraPoints: points,
    );

void main() {
  group('движение камеры', () {
    test('статика без точек и с одной точкой', () {
      expect(classifyCameraMovement(_shot(const [])), isEmpty);
      expect(classifyCameraMovement(_shot([_cp('p1', 0, 0, 0)])), isEmpty);
    });

    test('наезд: движение вперёд по взгляду (yaw 0 = +X)', () {
      final moves = classifyCameraMovement(
          _shot([_cp('p1', 0, 5, 0), _cp('p2', 4, 2, 0)]));
      expect(moves, [CameraMove.dollyIn]);
    });

    test('отъезд и проезд вправо (мировая −Y — вправо на экране)', () {
      expect(
          classifyCameraMovement(
              _shot([_cp('p1', 0, 2, 0), _cp('p2', 4, 5, 0)])),
          [CameraMove.dollyOut]);
      expect(
          classifyCameraMovement(
              _shot([_cp('p1', 0, 0, 0), _cp('p2', 4, 0, -2)])),
          [CameraMove.truckRight]);
      expect(
          classifyCameraMovement(
              _shot([_cp('p1', 0, 0, 0), _cp('p2', 4, 0, 2)])),
          [CameraMove.truckLeft]);
    });

    test('панорама и подъём', () {
      expect(
          classifyCameraMovement(_shot([
            _cp('p1', 0, 0, 0, yaw: 0),
            _cp('p2', 4, 0, 0, yaw: 40),
          ])),
          [CameraMove.panLeft]);
      expect(
          classifyCameraMovement(_shot([
            _cp('p1', 0, 0, 0, h: 1.5),
            _cp('p2', 4, 0, 0, h: 3.0),
          ])),
          [CameraMove.craneUp]);
    });
  });

  group('сборка промпта', () {
    late Directory tmp;
    late ProjectStructure structure;
    late Shot shot;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_prompt_');
      final cardsDir = Directory('${tmp.path}/cards');
      await cardsDir.create(recursive: true);
      await File('${cardsDir.path}/masha.png').writeAsBytes([1, 2, 3]);

      final sceneState = SceneState.empty().copyWith(
        actors: const [
          Actor(id: 'a1', name: 'МАША', position: Point(0, 0), characterId: 'rec1'),
        ],
        characters: const [
          CharacterRecord(id: 'rec1', name: 'МАША'),
        ],
        actorPaths: [
          ActorPath(actorId: 'a1', points: const [
            PathPoint(id: 'pp1', x: 0, y: 0.5, time: 0),
            PathPoint(id: 'pp2', x: 3, y: 0.5, time: 4),
          ]),
        ],
        furniture: const [
          Furniture(
            id: 'fn1',
            type: 'Диван',
            name: 'Диван',
            position: Point(0, 0.5),
            size: Dimensions(2, 1),
          ),
          Furniture(
            id: 'fn2',
            type: 'Стол',
            name: 'Стол',
            position: Point(3, 0.5),
            size: Dimensions(1.4, 0.8),
          ),
        ],
        replicas: const [
          Replica(id: 'r1', text: 'Привет.', characterName: 'МАША', start: 0.5, duration: 1),
        ],
        fixtures: const [
          Fixture(
            id: 'f1',
            model: 'SkyPanel',
            manufacturer: 'ARRI',
            position: Point3D(4, 2, 2.5),
            power: 0.8,
            photometricData: PhotometricData(
              lumens: 22000,
              beamAngle: 60,
              fieldAngle: 90,
              colorTemperature: 3200,
            ),
          ),
        ],
      );
      shot = Shot(
        id: 'sh1',
        number: '1',
        description: 'Маша входит и садится.',
        durationSeconds: 4,
        miseStart: 0,
        support: shotSupportTripod,
        sceneState: sceneState,
        cameraPoints: [
          _cp('cp1', 0, 5, 0, focal: 35),
          _cp('cp2', 4, 2, 0, focal: 35),
        ],
        linkedBlockIds: const ['b-act'],
      );
      structure = ProjectStructure(
        scenes: [
          SceneItem(id: 's1', name: 'Сцена 1', shots: [shot]),
        ],
        currentSceneId: 's1',
        currentShotId: 'sh1',
        scriptScenes: const [
          ScriptScene(id: 's1', heading: 'ИНТ. КУХНЯ — ДЕНЬ', blocks: [
            ScriptBlock(id: 'b-act', kind: kScriptBlockAction, text: 'Маша входит.'),
          ]),
        ],
        characterCards: const [
          CharacterCard(
            id: 'c1',
            characterRecordId: 'rec1',
            name: 'МАША',
            nnDescription: 'Женщина 30 лет, тёмные волосы',
            referenceImages: ['cards/masha.png'],
          ),
        ],
        locationCards: const [
          LocationCard(id: 'l1', name: 'Кухня', description: 'Светлая кухня', scriptSceneIds: ['s1']),
        ],
      );
    });

    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('EN/RU содержат сцену, реплику дословно, камеру, референсы', () {
      final built = buildShotPrompt(
        structure: structure,
        shot: shot,
        profile: promptProfiles[0],
        projectDir: tmp.path,
      );
      expect(built.textEn, contains('ИНТ. КУХНЯ — ДЕНЬ'));
      expect(built.textEn, contains('МАША: "Привет."'));
      expect(built.textEn, contains('@Image1'));
      expect(built.textEn, contains('dolly in'));
      expect(built.textEn, contains('walks from'));
      expect(built.textRu, contains('Реплики:'));
      expect(built.textRu, contains('«Привет.»'));
      expect(built.textRu, contains('идёт от «Диван» к «Стол»'));
      expect(built.references.single.token, '@Image1');
      expect(built.references.single.kind, 'image');
      // Референс существует — предупреждения только про приём видео сервисом.
      expect(built.warnings.any((w) => w.contains('не найден')), isFalse);
    });

    test('лимит промпта и длительности: предупреждения и сегменты', () {
      const tiny = PromptProfile(
        id: 'tiny',
        name: 'Tiny',
        sourceNote: 'test',
        maxImages: 9,
        maxVideos: 3,
        maxAudios: 3,
        maxFiles: 12,
        maxDurationSec: 2,
        maxPromptChars: 10,
        imagePrefix: '@Image',
        videoPrefix: '@Video',
        audioPrefix: '@Audio',
        templateEn: _templateEnForTest,
        templateRu: _templateEnForTest,
      );
      final built = buildShotPrompt(
        structure: structure,
        shot: shot,
        profile: tiny,
        projectDir: tmp.path,
      );
      expect(built.warnings.any((w) => w.contains('длиннее лимита')), isTrue);
      expect(built.warnings.any((w) => w.contains('длиннее лимита Tiny')), isTrue);
      expect(built.segments, isNotEmpty);
      expect(built.segments.first.fromSec, 0);
      expect(built.segments.last.toSec, 4);
    });

    test('пакет кадра: файлы, манифест, порядок токенов', () async {
      final built = buildShotPrompt(
        structure: structure,
        shot: shot,
        profile: promptProfiles[0],
        projectDir: tmp.path,
      );
      final root = '${tmp.path}/packs';
      final folder = await exportShotPack(
          shot: shot, built: built, packRoot: root);
      expect(await File('$folder/prompt.txt').exists(), isTrue);
      expect(await File('$folder/prompt_ru.txt').exists(), isTrue);
      expect(await File('$folder/references/image_1.png').exists(), isTrue);
      final manifest =
          jsonDecode(await File('$folder/manifest.json').readAsString())
              as Map<String, dynamic>;
      expect(manifest['shotNumber'], '1');
      final refs = manifest['references'] as List;
      expect((refs.single as Map)['token'], '@Image1');
      expect((refs.single as Map)['file'], 'references/image_1.png');
    });
  });
}

const _templateEnForTest = 'Scene: {{scene}}\nDuration: {{duration}}';
