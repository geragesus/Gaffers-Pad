/// Шаг 2: модель кадра, контроллер кадров, undo-история структуры.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/project_serializer.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

void main() {
  group('Shot: новые поля', () {
    test('старый JSON без miseStart/format: значения по умолчанию', () {
      final shot = Shot.fromJson({
        'id': 's1',
        'number': '1',
        'description': 'Тест',
        'durationSeconds': 6,
        'type': 'wide',
        'sceneState': const SceneState().toJson(),
      });
      expect(shot.miseStart, 0);
      expect(shot.format, '16:9');
      expect(shot.type.labelRu, 'Общий');
    });

    test('miseStart/format сохраняются; дефолты не пишутся', () {
      const base = Shot(
        id: 's1',
        number: '1',
        sceneState: SceneState(),
      );
      expect(base.toJson().containsKey('miseStart'), isFalse);
      expect(base.toJson().containsKey('format'), isFalse);

      const custom = Shot(
        id: 's2',
        number: '2',
        sceneState: SceneState(),
        miseStart: 7.5,
        format: '2.39:1',
      );
      final back = Shot.fromJson(custom.toJson());
      expect(back.miseStart, 7.5);
      expect(back.format, '2.39:1');
      expect(back.copyWith(miseStart: 3).miseStart, 3);
    });
  });

  group('ShotController: кадровые операции и undo структуры', () {
    ProviderContainer makeContainer() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    test('addShot, duplicateShot, moveShot, removeShot + undoStructure', () {
      final c = makeContainer();
      final ctrl = c.read(shotControllerProvider.notifier);
      expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);

      ctrl.addShot(number: '1', description: 'Первый');
      ctrl.addShot(number: '2', description: 'Второй');
      var shots = c.read(shotControllerProvider).currentScene!.shots;
      expect(shots.map((s) => s.number), ['1', '2']);

      final firstId = shots.first.id;
      ctrl.duplicateShot(firstId);
      shots = c.read(shotControllerProvider).currentScene!.shots;
      expect(shots.length, 3);
      expect(shots[1].description, 'Первый');
      expect(shots[1].id, isNot(firstId));
      expect(c.read(shotControllerProvider).currentShotId, shots[1].id);

      ctrl.moveShot(shots[1].id, 1); // дубль после второго
      shots = c.read(shotControllerProvider).currentScene!.shots;
      expect(shots.map((s) => s.number), ['1', '2', '1']);

      ctrl.updateShot(shots.first.id,
          (s) => s.copyWith(miseStart: 3, format: '4:3', type: ShotType.closeUp));
      var updated = c.read(shotControllerProvider).currentScene!.shots.first;
      expect(updated.miseStart, 3);
      expect(updated.format, '4:3');
      expect(updated.type, ShotType.closeUp);

      // Откат метаданных, затем перестановки, затем дубля — по одному шагу.
      c.read(undoManagerProvider.notifier).undo();
      updated = c.read(shotControllerProvider).currentScene!.shots.first;
      expect(updated.miseStart, 0);
      c.read(undoManagerProvider.notifier).undo();
      shots = c.read(shotControllerProvider).currentScene!.shots;
      expect(shots.map((s) => s.number), ['1', '1', '2']);

      ctrl.removeShot(shots.first.id);
      expect(c.read(shotControllerProvider).currentScene!.shots.length, 2);
      c.read(undoManagerProvider.notifier).undo();
      expect(c.read(shotControllerProvider).currentScene!.shots.length, 3);

      // История исчерпана после всех откатов — undo снова по кадрам создания.
      expect(c.read(undoManagerProvider).canUndo, isTrue);
    });

    test('moveShot на границах и дубль несуществующего — без изменений и без истории', () {
      final c = makeContainer();
      final ctrl = c.read(shotControllerProvider.notifier);
      ctrl.addShot(number: '1');
      final before = c.read(shotControllerProvider);
      ctrl.moveShot(before.currentShotId!, -1);
      ctrl.duplicateShot('nonexistent');
      // История не выросла: один undo откатывает само добавление.
      c.read(undoManagerProvider.notifier).undo();
      expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);
      expect(c.read(undoManagerProvider).canUndo, isFalse);
    });
  });

  group('пример: структура с тремя кадрами', () {
    test('buildExampleStructure: 3 кадра, тайминг и форматы', () {
      final scene = buildExampleProject();
      final structure = buildExampleStructure(scene);
      final scenes = structure['scenes'] as List;
      final shots = (scenes.first as Map)['shots'] as List;
      expect(shots.length, 3);
      final first = shots.first as Map;
      expect(first['number'], '1');
      expect(first['type'], 'wide');
      final second = shots[1] as Map;
      expect(second['miseStart'], 7.0);
      expect(second['durationSeconds'], 7.0);
    });

    test('round-trip .gpd со структурой: кадры и поля кадра переживают сохранение', () async {
      final serializer = ProjectSerializer();
      final path = 'docs/examples/kitchen-example.gpd';
      final scene = buildExampleProject();
      await serializer.save(scene, path,
          projectStructure: buildExampleStructure(scene));
      final loaded = await ProjectDeserializer().load(path);
      final scenes = (loaded.projectStructure?['scenes'] as List?) ?? [];
      expect(scenes, isNotEmpty);
      final shots = (scenes.first as Map)['shots'] as List;
      expect(shots.length, 3);
      final second = shots[1] as Map;
      expect(second['miseStart'], 7.0);
      expect(second['format'], '16:9');
      final third = shots[2] as Map;
      expect(third['type'], 'closeUp');
      // Камера кадра — первая камера снапшота (Шаг 3).
      final snap = third['sceneState'] as Map;
      final snapCams = snap['cameras'] as List;
      expect(snapCams.length, 1);
      expect(((snapCams.first as Map))['id'], 'example-camera-3');
      // Точки камеры и способ съёмки примера (Шаг 5) переживают round-trip.
      expect(third['support'], 'crane');
      expect((third['cameraPoints'] as List).length, 1);
      final secondLoaded = shots[1] as Map;
      expect(secondLoaded['support'], 'slider');
      expect((secondLoaded['cameraPoints'] as List).length, 2);
    });
  });
}
