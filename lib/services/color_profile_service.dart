import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/gel.dart';

/// Supported colour profiles for converting CIE chromaticity to RGB.
///
/// Implements Requirement 75.2 (profile selection).
enum ColorProfile {
  /// IEC 61966-2-1 sRGB with D65 white point.
  sRGB,

  /// Adobe RGB 1998 with D65 white point.
  adobeRGB,

  /// Display P3 (DCI-P3 with D65 white point).
  dciP3,
}

/// Converts CIE 1931 xy chromaticity coordinates to device-specific RGB
/// colour spaces.
///
/// Implements Requirements 75.2, 75.3, 75.4:
/// - 75.2: Profile selection (sRGB, Adobe RGB, DCI-P3)
/// - 75.3: Accurate CIE XYZ → RGB matrix transforms per profile
/// - 75.4: Appropriate gamma correction per profile
class ColorProfileService {
  const ColorProfileService();

  // ─────────────────────── XYZ → RGB matrices (row-major) ───────────────────

  /// sRGB D65 matrix (IEC 61966-2-1).
  static const List<List<double>> _sRGBMatrix = [
    [3.2404542, -1.5371385, -0.4985314],
    [-0.9692660, 1.8760108, 0.0415560],
    [0.0556434, -0.2040259, 1.0572252],
  ];

  /// Adobe RGB 1998 D65 matrix.
  static const List<List<double>> _adobeRGBMatrix = [
    [2.0413690, -0.5649464, -0.3446944],
    [-0.9692660, 1.8760108, 0.0415560],
    [0.0134474, -0.1183897, 1.0154096],
  ];

  /// Display P3 (DCI-P3 D65) matrix.
  static const List<List<double>> _dciP3Matrix = [
    [2.4934969, -0.9313836, -0.4027108],
    [-0.8294890, 1.7626641, 0.0236247],
    [0.0358458, -0.0761724, 0.9568845],
  ];

  // ─────────────────────────── Public API ───────────────────────────────────

  /// All supported profiles.
  List<ColorProfile> get availableProfiles => ColorProfile.values;

  /// Human-readable display name for [p].
  String profileName(ColorProfile p) {
    switch (p) {
      case ColorProfile.sRGB:
        return 'sRGB';
      case ColorProfile.adobeRGB:
        return 'Adobe RGB';
      case ColorProfile.dciP3:
        return 'DCI-P3';
    }
  }

  /// Converts CIE 1931 xy chromaticity [cie] to a Flutter [Color] in the
  /// given [profile].
  ///
  /// Steps:
  /// 1. xy → XYZ  (assumes Y = 1.0 for normalised luminance)
  /// 2. XYZ → linear RGB via the profile matrix
  /// 3. Gamma encode
  /// 4. Clamp to [0, 255] and pack as Flutter Color
  ///
  /// Returns the D65 white point colour if y is zero (degenerate input).
  Color convertCIEToProfile(CIECoordinates cie, ColorProfile profile) {
    // Guard against degenerate y (division by zero).
    if (cie.y <= 0) {
      return const Color(0xFFFFFFFF);
    }

    // Step 1: CIE xy → XYZ (Y = 1.0).
    final double X = cie.x / cie.y;
    const double Y = 1.0;
    final double Z = (1.0 - cie.x - cie.y) / cie.y;

    // Step 2: XYZ → linear RGB.
    final matrix = _matrixFor(profile);
    double r = matrix[0][0] * X + matrix[0][1] * Y + matrix[0][2] * Z;
    double g = matrix[1][0] * X + matrix[1][1] * Y + matrix[1][2] * Z;
    double b = matrix[2][0] * X + matrix[2][1] * Y + matrix[2][2] * Z;

    // Step 3: Gamma encode.
    r = _applyGamma(r, profile);
    g = _applyGamma(g, profile);
    b = _applyGamma(b, profile);

    // Step 4: Scale to [0, 255] and clamp.
    final int ri = (r * 255.0).round().clamp(0, 255);
    final int gi = (g * 255.0).round().clamp(0, 255);
    final int bi = (b * 255.0).round().clamp(0, 255);

    return Color.fromARGB(255, ri, gi, bi);
  }

  // ─────────────────────────── Helpers ──────────────────────────────────────

  List<List<double>> _matrixFor(ColorProfile profile) {
    switch (profile) {
      case ColorProfile.sRGB:
        return _sRGBMatrix;
      case ColorProfile.adobeRGB:
        return _adobeRGBMatrix;
      case ColorProfile.dciP3:
        return _dciP3Matrix;
    }
  }

  /// Applies the gamma transfer function appropriate to [profile].
  ///
  /// - sRGB: piecewise IEC 61966-2-1 curve
  /// - Adobe RGB: simple 2.2 power gamma
  /// - DCI-P3: simple 2.6 power gamma
  double _applyGamma(double linear, ColorProfile profile) {
    // Clamp negative values before gamma (out-of-gamut colours).
    if (linear <= 0) return 0;

    switch (profile) {
      case ColorProfile.sRGB:
        // IEC 61966-2-1 piecewise sRGB transfer function.
        if (linear <= 0.0031308) {
          return linear * 12.92;
        }
        return 1.055 * math.pow(linear, 1.0 / 2.4).toDouble() - 0.055;

      case ColorProfile.adobeRGB:
        // Adobe RGB 1998 uses a 2.2 power gamma.
        return math.pow(linear, 1.0 / 2.2).toDouble();

      case ColorProfile.dciP3:
        // Display P3 uses a 2.6 power gamma.
        return math.pow(linear, 1.0 / 2.6).toDouble();
    }
  }
}

/// Riverpod provider that holds the currently selected [ColorProfile].
///
/// Defaults to [ColorProfile.sRGB].  Widgets can watch this provider and
/// call `ref.read(selectedColorProfileProvider.notifier).state = newProfile`
/// to change the active profile.
///
/// Implements Requirement 75.2 (profile selection).
final selectedColorProfileProvider =
    StateProvider<ColorProfile>((ref) => ColorProfile.sRGB);
