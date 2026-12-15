/// Фаза 2, шаг 2.6: сборка сцены из сценария — план, дедуп, применение
/// одним undo, аддитивная совместимость JSON (sourceBlockId/linkedBlockIds).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/script_assembly_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

ScriptScene _script() => const ScriptScene(
      id: 's1',
      heading: 'ИНТ. КУХНЯ — ДЕНЬ',
      blocks: [
        ScriptBlock(id: 'b-action-1', kind: kScriptBlockAction, text: 'Стол. Свет.', order: 0),
        ScriptBlock(id: 'b-remark-1', kind: kScriptBlockRemark, text: '(пауза)', order: 1),
        ScriptBlock(id: 'b-d1', kind: kScriptBlockDialogue, character: 'МАША', text: 'Привет.', order: 2),
        ScriptBlock(id: 'b-d2', kind: kScriptBlockDialogue, character: 'ПЕТЯ', text: 'Здравствуй, Маша.', order: 3),
        ScriptBlock(id: 'b-action-2', kind: kScriptBlockAction, text: 'Окно.', order: 4),
      ],
    );

void main() {
  group('планировщик', () {
    test('персонажи, актёры, реплики, маркеры и кадры по действиям', () {
      var n = 0;
      final plan = planScriptAssembly(
        script: _script(),
        scene: SceneState.empty(),
        pairedScene: const SceneItem(id: 's1', name: 'ИНТ. КУХНЯ — ДЕНЬ'),
        newId: () => 'id-${n++}',
      );

      expect(plan.newCharacters.map((c) => c.name), ['МАША', 'ПЕТЯ']);
      expect(plan.newActors, hasLength(2));
      expect(plan.newActors.every((a) => a.characterId != null), isTrue);
      expect(
        plan.newCharacters.map((c) => c.actorId),
        plan.newActors.map((a) => a.id),
        reason: 'двусторонняя связь персонаж↔актёр',
      );

      expect(plan.newReplicas, hasLength(2));
      final d1 = estimateReplicaDuration('Привет.');
      final d2 = estimateReplicaDuration('Здравствуй, Маша.');
      expect(plan.newReplicas[0].start, 1.5, reason: 'первое действие — минимум 1.5 с');
      expect(plan.newReplicas[0].duration, d1);
      expect(plan.newReplicas[0].sourceBlockId, 'b-d1');
      expect(plan.newReplicas[1].start, 1.5 + d1);
      expect(plan.newReplicas[1].duration, d2);

      expect(plan.newMarkers.single.text, '(пауза)');
      expect(plan.newMarkers.single.time, 1.5);
      expect(plan.newMarkers.single.sourceBlockId, 'b-remark-1');

      expect(plan.newShots, hasLength(2));
      expect(plan.newShots[0].number, '1');
      expect(plan.newShots[0].description, 'Стол. Свет.');
      expect(plan.newShots[0].miseStart, 0);
      expect(plan.newShots[0].durationSeconds, 1.5 + d1 + d2);
      expect(plan.newShots[0].linkedBlockIds, ['b-action-1']);
      expect(plan.newShots[1].number, '2');
      expect(plan.newShots[1].miseStart, 1.5 + d1 + d2);
      expect(plan.newShots[1].linkedBlockIds, ['b-action-2']);
      expect(plan.newShots[0].sceneState.actors, hasLength(2),
          reason: 'снимок кадра содержит собранных актёров');

      expect(plan.assembledScene.actors, hasLength(2));
      expect(plan.assembledScene.replicas, hasLength(2));
      expect(plan.skippedDuplicates, 0);
    });

    test('повторный план по собранной сцене пуст и считает дубли', () {
      var n = 0;
      String id() => 'id-${n++}';
      final first = planScriptAssembly(
        script: _script(),
        scene: SceneState.empty(),
        pairedScene: const SceneItem(id: 's1', name: 'ИНТ. КУХНЯ — ДЕНЬ'),
        newId: id,
      );
      final second = planScriptAssembly(
        script: _script(),
        scene: first.assembledScene,
        pairedScene: SceneItem(
            id: 's1', name: 'ИНТ. КУХНЯ — ДЕНЬ', shots: first.newShots),
        newId: id,
      );
      expect(second.isEmpty, isTrue);
      expect(second.skippedDuplicates, 5);
    });

    test('существующий актёр по имени не дублируется, а связывается', () {
      final scene = SceneState.empty().addActor(
        const Actor(id: 'a1', name: 'МАША', position: Point(0, 0)),
      );
      final plan = planScriptAssembly(
        script: _script(),
        scene: scene,
        pairedScene: const SceneItem(id: 's1', name: 'X'),
        newId: () => 'id-x',
      );
      expect(plan.newActors.map((a) => a.name), ['ПЕТЯ']);
      expect(plan.updatedActors.single.id, 'a1');
      expect(plan.updatedActors.single.characterId, isNotNull);
      expect(plan.newCharacters.first.name, 'МАША');
      expect(plan.newCharacters.first.actorId, 'a1');
    });
  });

  group('применение', () {
    test('apply пишет сцену и кадры одним шагом undo', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final ctrl = c.read(shotControllerProvider.notifier);
      final sceneId = c.read(shotControllerProvider).currentSceneId!;
      ctrl.addScriptBlock(sceneId, kScriptBlockAction, text: 'Стол. Свет.');
      ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
          character: 'МАША', text: 'Привет.');

      final structure = c.read(shotControllerProvider);
      final plan = planScriptAssembly(
        script: structure.currentScriptScene!,
        scene: c.read(sceneControllerProvider),
        pairedScene: structure.currentScene!,
      );
      final depthBefore = c.read(undoManagerProvider).undoStack.length;
      ctrl.applyScriptAssembly(sceneId, plan);

      expect(c.read(undoManagerProvider).undoStack.length, depthBefore + 1);
      expect(c.read(sceneControllerProvider).actors, hasLength(1));
      expect(c.read(sceneControllerProvider).replicas, hasLength(1));
      expect(c.read(shotControllerProvider).currentScene!.shots, hasLength(1));

      // Фаза C: сборка создала карточку-черновик персонажа тем же шагом.
      expect(c.read(shotControllerProvider).characterCards, hasLength(1));
      expect(c.read(shotControllerProvider).characterCards.single.name, 'МАША');

      c.read(undoManagerProvider.notifier).undo();
      expect(c.read(sceneControllerProvider).actors, isEmpty);
      expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);
      expect(c.read(shotControllerProvider).characterCards, isEmpty);
      // Блоки сценария при этом на месте (undo сборки, а не правок текста).
      expect(c.read(shotControllerProvider).currentScriptScene!.blocks,
          hasLength(2));
    });
  });

  group('совместимость JSON', () {
    test('старые поля без новых ключей грузятся; новые переживают круг', () {
      final old = Replica.fromJson(
          {'id': 'r1', 'text': 'Привет.', 'start': 1.0, 'duration': 2.0});
      expect(old.sourceBlockId, '');
      final shot = Shot.fromJson({
        'id': 'sh1',
        'number': '1',
        'sceneState': SceneState.empty().toJson(),
      });
      expect(shot.linkedBlockIds, isEmpty);

      final replica = const Replica(
          id: 'r2', text: 'Да.', start: 0, duration: 1, sourceBlockId: 'b1');
      expect(Replica.fromJson(replica.toJson()).sourceBlockId, 'b1');

      final linkedShot = Shot(
        id: 'sh2',
        number: '2',
        sceneState: SceneState.empty(),
        linkedBlockIds: const ['b1'],
      );
      expect(Shot.fromJson(linkedShot.toJson()).linkedBlockIds, ['b1']);
    });
  });
}
