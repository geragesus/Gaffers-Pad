/// R7: настройки локации (тип/сетка/снап), шаблоны, применение шаблона.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/location_templates.dart';
import 'package:gaffers_pad/services/tools/snap_utils.dart';

void main() {
  group('настройки локации в SceneState', () {
    test('дефолты старых файлов: interior, сетка вкл, шаг 0.1', () {
      final s = SceneState.fromJson(const {});
      expect(s.locationType, 'interior');
      expect(s.showGrid, isTrue);
      expect(s.snapStepM, 0.1);
      // Дефолты не пишутся в JSON (обратная совместимость).
      expect(s.toJson().containsKey('locationType'), isFalse);
      expect(s.toJson().containsKey('showGrid'), isFalse);
      expect(s.toJson().containsKey('snapStepM'), isFalse);
    });

    test('недефолтные значения round-trip через JSON', () {
      const s = SceneState(locationType: 'exterior', showGrid: false, snapStepM: 0.5);
      final back = SceneState.fromJson(s.toJson());
      expect(back.locationType, 'exterior');
      expect(back.showGrid, isFalse);
      expect(back.snapStepM, 0.5);
      expect(back, s);
    });

    test('мусор в JSON приводится к дефолтам', () {
      final s = SceneState.fromJson(
          {'locationType': 'castle', 'snapStepM': 0.33, 'showGrid': true});
      expect(s.locationType, 'interior');
      expect(s.snapStepM, 0.1);
    });
  });

  group('snapToGrid по шагу R7', () {
    test('шаги 0.1/0.25/0.5/1', () {
      expect(snapToGrid(const Offset(1.13, 2.62), 0.1), const Offset(1.1, 2.6));
      expect(snapToGrid(const Offset(1.13, 2.62), 0.25), const Offset(1.25, 2.5));
      expect(snapToGrid(const Offset(1.13, 2.62), 0.5), const Offset(1.0, 2.5));
      expect(snapToGrid(const Offset(1.13, 2.62), 1.0), const Offset(1.0, 3.0));
    });

    test('неизвестный шаг сводится к 0.1; snapToGrid01 не изменился', () {
      expect(snapToGrid(const Offset(1.13, 2.62), 0.33), const Offset(1.1, 2.6));
      expect(snapToGrid01(const Offset(1.13, 2.62)), const Offset(1.1, 2.6));
    });
  });

  group('шаблоны локаций', () {
    test('список непустой, id уникальны, все с геометрий', () {
      expect(locationTemplates.length, greaterThanOrEqualTo(6));
      expect(locationTemplates.map((t) => t.id).toSet(),
          hasLength(locationTemplates.length));
      for (final t in locationTemplates) {
        expect(t.walls, isNotEmpty, reason: t.id);
        expect(t.name, isNotEmpty);
        expect(t.description, isNotEmpty);
      }
    });

    test('типы: интерьеры, натура, павильон', () {
      expect(locationTemplates.any((t) => t.id == 'studio-pavilion' && t.locationType == 'studio'), isTrue);
      expect(locationTemplates.where((t) => t.locationType == 'exterior').length, 2);
      expect(locationTemplates.where((t) => t.locationType == 'interior').length, 4);
    });

    test('павильон: высокие стены, стойки и шёлковые рамы', () {
      final t = locationTemplates.firstWhere((e) => e.id == 'studio-pavilion');
      expect(t.walls.every((w) => w.height >= 5.0), isTrue);
      expect(t.stands.length, greaterThanOrEqualTo(4));
      expect(t.flags, isNotEmpty);
    });

    test('применение заменяет геометрию, не трогает актёров/приборы', () {
      final base = SceneState(
        walls: const [],
        furniture: const [],
        actors: const [],
        locationType: 'interior',
      );
      final tpl = locationTemplates.firstWhere((e) => e.id == 'cafe');
      final applied = applyLocationTemplate(base, tpl);
      expect(applied.walls.length, tpl.walls.length);
      expect(applied.openings.length, tpl.openings.length);
      expect(applied.furniture.length, tpl.furniture.length);
      expect(applied.locationType, 'interior');
      // Открытия привязаны к существующим стенам шаблона.
      final wallIds = applied.walls.map((w) => w.id).toSet();
      expect(applied.openings.every((o) => wallIds.contains(o.wallId)), isTrue);
      // Детерминированный повторный билд — те же id.
      final again = applyLocationTemplate(base, tpl);
      expect(again.walls.map((w) => w.id), applied.walls.map((w) => w.id));
    });

    test('шаблон переживает JSON round-trip сцены', () {
      final applied = applyLocationTemplate(
          const SceneState(), locationTemplates.first);
      final back = SceneState.fromJson(applied.toJson());
      expect(back.walls.length, applied.walls.length);
      expect(back.openings.length, applied.openings.length);
      expect(back.locationType, applied.locationType);
    });
  });
}
