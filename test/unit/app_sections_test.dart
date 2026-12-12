/// Этап 1 редизайна: шесть вкладок разделов, раздел определяет
/// инструменты и левую панель, таймлайн только в «Мизансцене»,
/// Esc возвращает к выделению.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/views/app_section.dart';
import 'package:gaffers_pad/views/canvas/canvas_view.dart';
import 'package:gaffers_pad/views/home_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pumpHome(WidgetTester tester) async {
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
  // Bounded pumps: у таймлайна/холста могут быть постоянные кадры.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('shows six section tabs, defaults to Location', (tester) async {
    final c = await _pumpHome(tester);

    for (final label in ['Сценарий', 'Локация', 'Мизансцена', 'Раскадровка', 'Свет', 'Экспорт']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(c.read(appSectionProvider), AppSection.location);

    // Локация: инструменты стен видны, каталога приборов нет, таймлайна нет.
    // (Тулбар теперь иконками: название и клавиша — в тултипе.)
    expect(find.byTooltip('Стена (W)'), findsWidgets);
    expect(find.text('Поиск приборов…'), findsNothing);
    expect(find.text('Объект / свойство'), findsNothing);
    // Пустая локация показывает пустое состояние с первым действием.
    expect(find.text('Локации ещё нет'), findsOneWidget);
    expect(find.text('Комната по размерам…'), findsWidgets);
  });

  testWidgets('Light section shows fixture library instead of wall tools',
      (tester) async {
    final c = await _pumpHome(tester);

    await _tapTab(tester, 'Свет');

    expect(c.read(appSectionProvider), AppSection.light);
    expect(find.byTooltip('Прибор (F)'), findsOneWidget);
    expect(find.byTooltip('Стена (W)'), findsNothing);
    expect(find.text('Поиск приборов…'), findsOneWidget);
  });

  testWidgets('Mise section shows the timeline', (tester) async {
    await _pumpHome(tester);

    await _tapTab(tester, 'Мизансцена');

    expect(find.text('Реплики'), findsOneWidget);
    expect(find.byTooltip('Играть (Space)'), findsOneWidget);
    expect(find.byTooltip('Актёр (A)'), findsOneWidget);
    expect(find.byTooltip('Стена (W)'), findsNothing);
  });

  testWidgets('Export section shows document actions', (tester) async {
    await _pumpHome(tester);

    await _tapTab(tester, 'Экспорт');

    expect(find.text('Планы и печать'), findsOneWidget);
    expect(find.text('Патч DMX'), findsOneWidget);
  });

  testWidgets('Escape returns to Select tool', (tester) async {
    final c = await _pumpHome(tester);
    c.read(activeToolProvider.notifier).state = ActiveTool.wall;
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(c.read(activeToolProvider), ActiveTool.select);
  });
}
