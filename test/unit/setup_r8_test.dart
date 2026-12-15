/// R8: шаблоны сетапов, генератор ферм, ключи света кадра.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/light_key.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/library_manager.dart';
import 'package:gaffers_pad/services/setup_templates.dart';

FixtureLibraryEntry _entry(String model) => FixtureLibraryEntry(
      id: 'e-$model',
      model: model,
      manufacturer: 'Test',
      category: 'LED Fresnel',
      wattage: 300,
      photometricData: const PhotometricData(
        lumens: 1000,
        beamAngle: 30,
        fieldAngle: 50,
        colorTemperature: 5600,
      ),
    );

void main() {
  group('шаблоны сетапов', () {
    test('список непустой, модели из каталога приложения', () {
      expect(setupTemplates.length, greaterThanOrEqualTo(5));
      expect(setupTemplates.map((t) => t.id).toSet(),
          hasLength(setupTemplates.length));
      for (final t in setupTemplates) {
        expect(t.fixtureModel, isNotEmpty, reason: t.id);
        expect(t.standMaxM, greaterThan(t.standMinM), reason: t.id);
      }
    });

    test('сборка: стойка + прибор на высоте стойки, привязан к стойке', () {
      final tpl =
          setupTemplates.firstWhere((t) => t.id == 'cstand-fresnel');
      var n = 0;
      final r = buildSetup(
        scene: const SceneState(),
        template: tpl,
        entry: _entry(tpl.fixtureModel),
        standHeightM: 2.0,
        tiltDeg: -20,
        x: 3,
        y: 4,
        newId: () => 'id${n++}',
      );
      expect(r.scene.stands, hasLength(1));
      expect(r.scene.fixtures, hasLength(1));
      final stand = r.scene.stands.single;
      final fixture = r.scene.fixtures.single;
      expect(fixture.standId, stand.id);
      expect(fixture.position.z, stand.currentHeight);
      expect(fixture.headTilt, -20);
      expect(r.warnings, isEmpty);
    });

    test('высота вне диапазона клампится с предупреждением', () {
      final tpl =
          setupTemplates.firstWhere((t) => t.id == 'baby-spot');
      final r = buildSetup(
        scene: const SceneState(),
        template: tpl,
        entry: _entry(tpl.fixtureModel),
        standHeightM: 9,
        x: 0,
        y: 0,
        newId: () => 'x',
      );
      expect(r.scene.stands.single.currentHeight, tpl.standMaxM);
      expect(r.warnings, isNotEmpty);
    });

    test('рама 6×6: вторая стойка и флаг между ними', () {
      final tpl = setupTemplates.firstWhere((t) => t.id == 'frame-6x6');
      var n = 0;
      final r = buildSetup(
        scene: const SceneState(),
        template: tpl,
        entry: _entry(tpl.fixtureModel),
        standHeightM: tpl.defaultHeightM,
        x: 0,
        y: 0,
        newId: () => 'id${n++}',
      );
      expect(r.scene.stands, hasLength(2));
      expect(r.scene.stands.last.position.x, 6.0);
      expect(r.scene.flags, hasLength(1));
      expect(r.scene.flags.single.width, 6.0);
      expect(r.scene.flags.single.position.x, 3.0);
    });
  });

  group('генератор ферм', () {
    test('сегменты 3+2+1 и остаток', () {
      expect(trussSegments(6), [3.0, 2.0, 1.0]);
      expect(trussSegments(7), [3.0, 2.0, 1.0, 1.0]);
      expect(trussSegments(4.5), [3.0, 1.0, 0.5]);
      expect(trussSegments(0.4), [0.4]);
      expect(trussSegments(0), isEmpty);
      expect(trussSegments(-2), isEmpty);
    });

    test('башни на стыках сегментов вдоль X', () {
      var n = 0;
      final r = buildTruss(
        scene: const SceneState(),
        totalLengthM: 6,
        heightM: 4.5,
        x: 1,
        y: 2,
        newId: () => 't${n++}',
      );
      expect(r.towerCount, 4);
      expect(r.scene.stands.map((s) => s.position.x), [1.0, 4.0, 6.0, 7.0]);
      expect(r.scene.stands.every((s) => s.position.y == 2), isTrue);
      expect(r.warnings, isEmpty);
      // Балки по сегментам [3,2,1] и клампы на всех стыках (хвост R8).
      final beams = r.scene.furniture.where((f) => f.type == 'Ферма').toList();
      expect(beams.map((f) => f.size.width), [3.0, 2.0, 1.0]);
      expect(beams.map((f) => f.position.x), [2.5, 5.0, 6.5]);
      expect(beams.every((f) => f.objectHeight == 4.5), isTrue);
      final clamps =
          r.scene.furniture.where((f) => f.type == 'Кламп фермы').toList();
      expect(clamps.map((f) => f.position.x), [1.0, 4.0, 6.0, 7.0]);
    });

    test('ферма с каталогом: стойки, балки по кускам, клампы со stem', () {
      var n = 0;
      final r = buildTruss(
        scene: SceneState.empty(),
        totalLengthM: 3,
        heightM: 4,
        x: 0,
        y: 5,
        newId: () => 't${n++}',
        towerCatalogStem: '16_crank_stand',
        clampCatalogStem: '57_truss_clamp_coupler',
        beamStemsByMm: const {
          1000: '49_truss_quad_1000',
          2000: '50_truss_quad_2000',
        },
      );
      expect(r.scene.stands.every((s) => s.catalogStem == '16_crank_stand'),
          isTrue);
      final beams =
          r.scene.furniture.where((f) => f.type == 'Ферма').toList();
      // Сегмент 3 м нарезается 2000+1000.
      expect(beams.map((f) => f.catalogStem),
          ['50_truss_quad_2000', '49_truss_quad_1000']);
      expect(beams.map((f) => f.size.width), [2.0, 1.0]);
      expect(
          r.scene.furniture
              .where((f) => f.type == 'Кламп фермы')
              .every((f) => f.catalogStem == '57_truss_clamp_coupler'),
          isTrue);
    });
  });

  group('ключи света кадра', () {
    const keys = [
      LightKey(fixtureId: 'f', time: 0, power: 0.2, colorTemperature: 3200),
      LightKey(fixtureId: 'f', time: 4, power: 1.0, colorTemperature: 5600),
      LightKey(fixtureId: 'g', time: 2, power: 0.5),
    ];

    test('интерполяция мощности и CCT, края и отсутствие ключей', () {
      expect(lightPowerAt(keys, 'f', 0), 0.2);
      expect(lightPowerAt(keys, 'f', 2), closeTo(0.6, 1e-9));
      expect(lightPowerAt(keys, 'f', 99), 1.0);
      expect(lightPowerAt(keys, 'missing', 1), isNull);
      expect(lightCctAt(keys, 'f', 2), 4400);
      expect(lightCctAt(keys, 'g', 2), isNull);
    });

    test('JSON round-trip ключа и кадра со старыми файлами', () {
      final k = LightKey.fromJson(
          const LightKey(fixtureId: 'f', time: 1.5, power: 0.75, colorTemperature: 4300)
              .toJson());
      expect(k.power, 0.75);
      expect(k.colorTemperature, 4300);

      final shot = Shot(
        id: 's',
        number: '1',
        sceneState: SceneState.empty(),
        lightKeys: keys,
      );
      final back = Shot.fromJson(shot.toJson());
      expect(back.lightKeys.length, 3);
      final legacy = Shot.fromJson(shot.toJson()..remove('lightKeys'));
      expect(legacy.lightKeys, isEmpty);
    });
  });
}
