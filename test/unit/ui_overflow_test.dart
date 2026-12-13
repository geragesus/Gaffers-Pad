/// Диагностика интерфейса (2026-12-13): каждая вкладка на окне 1280×720
/// не должна давать RenderFlex-overflow и исключений при построении.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/views/app_section.dart';
import 'package:gaffers_pad/views/home_view.dart';

void main() {
  for (final section in AppSection.values) {
    testWidgets('вкладка ${section.label} без overflow на 1280×720',
        (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_onboarding_v1': true});
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final c = ProviderContainer();
      addTearDown(c.dispose);
      final example = buildExampleProject();
      c.read(sceneControllerProvider.notifier).setState(example);
      c.read(shotControllerProvider.notifier)
          .loadFromJson(buildExampleStructure(example));
      c.read(appSectionProvider.notifier).state = section;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: HomeView()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final ex = tester.takeException();
      expect(ex, isNull, reason: '${section.label}: $ex');
    });
  }
}
