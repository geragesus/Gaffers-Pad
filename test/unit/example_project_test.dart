/// Пример проекта «Кухня» (Фаза 1): структура и целостность ссылок.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/services/example_project.dart';

void main() {
  test('пример: комната 5x4 с дверью и окном, мебель, актёры, камеры, приборы', () {
    final scene = buildExampleProject();

    expect(scene.walls.length, 4);
    expect(scene.walls.map((w) => w.length).toSet(), {5.0, 4.0});
    expect(scene.openings.length, 2);
    expect(scene.openings.where((o) => o.type == OpeningType.door).length, 1);
    expect(scene.openings.where((o) => o.type == OpeningType.window).length, 1);

    // Все проёмы ссылаются на существующие стены и не выходят за их концы.
    for (final o in scene.openings) {
      final wall = scene.walls.firstWhere((w) => w.id == o.wallId);
      expect(o.position - o.width / 2, greaterThanOrEqualTo(-1e-9));
      expect(o.position + o.width / 2, lessThanOrEqualTo(wall.length + 1e-9));
    }

    expect(scene.furniture.map((f) => f.name), containsAll(['Стол', 'Шкаф']));
    expect(scene.actors.map((a) => a.name), ['Анна', 'Борис']);
    expect(scene.actors.map((a) => a.modelVariant), ['f', 'm']);
    expect(scene.cameras.length, 3);
    expect(scene.fixtures.length, 2);
    expect(scene.fixtures.every((f) => f.castShadow), isTrue);
  });

  test('пример: пустой проект отличается от примера (старт-экран)', () {
    final scene = buildExampleProject();
    expect(scene.walls, isNotEmpty);
  });
}
