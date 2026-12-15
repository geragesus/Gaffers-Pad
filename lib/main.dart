import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'services/automation_server.dart';
import 'views/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (automationModeEnabled()) {
    // Автоматизация для тестов без мыши: явный контейнер + HTTP-сервер
    // действий (см. automation_server.dart, tools/automation_smoke.ps1).
    final container = ProviderContainer();
    runApp(
      UncontrolledProviderScope(
        container: container,
        child: const GaffersPadApp(),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await AutomationServer.start(container);
      } catch (_) {
        // Сервер недоступен — приложение работает как обычно.
      }
    });
  } else {
    runApp(
      const ProviderScope(
        child: GaffersPadApp(),
      ),
    );
  }
}
