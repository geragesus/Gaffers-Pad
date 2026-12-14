/// Фаза 2, шаг 2.2: модель сценария (сцены/блоки со стабильными id),
/// интеграция в структуру проекта, миграцию v2 и файловый round-trip.
/// Старые файлы без scriptScenes должны открываться с пустыми блоками.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_migration.dart';
import 'package:gaffers_pad/services/project_serializer.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

ShotController _controller(ProviderContainer c) =>
    c.read(shotControllerProvider.notifier);

String _firstScriptBlockId(ProviderContainer c) =>
    c.read(shotControllerProvider).scriptScenes.first.blocks.first.id;

void main() {
  group('модель', () {
    test('ScriptBlock JSON round-trip и терпимый fromJson', () {
      const block = ScriptBlock(
        id: 'b1',
        kind: kScriptBlockDialogue,
        character: 'МАША',
        text: 'Привет.',
        order: 2,
      );
      final restored = ScriptBlock.fromJson(block.toJson());
      expect(restored.id, 'b1');
      expect(restored.kind, kScriptBlockDialogue);
      expect(restored.character, 'МАША');
      expect(restored.text, 'Привет.');
      expect(restored.order, 2);

      final garbage = ScriptBlock.fromJson({'id': 7, 'kind': 42});
      expect(garbage.kind, kScriptBlockAction);
      expect(garbage.text, '');
    });

    test('ScriptScene: блоки без поля, битые элементы пропускаются', () {
      final noBlocks = ScriptScene.fromJson({'id': 's1', 'heading': 'ИНТ.'});
      expect(noBlocks.blocks, isEmpty);
      expect(noBlocks.durationSeconds, 60);

      final mixed = ScriptScene.fromJson({
        'id': 's1',
        'heading': 'ИНТ.',
        'blocks': [
          {'id': 'b1', 'kind': 'action', 'text': 'Действие', 'order': 0},
          'мусор',
          {'id': 'b2', 'kind': 'dialogue', 'character': 'А', 'text': 'Реплика'},
        ],
      });
      expect(mixed.blocks.map((b) => b.id), ['b1', 'b2']);
      expect(mixed.sortedBlocks.first.id, 'b1');
    });
  });

  group('контроллер', () {
    late ProviderContainer c;
    setUp(() {
      c = ProviderContainer();
      addTearDown(c.dispose);
    });

    test('addScene создаёт парную сцену сценария с тем же id', () {
      final ctrl = _controller(c);
      ctrl.addScene('ИНТ. КУХНЯ — ДЕНЬ');
      final structure = c.read(shotControllerProvider);
      final script = structure.scriptScenes.last;
      expect(script.id, structure.currentSceneId);
      expect(script.heading, 'ИНТ. КУХНЯ — ДЕНЬ');
      expect(structure.currentScriptScene?.id, script.id);
    });

    test('блоки: add/update/move/delete и перенумеровка', () {
      final ctrl = _controller(c);
      final sceneId = c.read(shotControllerProvider).currentSceneId!;
      ctrl.addScriptBlock(sceneId, kScriptBlockAction, text: 'Действие');
      ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
          character: 'МАША', text: 'Первая реплика');
      ctrl.addScriptBlock(sceneId, kScriptBlockRemark, text: 'Ремарка');

      var blocks = c.read(shotControllerProvider).currentScriptScene!.blocks;
      expect(blocks.map((b) => b.order), [0, 1, 2]);

      ctrl.updateScriptBlock(sceneId, blocks[1].id, text: 'Вторая реплика');
      blocks = c.read(shotControllerProvider).currentScriptScene!.blocks;
      expect(blocks[1].text, 'Вторая реплика');
      expect(blocks[1].character, 'МАША');

      ctrl.moveScriptBlock(sceneId, blocks[2].id, -1);
      blocks = c.read(shotControllerProvider).currentScriptScene!.blocks;
      expect(blocks.map((b) => b.kind),
          [kScriptBlockAction, kScriptBlockRemark, kScriptBlockDialogue]);
      expect(blocks.map((b) => b.order), [0, 1, 2]);

      final firstId = blocks.first.id;
      ctrl.deleteScriptBlock(sceneId, firstId);
      blocks = c.read(shotControllerProvider).currentScriptScene!.blocks;
      expect(blocks.map((b) => b.id), hasLength(2));
      expect(blocks.map((b) => b.order), [0, 1]);
    });

    test('undo возвращает удалённый блок', () {
      final ctrl = _controller(c);
      final sceneId = c.read(shotControllerProvider).currentSceneId!;
      ctrl.addScriptBlock(sceneId, kScriptBlockAction, text: 'Действие');
      final blockId = _firstScriptBlockId(c);
      ctrl.deleteScriptBlock(sceneId, blockId);
      expect(c.read(shotControllerProvider).currentScriptScene!.blocks, isEmpty);

      c.read(undoManagerProvider.notifier).undo();
      final restored =
          c.read(shotControllerProvider).currentScriptScene!.blocks;
      expect(restored.single.id, blockId);
      expect(restored.single.text, 'Действие');
    });

    test('заголовок сценария синхронизирует имя сцены проекта', () {
      final ctrl = _controller(c);
      final sceneId = c.read(shotControllerProvider).currentSceneId!;
      ctrl.renameScriptSceneHeading(sceneId, 'ЭКСТ. УЛИЦА — НОЧЬ');
      expect(c.read(shotControllerProvider).currentScriptScene!.heading,
          'ЭКСТ. УЛИЦА — НОЧЬ');
      expect(c.read(shotControllerProvider).currentScene!.name,
          'ЭКСТ. УЛИЦА — НОЧЬ');
    });

    test('loadFromJson без scriptScenes выводит их из сцен', () {
      final ctrl = _controller(c);
      ctrl.loadFromJson({
        'scenes': [
          {'id': 'sx', 'name': 'ИНТ. X', 'description': 'описание', 'shots': []},
        ],
        'currentSceneId': 'sx',
      });
      final script = c.read(shotControllerProvider).currentScriptScene!;
      expect(script.id, 'sx');
      expect(script.heading, 'ИНТ. X');
      expect(script.blocks, isEmpty);
    });
  });

  group('миграция и формат', () {
    test('buildV2 сохраняет явные блоки сценария как есть', () {
      final v2 = buildV2(
        sceneJson: SceneState.empty().toJson(),
        structureJson: {
          'scenes': [
            {'id': 's1', 'name': 'ИНТ. КУХНЯ — ДЕНЬ', 'shots': []},
          ],
          'scriptScenes': [
            {
              'id': 's1',
              'heading': 'ИНТ. КУХНЯ — ДЕНЬ',
              'order': 0,
              'blocks': [
                {'id': 'b1', 'kind': 'action', 'text': 'Стол. Свет.', 'order': 0},
                {
                  'id': 'b2',
                  'kind': 'dialogue',
                  'character': 'МАША',
                  'text': 'Привет.',
                  'order': 1,
                },
              ],
            },
          ],
        },
      );
      final scriptScenes = v2['scriptScenes'] as List;
      final blocks = (scriptScenes.single as Map)['blocks'] as List;
      expect(blocks.map((b) => (b as Map)['id']), ['b1', 'b2']);
      expect((blocks[1] as Map)['character'], 'МАША');
    });

    test('buildV2 без scriptScenes выводит их пустыми (старое поведение)', () {
      final v2 = buildV2(
        sceneJson: SceneState.empty().toJson(),
        structureJson: {
          'scenes': [
            {'id': 's1', 'name': 'Сцена 1', 'shots': []},
          ],
        },
      );
      final script = (v2['scriptScenes'] as List).single as Map;
      expect(script['id'], 's1');
      expect(script['blocks'], isEmpty);
    });

    test('structureFromV2 пробрасывает блоки в структуру', () {
      final structure = structureFromV2({
        'locations': [
          {'geometry': <String, dynamic>{}, 'baseLighting': <String, dynamic>{}},
        ],
        'scriptScenes': [
          {
            'id': 's1',
            'heading': 'ИНТ. X',
            'blocks': [
              {'id': 'b9', 'kind': 'remark', 'text': 'Пауза.', 'order': 0},
            ],
          },
        ],
        'miseScenes': <dynamic>[],
        'shots': <dynamic>[],
      });
      final script = (structure['scriptScenes'] as List).single as Map;
      final blocks = script['blocks'] as List;
      expect((blocks.single as Map)['id'], 'b9');
      expect((blocks.single as Map)['kind'], 'remark');
    });

    test('файловый round-trip: блоки переживают save/load', () async {
      final tmp = await Directory.systemTemp.createTemp('gaffer_script_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final path = '${tmp.path}/script.gpd';
      await ProjectSerializer().save(
        SceneState.empty(),
        path,
        projectStructure: {
          'scenes': [
            {'id': 's1', 'name': 'ИНТ. X', 'shots': []},
          ],
          'currentSceneId': 's1',
          'scriptScenes': [
            {
              'id': 's1',
              'heading': 'ИНТ. X',
              'blocks': [
                {'id': 'b1', 'kind': 'action', 'text': 'Действие.', 'order': 0},
              ],
            },
          ],
        },
      );
      final loaded = await ProjectDeserializer().load(path);
      final script = (loaded.projectStructure!['scriptScenes'] as List)
          .single as Map;
      final blocks = script['blocks'] as List;
      expect((blocks.single as Map)['text'], 'Действие.');
      // И файл на диске — валидный v2 JSON с теми же блоками.
      final raw = jsonDecode(await File(path).readAsString()) as Map;
      expect(raw['version'], '2.0');
    });
  });
}
