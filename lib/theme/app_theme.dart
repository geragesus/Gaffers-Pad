import 'package:flutter/material.dart';

/// Centralized dark theme definition for Gaffer's Pad (Requirement 15).
///
/// Тёплая премиальная тёмная тема в фирменной гамме логотипа/лендинга:
/// глубокий тёплый графит + золото (#FFB454), янтарь (#FFD9A0) для ярких
/// акцентов, приглушённая бирюза (#63BFA9) — вторичный акцент.
/// Контраст основного текста (#F0EAD8) к холсту — выше 12:1 ✓ AA;
/// тёмный текст на золотых кнопках (#1C1204 на #FFB454) — выше 7:1 ✓ AA.
class AppTheme {
  // ── Canvas ──────────────────────────────────────────────────────────────

  /// Primary canvas background — тёплый графит
  static const Color canvasBackground = Color(0xFF171512);

  // ── Grid ────────────────────────────────────────────────────────────────

  /// Minor grid lines (10 cm) — subtle, just barely visible (Requirement 15.4)
  static const Color gridMinor = Color(0xFF23201B);

  /// Major grid lines (1 m) — slightly brighter than minor (Requirement 15.4)
  static const Color gridMajor = Color(0xFF2E2A23);

  /// Coordinate axis lines — slightly stronger emphasis
  static const Color gridOrigin = Color(0xFF4A4436);

  /// Coordinate labels along grid axes
  static const Color gridLabel = Color(0xFF7A7263);

  // ── UI Surfaces ──────────────────────────────────────────────────────────

  /// Panel / card / app-bar background
  static const Color surface = Color(0xFF221F1A);

  /// Slightly lighter surface variant (e.g. hover/selected chip backgrounds)
  static const Color surfaceVariant = Color(0xFF2C2820);

  /// Dialog / modal background
  static const Color dialogBackground = Color(0xFF1E1B16);

  // ── Text ─────────────────────────────────────────────────────────────────

  /// Primary body text — тёплый белый на холсте ✓ AA
  static const Color textPrimary = Color(0xFFF0EAD8);

  /// Title / heading text — почти белый с тёплым оттенком ✓ AA
  static const Color textTitle = Color(0xFFFFFBF2);

  /// Secondary / hint text ✓ AA
  static const Color textSecondary = Color(0xFFA79E8C);

  /// Disabled text — contrast ~2.2:1 (intentionally subdued, non-interactive)
  static const Color textDisabled = Color(0xFF6E675A);

  // ── Accent / Brand ────────────────────────────────────────────────────────

  /// Фирменное золото лендинга/логотипа: выделение, активные инструменты, ссылки
  static const Color primary = Color(0xFFFFB454);

  /// Светлый янтарь: наведение, превью линий, яркие акценты
  static const Color primaryBright = Color(0xFFFFD9A0);

  /// Вторичный акцент — приглушённая бирюза (успех/доп. индикаторы)
  static const Color secondary = Color(0xFF63BFA9);

  /// Error / destructive action color
  static const Color error = Color(0xFFE0655A);

  // ── Scene Object Colors (Requirement 15.5) ────────────────────────────────

  /// Walls — тёплый серый, visible on dark background
  static const Color wall = Color(0xFFA79E8C);

  /// Wall selected state
  static const Color wallSelected = Color(0xFFFFB454);

  /// Wall preview while drawing
  static const Color wallPreview = Color(0xFFFFD9A0);

  /// Snap-point indicator on wall endpoints
  static const Color snapPoint = Color(0xFF8CC084);

  /// Lighting fixtures — warm yellow (visible against dark, evokes light)
  static const Color fixture = Color(0xFFFFEB3B);

  /// Fixture selected state
  static const Color fixtureSelected = Color(0xFFFFECB3);

  /// Light-ray cone fill (semi-transparent)
  static const Color lightRay = Color(0x22FFD9A0);

  /// Actors — green (personnel on set)
  static const Color actor = Color(0xFF7FB069);

  /// Actor selected state
  static const Color actorSelected = Color(0xFFA5D68F);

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
  static const Color openingSelected = Color(0xFFFFD9A0);

  /// Solid flag / flag border
  static const Color flagSolid = Color(0xFF424242);

  /// Net flag (semi-transparent)
  static const Color flagNet = Color(0x66808080);

  /// Silk/diff flag (semi-transparent white)
  static const Color flagSilk = Color(0x44FFFFFF);

  /// Flag selected state
  static const Color flagSelected = Color(0xFFFFB454);

  /// Flag border (unselected)
  static const Color flagBorder = Color(0xFFA79E8C);

  /// Measurement annotation lines — фирменная бирюза, high visibility
  static const Color measurement = Color(0xFF7DD8C8);

  /// Measurement endpoint dots
  static const Color measurementEndpoint = Color(0xFFA8E6D5);

  /// Note marker fill — amber
  static const Color noteMarkerFill = Color(0xFFFFC845);

  /// Note marker border / number color
  static const Color noteMarkerBorder = Color(0xFF5D4037);

  /// Note marker selected fill
  static const Color noteMarkerSelected = Color(0xFFFFF176);

  /// Quick-sketch path — светлая бирюза
  static const Color sketchPath = Color(0xFFA8E6D5);

  // ── Diff / Split View ─────────────────────────────────────────────────────

  /// Объект удалён (diff-подсветка в split view)
  static const Color diffRemoved = Color(0xFFE0655A);

  /// Объект добавлен (diff-подсветка в split view)
  static const Color diffAdded = Color(0xFF7FB069);

  /// Объект перемещён (diff-подсветка в split view)
  static const Color diffMoved = Color(0xFFFFB454);

  // ── Предупреждения / статус ────────────────────────────────────────────────

  /// Предупреждение (янтарно-золотой, например превышение нагрузки)
  static const Color warning = Color(0xFFE8A33D);

  /// Успех / OK (мягкий зелёный)
  static const Color success = Color(0xFF7FB069);

  /// Информационный акцент (тёплый песок)
  static const Color info = Color(0xFFFFD9A0);

  /// Цвет текущего времени на таймлайне / воспроизведение — фирменное золото
  static const Color playhead = Color(0xFFFFB454);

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
        onPrimary: Color(0xFF1C1204),
        onSecondary: Color(0xFF0C2420),
        onSurface: textPrimary,
        onError: Colors.white,
        // Тёплые волосяные линии вместо дефолтного светло-серого outline:
        // никаких белых рамок у кнопок/полей/чипов (стиль FloraSpark).
        outline: Color(0xFF4A4438),
        outlineVariant: Color(0xFF38332A),
        // Тёплые контейнеры вместо дефолтных холодных синих (выделения списков).
        primaryContainer: Color(0xFF3A3122),
        secondaryContainer: Color(0xFF2C3830),
        surfaceContainerHighest: Color(0xFF2C2820),
        errorContainer: Color(0xFF4A2A26),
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
          borderRadius: BorderRadius.all(Radius.circular(10)),
        ),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: dialogBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
          side: BorderSide(color: Color(0xFF3A352B)),
        ),
        titleTextStyle: TextStyle(
          color: textTitle,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(color: textPrimary, fontSize: 14),
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: Color(0xFF26231D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(10)),
          side: BorderSide(color: Color(0xFF3A352B)),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(const Color(0xFF4A4438)),
        trackColor: WidgetStateProperty.all(Colors.transparent),
        thickness: WidgetStateProperty.all(8),
        radius: const Radius.circular(8),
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
          borderSide: BorderSide(color: Color(0xFF4A4438)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: Color(0xFF4A4438)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        labelStyle: TextStyle(color: textSecondary),
        hintStyle: TextStyle(color: textDisabled),
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFF3A352B),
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
          foregroundColor: Color(0xFF1C1204),
          // Мягкое золотое свечение под главной кнопкой (стиль FloraSpark).
          shadowColor: primary.withValues(alpha: 0.35),
          elevation: 3,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
          ),
        ),
      ),
      // Вторичные кнопки: стекло без белых рамок — полупрозрачная заливка
      // и тонкая тёплая волосяная линия; hover — золотистый оттенок.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          backgroundColor: const Color(0x0FFFFFFF),
          side: const BorderSide(color: Color(0xFF3A352B)),
          overlayColor: primary.withValues(alpha: 0.10),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(8)),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceVariant,
        side: const BorderSide(color: Color(0xFF3A352B)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        labelStyle: const TextStyle(color: textPrimary, fontSize: 12),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: primary),
      ),
    );
  }

  // Private constructor — this is a pure-static class
  AppTheme._();
}
