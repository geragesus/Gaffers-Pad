import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'controllers/panel_size_controller.dart';
import 'services/automation_server.dart';
import 'services/layout_settings_service.dart';
import 'views/app.dart';
import 'views/app_section.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();

  // Раскладка панелей из прошлого запуска (видимость + размеры).
  final layout = await LayoutSettingsService.load();
  container.read(showLeftPanelProvider.notifier).state = layout.showLeft;
  container.read(showRightPanelProvider.notifier).state = layout.showRight;
  container.read(showBottomPanelProvider.notifier).state = layout.showBottom;
  final sizes = container.read(panelSizeControllerProvider.notifier);
  sizes.setLeftPanelWidth(layout.leftWidth);
  sizes.setRightPanelWidth(layout.rightWidth);
  sizes.setTimelineHeight(layout.timelineHeight);

  Timer? saveTimer;
  void scheduleSave() {
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 600), () {
      final s = container.read(panelSizeControllerProvider);
      LayoutSettingsService.save(LayoutSettings(
        showLeft: container.read(showLeftPanelProvider),
        showRight: container.read(showRightPanelProvider),
        showBottom: container.read(showBottomPanelProvider),
        leftWidth: s.leftPanelWidth,
        rightWidth: s.rightPanelWidth,
        timelineHeight: s.timelineHeight,
      ));
    });
  }

  container.listen(showLeftPanelProvider, (_, __) => scheduleSave());
  container.listen(showRightPanelProvider, (_, __) => scheduleSave());
  container.listen(showBottomPanelProvider, (_, __) => scheduleSave());
  container.listen(panelSizeControllerProvider, (_, __) => scheduleSave());

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const GaffersPadApp(),
    ),
  );

  if (automationModeEnabled()) {
    // Автоматизация для тестов без мыши: HTTP-сервер действий
    // (см. automation_server.dart, tools/automation_smoke.ps1).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await AutomationServer.start(container);
      } catch (_) {
        // Сервер недоступен — приложение работает как обычно.
      }
    });
  }
}
