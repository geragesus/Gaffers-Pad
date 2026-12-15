/// Фаза B аниматика: карточки персонажей/локаций/реквизита —
/// модели, миграция v2 (аддитивно), контроллер и привязки к кадрам.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/cards.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/character_record.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_migration.dart';
import 'package:gaffers_pad/services/project_serializer.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

void main() {
  group('модели', () {
    test('CharacterCard round-trip и терпимый fromJson', () {
      const card = CharacterCard(
        id: 'c1',
        characterRecordId: 'rec1',
        name: 'МАША',
        age: 'adult',
        gender: 'f',
        build: 'slim',
        clothingByScene: {'s1': 'красное платье'},
        speechManner: 'тихая, с паузами',
        nnDescription: 'Женщина 30 лет, тёмные волосы',
        referenceImages: ['cards/masha-1.png'],
        notes: 'Главная героиня',
      );
      final restored = CharacterCard.fromJson(card.toJson());
      expect(restored.name, 'МАША');
      expect(restored.clothingByScene, {'s1': 'красное платье'});
      expect(restored.referenceImages, ['cards/masha-1.png']);
      expect(restored.nnDescription, contains('тёмные волосы'));

      final garbage = CharacterCard.fromJson({
        'id': 7,
        'referenceImages': 'не список',
        'clothingByScene': {'s1': 42},
      });
      expect(garbage.id, '7');
      expect(garbage.referenceImages, isEmpty);
      expect(garbage.clothingByScene, isEmpty);
    });

    test('LocationCard и PropCard round-trip', () {
      final loc = LocationCard.fromJson(const LocationCard(
        id: 'l1',
        name: 'Кухня',
        interiorExterior: 'Интерьер',
        timeOfDay: 'День',
        scriptSceneIds: ['s1'],
      ).toJson());
      expect(loc.name, 'Кухня');
      expect(loc.scriptSceneIds, ['s1']);

      final prop = PropCard.fromJson(const PropCard(
        id: 'p1',
        name: 'Чашка',
        referenceImage: 'cards/cup.png',
      ).toJson());
      expect(prop.referenceImage, 'cards/cup.png');
    });

    test('Shot.cardIds переживает JSON', () {
      final shot = Shot(
        id: 'sh1',
        number: '1',
        sceneState: SceneState.empty(),
        cardIds: const ['c1', 'l1'],
      );
      expect(Shot.fromJson(shot.toJson()).cardIds, ['c1', 'l1']);
      final legacy = Shot.fromJson({
        'id': 'sh2',
        'number': '2',
        'sceneState': SceneState.empty().toJson(),
      });
      expect(legacy.cardIds, isEmpty);
    });
  });

  group('миграция v2', () {
    test('buildV2 и structureFromV2 пробрасывают cards', () {
      final v2 = buildV2(
        sceneJson: SceneState.empty().toJson(),
        structureJson: {
          'scenes': [
            {'id': 's1', 'name': 'Сцена 1', 'shots': []},
          ],
          'cards': {
            'characters': [
              {'id': 'c1', 'name': 'МАША', 'nnDescription': 'Героиня'},
              'мусор',
            ],
            'locations': [
              {'id': 'l1', 'name': 'Кухня'},
            ],
            'props': [
              {'id': 'p1', 'name': 'Чашка'},
            ],
          },
        },
      );
      final cards = v2['cards'] as Map;
      expect((cards['characters'] as List), hasLength(1));
      expect(((cards['characters'] as List).single as Map)['name'], 'МАША');
      expect((cards['locations'] as List), hasLength(1));
      expect((cards['props'] as List), hasLength(1));

      final structure = structureFromV2(v2);
      final back = structure['cards'] as Map;
      expect((back['characters'] as List), hasLength(1));
    });

    test('v2 без cards — пустые списки, загрузка не падает', () {
      final structure = structureFromV2({
        'locations': [
          {'geometry': <String, dynamic>{}, 'baseLighting': <String, dynamic>{}},
        ],
        'scriptScenes': <dynamic>[],
        'miseScenes': <dynamic>[],
        'shots': <dynamic>[],
      });
      final cards = structure['cards'] as Map;
      expect(cards['characters'], isEmpty);
      expect(cards['locations'], isEmpty);
      expect(cards['props'], isEmpty);
    });

    test('файловый round-trip карточек', () async {
      final tmp = await Directory.systemTemp.createTemp('gaffer_cards_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });
      final path = '${tmp.path}/cards.gpd';
      await ProjectSerializer().save(
        SceneState.empty(),
        path,
        projectStructure: {
          'scenes': [
            {'id': 's1', 'name': 'Сцена 1', 'shots': []},
          ],
          'cards': {
            'characters': [
              {'id': 'c1', 'name': 'МАША'},
            ],
            'locations': [],
            'props': [],
          },
        },
      );
      final loaded = await ProjectDeserializer().load(path);
      final cards = loaded.projectStructure!['cards'] as Map;
      final chars = cards['characters'] as List;
      expect((chars.single as Map)['name'], 'МАША');
      final raw = jsonDecode(await File(path).readAsString()) as Map;
      expect(raw['version'], '2.0');
    });
  });

  group('контроллер', () {
    late ProviderContainer c;
    setUp(() {
      c = ProviderContainer();
      addTearDown(c.dispose);
    });

    test('карточка из записи персонажа: создание один раз, поля из записи', () {
      c.read(sceneControllerProvider.notifier).update(
            (s) => s.copyWith(characters: const [
              CharacterRecord(id: 'rec1', name: 'МАША', gender: 'f', build: 'slim'),
            ]),
          );
      final ctrl = c.read(shotControllerProvider.notifier);
      final id1 = ctrl.createCharacterCardFromRecord('rec1');
      final id2 = ctrl.createCharacterCardFromRecord('rec1');
      expect(id1, id2);
      final cards = c.read(shotControllerProvider).characterCards;
      expect(cards, hasLength(1));
      expect(cards.single.name, 'МАША');
      expect(cards.single.gender, 'f');
      expect(cards.single.build, 'slim');
      expect(cards.single.characterRecordId, 'rec1');
    });

    test('карточки из реплик сцены: без дублей, один undo', () {
      final ctrl = _loadedCtrl(c);
      final sceneId = c.read(shotControllerProvider).currentSceneId!;
      ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
          character: 'МАША', text: 'Привет.');
      ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
          character: 'ПЕТЯ', text: 'Здравствуй.');
      ctrl.addScriptBlock(sceneId, kScriptBlockDialogue,
          character: 'МАША', text: 'Как дела?');
      final created = ctrl.createCharacterCardsFromScriptScene(sceneId);
      expect(created, 2);
      expect(c.read(shotControllerProvider).characterCards.map((x) => x.name),
          ['МАША', 'ПЕТЯ']);
      expect(ctrl.createCharacterCardsFromScriptScene(sceneId), 0);
      expect(c.read(shotControllerProvider).characterCards, hasLength(2));
    });

    test('удаление карточки снимает её с кадров', () {
      final ctrl = _loadedCtrl(c);
      ctrl.loadFromJson({
        'scenes': [
          {
            'id': 's9',
            'name': 'Сцена',
            'shots': [
              {
                'id': 'sh9',
                'number': '1',
                'sceneState': <String, dynamic>{},
                'cardIds': ['c1'],
              },
            ],
          },
        ],
        'currentSceneId': 's9',
        'currentShotId': 'sh9',
        'cards': {
          'characters': [
            {'id': 'c1', 'name': 'МАША'},
          ],
          'locations': [],
          'props': [],
        },
      });
      expect(c.read(shotControllerProvider).scenes.single.shots.single.cardIds,
          ['c1']);
      ctrl.deleteCharacterCard('c1');
      expect(c.read(shotControllerProvider).characterCards, isEmpty);
      expect(c.read(shotControllerProvider).scenes.single.shots.single.cardIds,
          isEmpty);
    });

    test('attach/detach карточки к кадру', () {
      final ctrl = _loadedCtrl(c);
      ctrl.loadFromJson({
        'scenes': [
          {
            'id': 's9',
            'name': 'Сцена',
            'shots': [
              {
                'id': 'sh9',
                'number': '1',
                'sceneState': <String, dynamic>{},
              },
            ],
          },
        ],
        'currentSceneId': 's9',
        'currentShotId': 'sh9',
        'cards': {
          'characters': [],
          'locations': [
            {'id': 'l1', 'name': 'Кухня'},
          ],
          'props': [],
        },
      });
      ctrl.attachCardToShot('sh9', 'l1');
      ctrl.attachCardToShot('sh9', 'l1'); // дубль игнорируется
      ctrl.attachCardToShot('sh9', 'нет-такой');
      expect(c.read(shotControllerProvider).scenes.single.shots.single.cardIds,
          ['l1']);
      ctrl.detachCardFromShot('sh9', 'l1');
      expect(c.read(shotControllerProvider).scenes.single.shots.single.cardIds,
          isEmpty);
    });
  });
}

ShotController _loadedCtrl(ProviderContainer c) =>
    c.read(shotControllerProvider.notifier);
