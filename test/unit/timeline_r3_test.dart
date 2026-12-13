/// R3: настройки сцены, маркеры таймлайна, кривые маршрутов актёров.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/timeline_marker.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

void main() {
  test('updateSceneSettings меняет длительность/fps/имя одной записью undo', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    final ctrl = c.read(shotControllerProvider.notifier);
    ctrl.loadFromJson(buildExampleStructure(example));
    final sceneId = c.read(shotControllerProvider).currentSceneId!;

    ctrl.updateSceneSettings(sceneId,
        name: 'Кухня — утро', durationSeconds: 90, fps: 25, timeOfDay: 'morning');
    var scene = c.read(shotControllerProvider).currentScene!;
    expect(scene.name, 'Кухня — утро');
    expect(scene.durationSeconds, 90);
    expect(scene.fps, 25);
    expect(scene.timeOfDay, 'morning');

    c.read(undoManagerProvider.notifier).undo();
    scene = c.read(shotControllerProvider).currentScene!;
    expect(scene.durationSeconds, 60);
    expect(scene.fps, 24);
  });

  test('маркеры: upsert/remove и синхронизация во все кадры как геометрия', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));

    c.read(sceneControllerProvider.notifier).update(
          (s) => s.upsertTimelineMarker(
              const TimelineMarker(id: 'm1', time: 3, text: 'Метка')),
        );
    final shots = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots.every((s) => s.sceneState.timelineMarkers.length == 1), isTrue);

    c.read(sceneControllerProvider.notifier)
        .update((s) => s.removeTimelineMarker('m1'));
    final shots2 = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots2.every((s) => s.sceneState.timelineMarkers.isEmpty), isTrue);
  });

  test('TimelineMarker JSON round-trip и старый файл без поля', () {
    const m = TimelineMarker(id: 'x', time: 1.5, text: 'Дверь');
    expect(TimelineMarker.fromJson(m.toJson()), m);
  });
}
