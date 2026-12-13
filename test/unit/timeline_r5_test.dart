/// R5: реплики сцены, персонажи C1, оценка длительности по словам.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/character_record.dart';
import 'package:gaffers_pad/models/scene_objects/replica.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';

void main() {
  group('estimateReplicaDuration', () {
    test('считает по словам и скорости речи', () {
      expect(estimateReplicaDuration('Раз два три четыре пять'), 2.0);
      expect(
          estimateReplicaDuration('Раз два три четыре пять',
              wordsPerSecond: 5),
          1.0);
      expect(estimateReplicaDuration(''), 1.0);
      expect(estimateReplicaDuration('Слово'), closeTo(0.5, 1e-9));
    });
  });

  group('Replica JSON', () {
    test('round-trip сохраняет текст, персонажа и время', () {
      const r = Replica(
        id: 'r1',
        text: 'Привет, Анна.',
        characterName: 'Борис',
        start: 1.5,
        duration: 2,
      );
      expect(Replica.fromJson(r.toJson()), r);
      expect(r.isActiveAt(1.5), isTrue);
      expect(r.isActiveAt(3.5), isFalse);
    });
  });

  group('CharacterRecord JSON', () {
    test('round-trip и старые файлы без полей', () {
      const ch = CharacterRecord(
        id: 'c1',
        name: 'Анна',
        gender: 'f',
        height: 1.68,
        topColor: 0xFFAA3333,
        actorId: 'a1',
      );
      expect(CharacterRecord.fromJson(ch.toJson()), ch);
      final old = CharacterRecord.fromJson({'id': 'c2', 'name': 'Борис'});
      expect(old.height, 1.7);
      expect(old.actorId, isNull);
    });
  });

  test('реплики и персонажи синхронизируются во все кадры как геометрия', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));

    c.read(sceneControllerProvider.notifier).update(
          (s) => s
              .upsertReplica(const Replica(
                  id: 'r9', text: 'Тест', characterName: 'Анна', start: 3, duration: 2))
              .upsertCharacter(
                  const CharacterRecord(id: 'ch9', name: 'Анна', actorId: 'example-actor-f')),
        );

    final shots = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots.every((s) => s.sceneState.replicas.any((r) => r.id == 'r9')),
        isTrue);
    expect(
        shots.every((s) => s.sceneState.characters.any((ch) => ch.id == 'ch9')),
        isTrue);
  });
}
