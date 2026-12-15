/// Фаза 4, шаг 12: дельта света кадра от базовой схемы —
/// compute/apply/describe, сброс, копирование между кадрами,
/// перебазирование, пересчёт дельты при сохранении кадра.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/light_key.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/services/light_delta_service.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

Map<String, dynamic> _fixtureJson(String id, String model,
        {double power = 0.5}) =>
    {
      'id': id,
      'model': model,
      'manufacturer': 'ACME',
      'position': {'x': 1.0, 'y': 2.0, 'z': 2.5},
      'rotation': 10.0,
      'tilt': 20.0,
      'power': power,
      'photometricData': {
        'lumens': 1000.0,
        'beamAngle': 45.0,
        'fieldAngle': 90.0,
        'colorTemperature': 3200,
      },
    };

Fixture _fixture(String id, String model, {double power = 0.5}) =>
    Fixture.fromJson(_fixtureJson(id, model, power: power));

Map<String, dynamic> _structureJson() => {
      'scenes': [
        {
          'id': 's1',
          'name': 'Сцена 1',
          'shots': [
            {
              'id': 'sh1',
              'number': '1',
              'sceneState': {
                'fixtures': [
                  _fixtureJson('f1', 'Base', power: 0.5),
                  _fixtureJson('f2', 'Second', power: 0.8),
                ],
              },
            },
            {
              'id': 'sh2',
              'number': '2',
              'sceneState': {
                'fixtures': [_fixtureJson('f1', 'Base', power: 0.9)],
              },
            },
          ],
        },
      ],
      'currentSceneId': 's1',
      'currentShotId': 'sh1',
      'baseLighting': {
        'fixtures': [
          _fixtureJson('f1', 'Base', power: 0.5),
          _fixtureJson('f2', 'Second', power: 0.8),
        ],
        'stands': <dynamic>[],
      },
    };

ShotController _loaded(ProviderContainer c) {
  final ctrl = c.read(shotControllerProvider.notifier);
  ctrl.loadFromJson(_structureJson());
  return ctrl;
}

void main() {
  group('compute/apply/describe', () {
    test('добавлен/изменён/удалён считаются и применяются обратно', () {
      final base = [_fixture('f1', 'Base', power: 0.5), _fixture('f2', 'Second', power: 0.8)];
      final shot = [_fixture('f1', 'Base', power: 0.9), _fixture('f3', 'New', power: 1.0)];

      final delta = computeLightDelta(base, shot);
      final counts = lightDeltaCounts(delta);
      expect(counts.added, 1);
      expect(counts.changed, 1);
      expect(counts.removed, 1);
      expect(lightDeltaIsEmpty(delta), isFalse);

      final applied = applyLightDelta(base, delta);
      expect(applied.map((f) => f.id), ['f1', 'f3']);
      expect(applied.first.power, 0.9);

      final lines = describeLightDelta(base, delta);
      expect(lines.any((l) => l.contains('Добавлен') && l.contains('New')), isTrue);
      expect(lines.any((l) => l.contains('Изменён') && l.contains('90%')), isTrue);
      expect(lines.any((l) => l.contains('Удалён') && l.contains('Second')), isTrue);
    });

    test('одинаковые схемы — пустая дельта', () {
      final base = [_fixture('f1', 'Base')];
      expect(lightDeltaIsEmpty(computeLightDelta(base, base)), isTrue);
    });
  });

  group('уровни проигрывания (4.2)', () {
    test('интерполяция мощности и CCT по ключам, база без ключей', () {
      final f = _fixture('f1', 'Base', power: 0.8);
      const keys = [
        LightKey(fixtureId: 'f1', time: 0, power: 0, colorTemperature: 2800),
        LightKey(fixtureId: 'f1', time: 10, power: 1, colorTemperature: 5600),
      ];
      final mid = computeEffectiveLightLevels(keys, [f], 5).single;
      expect(mid.power, closeTo(0.5, 0.001));
      expect(mid.cct, 4200);

      final noKeys = computeEffectiveLightLevels(const [], [f], 5).single;
      expect(noKeys.power, 0.8);
      expect(noKeys.cct, 3200);

      final clamped = computeEffectiveLightLevels(keys, [f], 99).single;
      expect(clamped.power, 1.0);
      expect(clamped.cct, 5600);
    });
  });

  group('контроллер', () {
    late ProviderContainer c;
    setUp(() {
      c = ProviderContainer();
      addTearDown(c.dispose);
    });

    test('копирование света sh2→sh1 и сброс к базе (по шагу undo)', () {
      final ctrl = _loaded(c);
      expect(c.read(undoManagerProvider).undoStack, isEmpty);

      ctrl.copyLightingToShot('sh2', 'sh1');
      var shot1 = c.read(shotControllerProvider).scenes.single.shots[0];
      expect(shot1.sceneState.fixtures, hasLength(1));
      expect(shot1.sceneState.fixtures.single.power, 0.9);
      expect(lightDeltaIsEmpty(shot1.lightingOverride), isFalse);
      // sh1 — текущий кадр: живая сцена тоже обновилась.
      expect(c.read(sceneControllerProvider).fixtures, hasLength(1));
      expect(c.read(undoManagerProvider).undoStack, hasLength(1));

      ctrl.resetShotLightingToBase('sh1');
      shot1 = c.read(shotControllerProvider).scenes.single.shots[0];
      expect(shot1.sceneState.fixtures, hasLength(2));
      expect(shot1.sceneState.fixtures.first.power, 0.5);
      expect(shot1.lightingOverride, isEmpty);
      expect(c.read(undoManagerProvider).undoStack, hasLength(2));
    });

    test('перебазирование: база = схема sh2, дельты пересчитаны', () {
      final ctrl = _loaded(c);
      ctrl.setBaseLightingFromShot('sh2');

      final structure = c.read(shotControllerProvider);
      expect(structure.baseLightingFixtures.single.power, 0.9);
      final shot1 = structure.scenes.single.shots[0];
      // Снимок sh1 не изменился (2 прибора), дельта — от новой базы.
      expect(shot1.sceneState.fixtures, hasLength(2));
      final counts = lightDeltaCounts(shot1.lightingOverride);
      expect(counts.added, 1, reason: 'f2 теперь добавлен относительно базы');
      expect(counts.changed, 1, reason: 'f1: 0.9 (база) → 0.5 (кадр)');
      expect(counts.removed, 0);
      final shot2 = structure.scenes.single.shots[1];
      expect(shot2.lightingOverride, isEmpty);
    });

    test('сохранение кадра пересчитывает дельту от базы', () {
      final ctrl = _loaded(c);
      c.read(sceneControllerProvider.notifier).update(
            (s) => s.copyWith(
              fixtures: [_fixture('f1', 'Base', power: 0.3)],
            ),
          );
      ctrl.switchToShot('sh2'); // внутри — _saveCurrentShot для sh1

      final shot1 = c.read(shotControllerProvider).scenes.single.shots[0];
      final lines = describeLightDelta(
          c.read(shotControllerProvider).baseLightingFixtures,
          shot1.lightingOverride);
      expect(lines.any((l) => l.contains('30%')), isTrue,
          reason: 'мощность 0.3 должна попасть в дельту: $lines');
      expect(lightDeltaCounts(shot1.lightingOverride).removed, 1,
          reason: 'f2 удалён из кадра относительно базы');
    });
  });
}
