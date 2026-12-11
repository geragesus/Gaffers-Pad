/// Фаза 1 ночной очереди: стартовый экран и пример проекта.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/views/home_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('на пустом проекте виден стартовый экран; «Открыть пример» загружает кухню',
      (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding_v1': true});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeView()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Открыть пример: кухня'), findsOneWidget);
    expect(find.text('Новый проект'), findsOneWidget);

    await tester.tap(find.text('Открыть пример: кухня'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final scene = container.read(sceneControllerProvider);
    expect(scene.walls.length, 4);
    expect(scene.actors.length, 2);
    // Стартовый экран закрылся после загрузки примера.
    expect(find.text('Открыть пример: кухня'), findsNothing);
  });

  testWidgets('«Новый проект» закрывает стартовый экран без загрузки примера',
      (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_onboarding_v1': true});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeView()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('Новый проект'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Открыть пример: кухня'), findsNothing);
    expect(container.read(sceneControllerProvider).walls, isEmpty);
  });
}
