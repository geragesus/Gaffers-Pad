import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/automation_server.dart';
import '../theme/app_theme.dart';
import 'home_view.dart';

/// Main application widget with theme configuration (Requirement 15).
class GaffersPadApp extends ConsumerWidget {
  const GaffersPadApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Gaffer\'s Spark',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildThemeData(),
      home: const HomeView(),
      // В режиме автоматизации — граница для скриншотов без захвата экрана.
      builder: (context, child) {
        if (!automationModeEnabled()) return child ?? const SizedBox.shrink();
        return RepaintBoundary(
          key: automationBoundaryKey,
          child: child,
        );
      },
    );
  }
}
