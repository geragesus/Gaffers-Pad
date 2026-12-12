/// Шаг 2b: единая история отмены (сцена + кадры в одной временной шкале).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

void main() {
  ProviderContainer makeContainer() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  void addWall(ProviderContainer c, String id) {
    final before = c.read(sceneControllerProvider);
    c.read(undoManagerProvider.notifier).recordAction(before);
    c.read(sceneControllerProvider.notifier).update(
          (s) => s.addWall(Wall(id: id, start: const Point(0, 0), end: const Point(1, 0))),
        );
  }

  test('смешанная последовательность стена→кадр→стена→кадр откатывается в обратном порядке', () {
    final c = makeContainer();
    final shots = c.read(shotControllerProvider.notifier);
    final undo = c.read(undoManagerProvider.notifier);

    addWall(c, 'w1');
    shots.addShot(number: '1');
    addWall(c, 'w2');
    shots.addShot(number: '2');

    expect(c.read(sceneControllerProvider).walls.length, 2);
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 2);

    // Undo №1: откатил второй кадр (сцена при этом не тронута).
    undo.undo();
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 1);
    expect(c.read(sceneControllerProvider).walls.length, 2);

    // Undo №2: откатил вторую стену.
    undo.undo();
    expect(c.read(sceneControllerProvider).walls.map((w) => w.id), ['w1']);
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 1);

    // Undo №3: откатил первый кадр.
    undo.undo();
    expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);
    expect(c.read(sceneControllerProvider).walls.length, 1);

    // Undo №4: откатил первую стену.
    undo.undo();
    expect(c.read(sceneControllerProvider).walls, isEmpty);
    expect(c.read(undoManagerProvider).canUndo, isFalse);

    // Redo идёт в том же порядке вперёд.
    undo.redo();
    expect(c.read(sceneControllerProvider).walls.map((w) => w.id), ['w1']);
    undo.redo();
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 1);
    undo.redo();
    expect(c.read(sceneControllerProvider).walls.length, 2);
    undo.redo();
    expect(c.read(shotControllerProvider).currentScene!.shots.length, 2);
    expect(c.read(undoManagerProvider).canRedo, isFalse);
  });

  test('жест drag — одна запись: несколько recordActionOncePerGesture = один undo', () {
    final c = makeContainer();
    final undo = c.read(undoManagerProvider.notifier);
    undo.beginGesture();
    for (var i = 0; i < 5; i++) {
      final before = c.read(sceneControllerProvider);
      undo.recordActionOncePerGesture(before);
      c.read(sceneControllerProvider.notifier).update(
            (s) => s.addWall(Wall(
                id: 'w$i', start: const Point(0, 0), end: Point(i + 1.0, 0))),
          );
    }
    undo.endGesture();
    expect(c.read(sceneControllerProvider).walls.length, 5);
    undo.undo();
    expect(c.read(sceneControllerProvider).walls, isEmpty);
    expect(c.read(undoManagerProvider).canUndo, isFalse);
  });

  test('undo после удаления кадра возвращает кадр и его сцену', () {
    final c = makeContainer();
    final shots = c.read(shotControllerProvider.notifier);
    shots.addShot(number: '1', description: 'Первый');
    final shotId = c.read(shotControllerProvider).currentShotId!;
    shots.removeShot(shotId);
    expect(c.read(shotControllerProvider).currentScene!.shots, isEmpty);

    c.read(undoManagerProvider.notifier).undo();
    final restored = c.read(shotControllerProvider).currentScene!.shots;
    expect(restored.length, 1);
    expect(restored.single.description, 'Первый');
  });

  test('loadFromJson структуры очищает общую историю', () {
    final c = makeContainer();
    addWall(c, 'w1');
    expect(c.read(undoManagerProvider).canUndo, isTrue);
    c.read(shotControllerProvider.notifier).loadFromJson({
      'scenes': [
        {'id': 's1', 'name': 'Сцена', 'shots': <dynamic>[]},
      ],
      'currentSceneId': 's1',
    });
    expect(c.read(undoManagerProvider).canUndo, isFalse);
  });

  test('новое действие после undo очищает redo', () {
    final c = makeContainer();
    addWall(c, 'w1');
    final undo = c.read(undoManagerProvider.notifier);
    undo.undo();
    expect(c.read(undoManagerProvider).canRedo, isTrue);
    addWall(c, 'w2');
    expect(c.read(undoManagerProvider).canRedo, isFalse);
    expect(c.read(sceneControllerProvider).walls.map((w) => w.id), ['w2']);
  });
}
