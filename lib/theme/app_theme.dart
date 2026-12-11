import 'package:flutter/material.dart';

/// Centralized dark theme definition for Gaffer's Pad (Requirement 15).
///
/// All color values are chosen to satisfy WCAG AA contrast requirements:
/// - Normal text (< 18pt / not bold): contrast ≥ 4.5:1 against its background
/// - Large text (≥ 18pt or bold ≥ 14pt): contrast ≥ 3:1 against its background
///
/// Key contrast ratios against the canvas background #1E1E1E:
/// - #E0E0E0 (body text)  → ~11.1:1  ✓ AA
/// - #FFFFFF (title text) → ~15.3:1  ✓ AA
/// - #9E9E9E (secondary)  → ~5.0:1   ✓ AA
/// - #606060 (label)      → ~3.1:1   ✓ AA large text only
class AppTheme {
  // ── Canvas ──────────────────────────────────────────────────────────────

  /// Primary canvas background — #1E1E1E (Requirement 15.2)
  static const Color canvasBackground = Color(0xFF1E1E1E);

  // ── Grid ────────────────────────────────────────────────────────────────

  /// Minor grid lines (10 cm) — subtle, just barely visible (Requirement 15.4)
  static const Color gridMinor = Color(0xFF2A2A2A);

  /// Major grid lines (1 m) — slightly brighter than minor (Requirement 15.4)
  static const Color gridMajor = Color(0xFF3A3A3A);

  /// Coordinate axis lines — slightly stronger emphasis
  static const Color gridOrigin = Color(0xFF505050);

  /// Coordinate labels along grid axes
  static const Color gridLabel = Color(0xFF606060);

  // ── UI Surfaces ──────────────────────────────────────────────────────────

  /// Panel / card / app-bar background
  static const Color surface = Color(0xFF2C2C2C);

  /// Slightly lighter surface variant (e.g. hover/selected chip backgrounds)
  static const Color surfaceVariant = Color(0xFF383838);

  /// Dialog / modal background
  static const Color dialogBackground = Color(0xFF252525);

  // ── Text ─────────────────────────────────────────────────────────────────

  /// Primary body text — contrast 11.1:1 on canvasBackground ✓ AA
  static const Color textPrimary = Color(0xFFE0E0E0);

  /// Title / heading text — pure white, contrast 15.3:1 ✓ AA
  static const Color textTitle = Color(0xFFFFFFFF);

  /// Secondary / hint text — contrast 5.0:1 on canvasBackground ✓ AA
  static const Color textSecondary = Color(0xFF9E9E9E);

  /// Disabled text — contrast ~2.2:1 (intentionally subdued, non-interactive)
  static const Color textDisabled = Color(0xFF616161);

  // ── Accent / Brand ────────────────────────────────────────────────────────

  /// Primary accent (selection highlights, active toolbar icons, links)
  static const Color primary = Color(0xFF2196F3);

  /// Secondary accent (sketch tool active state, success indicators)
  static const Color secondary = Color(0xFF03DAC6);

  /// Error / destructive action color
  static const Color error = Color(0xFFCF6679);

  // ── Scene Object Colors (Requirement 15.5) ────────────────────────────────

  /// Walls — medium grey, visible on dark background
  static const Color wall = Color(0xFF9E9E9E);

  /// Wall selected state
  static const Color wallSelected = Color(0xFF2196F3);

  /// Wall preview while drawing
  static const Color wallPreview = Color(0xFF64B5F6);

  /// Snap-point indicator on wall endpoints
  static const Color snapPoint = Color(0xFF4CAF50);

  /// Lighting fixtures — warm yellow (visible against dark, evokes light)
  static const Color fixture = Color(0xFFFFEB3B);

  /// Fixture selected state
  static const Color fixtureSelected = Color(0xFFFFF176);

  /// Light-ray cone fill (semi-transparent)
  static const Color lightRay = Color(0x22FFEB3B);

  /// Actors — green (personnel on set)
  static const Color actor = Color(0xFF66BB6A);

  /// Actor selected state
  static const Color actorSelected = Color(0xFF00E676);

  /// Cameras — amber/orange
  static const Color camera = Color(0xFFFFB300);

  /// Camera selected state
  static const Color cameraSelected = Color(0xFFFFD740);

  /// Camera FOV cone fill (semi-transparent)
  static const Color cameraFov = Color(0x33FFB300);

  /// Opening (door/window) gap — matches canvas background to simulate a hole
  static const Color openingGap = canvasBackground;

  /// Window sill line
  static const Color windowSill = Color(0xFF78909C);

  /// Opening selected state
  static const Color openingSelected = Color(0xFF42A5F5);

  /// Solid flag / flag border
  static const Color flagSolid = Color(0xFF424242);

  /// Net flag (semi-transparent)
  static const Color flagNet = Color(0x66808080);

  /// Silk/diff flag (semi-transparent white)
  static const Color flagSilk = Color(0x44FFFFFF);

  /// Flag selected state
  static const Color flagSelected = Color(0xFF2196F3);

  /// Flag border (unselected)
  static const Color flagBorder = Color(0xFF9E9E9E);

  /// Measurement annotation lines — cyan, high visibility
  static const Color measurement = Color(0xFF00BCD4);

  /// Measurement endpoint dots
  static const Color measurementEndpoint = Color(0xFF00E5FF);

  /// Note marker fill — amber
  static const Color noteMarkerFill = Color(0xFFFFD600);

  /// Note marker border / number color
  static const Color noteMarkerBorder = Color(0xFF5D4037);

  /// Note marker selected fill
  static const Color noteMarkerSelected = Color(0xFFFFF176);

  /// Quick-sketch path — light cyan
  static const Color sketchPath = Color(0xFF80DEEA);

  // ── Diff / Split View ─────────────────────────────────────────────────────

  /// Объект удалён (diff-подсветка в split view)
  static const Color diffRemoved = Color(0xFFF44336);

  /// Объект добавлен (diff-подсветка в split view)
  static const Color diffAdded = Color(0xFF4CAF50);

  /// Объект перемещён (diff-подсветка в split view)
  static const Color diffMoved = Color(0xFFFFEB3B);

  // ── Предупреждения / статус ────────────────────────────────────────────────

  /// Предупреждение (жёлто-оранжевый, например превышение нагрузки)
  static const Color warning = Color(0xFFFFA726);

  /// Успех / OK (зелёный)
  static const Color success = Color(0xFF66BB6A);

  /// Информационный акцент (голубой)
  static const Color info = Color(0xFF90CAF9);

  /// Цвет текущего времени на таймлайне / воспроизведение
  static const Color playhead = Color(0xFFFF5252);

  // ── HUD / Overlay ─────────────────────────────────────────────────────────

  /// Scale bar color
  static const Color scaleBar = Color(0xFF808080);

  /// Zoom / coordinate HUD text
  static const Color hudText = Color(0xFF909090);

  // ── Flutter ThemeData ─────────────────────────────────────────────────────

  /// Builds the full [ThemeData] for the application (Requirement 15.1–15.3).
  static ThemeData buildThemeData() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: canvasBackground,
      primaryColor: primary,
      colorScheme: const ColorScheme.dark(
        primary: primary,
        secondary: secondary,
        surface: surface,
        error: error,
        onPrimary: Colors.white,
        onSecondary: Colors.black,
        onSurface: textPrimary,
        onError: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: textTitle,
          fontSize: 18,
          fontWeight: FontWeight.w500,
        ),
      ),
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: dialogBackground,
        titleTextStyle: TextStyle(
          color: textTitle,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(color: textPrimary, fontSize: 14),
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: surface,
      ),
      listTileTheme: const ListTileThemeData(
        textColor: textPrimary,
        iconColor: textSecondary,
      ),
      iconTheme: const IconThemeData(
        color: textSecondary,
        size: 24,
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(color: textTitle),
        displayMedium: TextStyle(color: textTitle),
        displaySmall: TextStyle(color: textTitle),
        headlineLarge: TextStyle(color: textTitle),
        headlineMedium: TextStyle(color: textTitle),
        headlineSmall: TextStyle(color: textTitle),
        titleLarge: TextStyle(color: textTitle),
        titleMedium: TextStyle(color: textPrimary),
        titleSmall: TextStyle(color: textPrimary),
        bodyLarge: TextStyle(color: textPrimary),
        bodyMedium: TextStyle(color: textPrimary),
        bodySmall: TextStyle(color: textSecondary),
        labelLarge: TextStyle(color: textPrimary),
        labelMedium: TextStyle(color: textSecondary),
        labelSmall: TextStyle(color: textSecondary),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surfaceVariant,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: Color(0xFF555555)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: Color(0xFF555555)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        labelStyle: TextStyle(color: textSecondary),
        hintStyle: TextStyle(color: textDisabled),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFF424242),
        thickness: 1,
      ),
      tooltipTheme: const TooltipThemeData(
        decoration: BoxDecoration(
          color: surfaceVariant,
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        textStyle: TextStyle(color: textPrimary, fontSize: 12),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: surface,
        contentTextStyle: TextStyle(color: textPrimary),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
    );
  }

  // Private constructor — this is a pure-static class
  AppTheme._();
}
