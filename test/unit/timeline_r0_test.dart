/// R0 (PROMPT_TIMELINE_REWORK.md): выбор кадра 2 не должен править точки кадра 1.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/fly_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/views/app_section.dart';
import 'package:gaffers_pad/views/home_view.dart';
import 'package:gaffers_pad/views/widgets/shot_filmstrip.dart';

void main() {
  test('R0: после switchToShot(кадр 2) K правит точки кадра 2, кадр 1 не тронут', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    final shotsCtrl = c.read(shotControllerProvider.notifier);
    shotsCtrl.loadFromJson(buildExampleStructure(example));

    final structure = c.read(shotControllerProvider);
    final shot1 = structure.scenes.first.shots[0];
    final shot2 = structure.scenes.first.shots[1];
    final shot1PointsBefore = [...shot1.cameraPoints];
    expect(shot2.cameraPoints.length, 2);

    shotsCtrl.switchToShot(shot2.id);
    expect(c.read(shotControllerProvider).currentShot?.id, shot2.id);
    // Живая сцена — снапшот кадра 2: только его камера.
    expect(c.read(sceneControllerProvider).cameras.map((e) => e.id),
        [shot2.sceneState.cameras.single.id]);

    const pose = (x: 9.0, y: 9.0, z: 2.0, yaw: 45.0, pitch: 5.0, focal: 24.0);
    executeFlyKey(c.read, 'KeyK', pose: pose);

    final after = c.read(shotControllerProvider);
    final shot1After = after.scenes.first.shots[0];
    final shot2After = after.scenes.first.shots[1];
    expect(shot1After.cameraPoints, shot1PointsBefore);
    // R1: ползунок в начале кадра (локальное t=0) — K заменяет первую точку кадра 2.
    expect(shot2After.cameraPoints.length, 2);
    expect(shot2After.cameraPoints.any((p) => p.x == 9 && p.y == 9), isTrue);
    // И объект камеры кадра 2 переехал за полётом.
    expect(shot2After.sceneState.cameras.single.position.x, 9);
  });

  test('R0: updateShot по id кадра 2 не трогает кадр 1 при drag точки на таймлайне', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    final shotsCtrl = c.read(shotControllerProvider.notifier);
    shotsCtrl.loadFromJson(buildExampleStructure(example));
    final shot2 = c.read(shotControllerProvider).scenes.first.shots[1];
    shotsCtrl.switchToShot(shot2.id);

    final firstPoint = shot2.cameraPoints.first;
    shotsCtrl.updateShot(
      shot2.id,
      (s) => s.copyWith(cameraPoints: [
        for (final p in s.cameraPoints)
          p.id == firstPoint.id ? p.copyWith(time: 1) : p,
      ]),
    );

    final shots = c.read(shotControllerProvider).scenes.first.shots;
    expect(shots[0].cameraPoints.single.time, 0); // кадр 1 не тронут
    expect(shots[1].cameraPoints.map((p) => p.time), containsAll([1.0, 2.0]));
  });

  testWidgets('R0 UI: тап по карточке кадра 2 в ленте переключает текущий кадр', (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding_v1': true});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));
    c.read(appSectionProvider.notifier).state = AppSection.board;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: HomeView()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final structure = c.read(shotControllerProvider);
    final shot2 = structure.scenes.first.shots[1];
    expect(structure.currentShotId, isNot(shot2.id));

    // Тап по большой цифре карточки кадра 2 в ленте (не по бейджам вкладок).
    await tester.tap(find.descendant(
      of: find.byType(ShotFilmstrip),
      matching: find.text('2'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(c.read(shotControllerProvider).currentShotId, shot2.id);
  });

  testWidgets('R0 UI: тап по блоку «Кадр 2» на таймлайне переключает текущий кадр', (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding_v1': true});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));
    c.read(appSectionProvider.notifier).state = AppSection.board;
    c.read(storyboardBottomModeProvider.notifier).state = 'timeline';

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: HomeView()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final shot2 = c.read(shotControllerProvider).scenes.first.shots[1];
    await tester.tap(find.text('Кадр 2').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(c.read(shotControllerProvider).currentShotId, shot2.id);
  });
}
