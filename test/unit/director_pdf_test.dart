/// Фаза 2, шаг 2.7: режиссёрский PDF — строки кадров (камера, действия,
/// реплики в окне кадра), генерация с кириллическим шрифтом Roboto,
/// PNG плана кадра через CanvasPainter.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/director_pdf_exporter.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

ProjectStructure _structure() {
  final sceneState = SceneState.empty().copyWith(
    walls: [
      Wall(id: 'w1', start: const Point(0, 0), end: const Point(4, 0)),
    ],
    replicas: const [
      Replica(id: 'r1', text: 'Привет.', characterName: 'МАША', start: 5.5, duration: 2),
      Replica(id: 'r2', text: 'Поздно.', characterName: 'ПЕТЯ', start: 20, duration: 2),
    ],
  );
  final shot1 = Shot(
    id: 'sh1',
    number: '1',
    description: 'Действие один.',
    durationSeconds: 4,
    miseStart: 5,
    support: shotSupportTripod,
    sceneState: sceneState,
    cameraPoints: const [
      CameraPoint(id: 'cp1', time: 0, x: 0, y: 3, height: 1.6, yaw: 0, focalLength: 35),
      CameraPoint(id: 'cp2', time: 4, x: 1, y: 3, height: 1.6, yaw: 10, focalLength: 50),
    ],
    linkedBlockIds: const ['b-act'],
  );
  final shot2 = Shot(
    id: 'sh2',
    number: '2',
    durationSeconds: 6,
    miseStart: 9,
    sceneState: SceneState.empty(),
  );
  return ProjectStructure(
    scenes: [
      SceneItem(id: 's1', name: 'Сцена 1', shots: [shot1, shot2]),
    ],
    currentSceneId: 's1',
    currentShotId: 'sh1',
    scriptScenes: const [
      ScriptScene(
        id: 's1',
        heading: 'ИНТ. КУХНЯ — ДЕНЬ',
        blocks: [
          ScriptBlock(id: 'b-act', kind: kScriptBlockAction, text: 'Связное действие.'),
        ],
      ),
    ],
  );
}

void main() {
  test('строки: заголовок сцены, камера, действия, реплики в окне кадра', () {
    final rows = buildDirectorRows(_structure());
    expect(rows, hasLength(2));
    expect(rows[0].sceneHeading, 'ИНТ. КУХНЯ — ДЕНЬ');
    expect(rows[0].headline, contains('Кадр 1'));
    expect(rows[0].cameraLine, contains('35 мм'));
    expect(rows[0].cameraLine, contains('Штатив'));
    expect(rows[0].cameraLine, contains('движение камеры (2 точек)'));
    expect(rows[0].actionTexts, ['Действие один.', 'Связное действие.']);
    expect(rows[0].replicaLines, hasLength(1));
    expect(rows[0].replicaLines.single.character, 'МАША');
    expect(rows[0].replicaLines.single.text, 'Привет.');
    expect(rows[1].cameraLine, contains('камера не задана'));
    expect(rows[1].replicaLines, isEmpty);
  });

  test('план кадра рендерится в PNG', () async {
    final shot = _structure().scenes.single.shots.first;
    final png = await renderShotPlanPng(shot);
    expect(png, isNotNull);
    expect(png!.sublist(0, 4), [137, 80, 78, 71], reason: 'сигнатура PNG');
  });

  test('PDF генерируется: заголовок, вложенный шрифт, страницы', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final (regular, bold) = await loadDirectorFonts();
    final rows = buildDirectorRows(_structure());
    final bytes = await renderDirectorPdf(
      rows,
      projectTitle: 'Тестовый проект',
      regular: regular,
      bold: bold,
    );
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(5000));
    final text = latin1.decode(bytes);
    expect(text, contains('/FontFile'),
        reason: 'шрифт Roboto должен быть встроен (иначе кириллицы не будет)');
    expect(text, contains('/Page'), reason: 'страницы документа есть');
  });
}
