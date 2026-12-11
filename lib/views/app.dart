import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../theme/app_theme.dart';
import 'home_view.dart';

/// Main application widget with theme configuration (Requirement 15).
class GaffersPadApp extends ConsumerWidget {
  const GaffersPadApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Gaffer\'s Pad',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildThemeData(),
      home: const HomeView(),
    );
  }
}
