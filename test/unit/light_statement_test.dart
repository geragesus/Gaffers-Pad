/// Фаза 4, шаг 12: световая ведомость по кадрам — строки, Excel, PDF.
library;

import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/gel.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/gel_service.dart';
import 'package:gaffers_pad/services/light_statement_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

Fixture _fixture(
  String id,
  String model, {
  double power = 0.8,
  String? gelId,
  int? dmxUniverse,
  int? dmxAddress,
  int cct = 3200,
}) =>
    Fixture(
      id: id,
      model: model,
      manufacturer: 'ARRI',
      position: const Point3D(1, 2, 2.5),
      power: power,
      gelId: gelId,
      dmxUniverse: dmxUniverse,
      dmxAddress: dmxAddress,
      photometricData: PhotometricData(
        lumens: 22000,
        beamAngle: 30,
        fieldAngle: 60,
        colorTemperature: cct,
      ),
    );

final _gelsById = {
  'g1': const GelEntry(
    id: 'g1',
    code: '201',
    name: 'CTO',
    manufacturer: 'Lee',
    color: ui.Color(0xFFFFAA33),
    cieColor: CIECoordinates(x: 0.45, y: 0.4),
    transmission: 0.8,
    stopLoss: 0.3,
    colorTemperatureShift: -3200,
  ),
};

ProjectStructure _structure() {
  final shot1State = SceneState.empty().copyWith(
    fixtures: [
      _fixture('f1', 'SkyPanel S60', gelId: 'g1', dmxUniverse: 2, dmxAddress: 15),
      _fixture('f2', 'Fresnel 2K'),
    ],
  );
  final shot2State = SceneState.empty().copyWith(
    fixtures: [_fixture('f3', 'Orion', power: 0.25, cct: 5600)],
  );
  return ProjectStructure(
    scenes: [
      SceneItem(id: 's1', name: 'Сцена 1', shots: [
        Shot(id: 'sh1', number: '1', sceneState: shot1State),
        Shot(id: 'sh2', number: '2', sceneState: shot2State),
      ]),
    ],
    currentSceneId: 's1',
    currentShotId: 'sh1',
    scriptScenes: const [
      ScriptScene(id: 's1', heading: 'ИНТ. КУХНЯ — ДЕНЬ'),
    ],
  );
}

void main() {
  test('строки ведомости: приборы кадров с гелем, DMX и позицией', () {
    final rows = buildLightStatementRows(_structure(), gelsById: _gelsById);
    expect(rows, hasLength(3));
    expect(rows[0].sceneHeading, 'ИНТ. КУХНЯ — ДЕНЬ');
    expect(rows[0].shotNumber, '1');
    expect(rows[0].fixtureModel, 'SkyPanel S60');
    expect(rows[0].manufacturer, 'ARRI');
    expect(rows[0].powerPercent, 80);
    expect(rows[0].cctK, 3200);
    expect(rows[0].gelLabel, contains('Lee'));
    expect(rows[0].gelLabel, contains('201'));
    expect(rows[0].dmxUniverse, '2');
    expect(rows[0].dmxAddress, '15');
    expect(rows[0].positionText, '(1.0, 2.0, 2.5)');
    expect(rows[1].dmxUniverse, '—');
    expect(rows[2].shotNumber, '2');
    expect(rows[2].powerPercent, 25);
    expect(rows[2].cctK, 5600);
  });

  test('Excel: файл пишется и начинается с PK (zip-контейнер)', () async {
    final tmp = await Directory.systemTemp.createTemp('gaffer_lightstmt_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    final path = '${tmp.path}/statement.xlsx';
    await exportLightStatementToExcel(
        buildLightStatementRows(_structure(), gelsById: _gelsById), path);
    final bytes = await File(path).readAsBytes();
    expect(bytes.length, greaterThan(1000));
    expect(bytes.sublist(0, 2), [80, 75]);
  });

  test('PDF: заголовок, вложенный шрифт, таблица', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await buildLightStatementPdf(
        buildLightStatementRows(_structure(), gelsById: _gelsById),
        projectTitle: 'Тестовый проект');
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(8000));
    expect(latin1.decode(bytes), contains('/FontFile'));
  });
}
