/// Пример проекта «Кухня» (Фаза 1): структура и целостность ссылок.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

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
    expect(scene.actorPaths.length, 2);
    expect(scene.pathForActor('example-actor-f')!.points.length, 3);
    expect(scene.pathForActor('example-actor-f')!.duration,
        greaterThan(2.0));
  });

  test('пример: пустой проект отличается от примера (старт-экран)', () {
    final scene = buildExampleProject();
    expect(scene.walls, isNotEmpty);
  });

  test('пример сохраняется в docs/examples/kitchen-example.gpd и загружается обратно', () async {
    final serializer = ProjectSerializer();
    final path = 'docs/examples/kitchen-example.gpd';
    await Directory('docs/examples').create(recursive: true);
    final scene = buildExampleProject();
    // Сохраняем со структурой (сцена + 3 кадра): без неё файл терял кадры.
    await serializer.save(scene, path,
        projectStructure: buildExampleStructure(scene));
    final loaded = await ProjectDeserializer().load(path);
    expect(loaded.scene.walls.length, 4);
    expect(loaded.scene.actors.length, 2);
    expect(loaded.scene.actorPaths.length, 2);
    final loadedShots =
        (loaded.projectStructure?['scenes'] as List).single['shots'] as List;
    expect(loadedShots, hasLength(3));
  });
}
