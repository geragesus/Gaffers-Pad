import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Calibration status of the monitor (Requirement 75.5).
enum CalibrationStatus {
  /// At least one non-default ICC/ICM profile was found in the system color
  /// directory, indicating the monitor has been calibrated.
  calibrated,

  /// Only default Windows ICC profiles are present; calibration cannot be
  /// confirmed.
  uncalibrated,

  /// Status could not be determined (e.g., directory not accessible,
  /// unexpected exception, or non-Windows platform).
  unknown,
}

/// Names of ICC/ICM files that ship with Windows by default.
///
/// Profiles whose filenames (case-insensitive) are in this set are considered
/// "default" and are not counted as evidence of monitor calibration.
const _kWindowsDefaultProfiles = <String>{
  'srgb color space profile.icm',
  'wrggamma.icm',
  'kodak dc series digital camera.icm',
  'hp color laserjp cm6030 cm6040 pcl6.icm',
  'c1648 - hp oj j4660.icm',
  'color.icc',
  // Common generic Windows profiles
  'proPhoto rgb.icm',
  'e-srgb.icm',
};

/// Service that checks whether the current monitor has been calibrated by
/// inspecting the Windows ICC profile directory (Requirement 75.5).
class MonitorCalibrationService {
  /// The standard Windows ICC/ICM profile directory.
  static const String _iccDirectory =
      r'C:\Windows\System32\spool\drivers\color';

  /// Checks whether a calibrated ICC/ICM profile exists in the Windows color
  /// profile directory.
  ///
  /// Returns:
  /// - [CalibrationStatus.calibrated] if 1+ non-default `.icc` / `.icm` files
  ///   are found.
  /// - [CalibrationStatus.unknown] if only Windows default profiles are
  ///   present, if the directory does not exist, or if any exception occurs.
  Future<CalibrationStatus> checkCalibrationStatus() async {
    try {
      final dir = Directory(_iccDirectory);
      if (!dir.existsSync()) {
        return CalibrationStatus.unknown;
      }

      final entities = dir.listSync(recursive: false, followLinks: false);

      for (final entity in entities) {
        if (entity is! File) continue;

        final name = entity.uri.pathSegments.last.toLowerCase();
        if (!name.endsWith('.icc') && !name.endsWith('.icm')) continue;

        if (!_kWindowsDefaultProfiles.contains(name)) {
          // Found a non-default ICC profile — monitor was likely calibrated.
          return CalibrationStatus.calibrated;
        }
      }

      // Only default profiles (or none) — cannot confirm calibration.
      return CalibrationStatus.unknown;
    } catch (_) {
      return CalibrationStatus.unknown;
    }
  }

  /// Returns a human-readable description of [status].
  String statusMessage(CalibrationStatus status) {
    switch (status) {
      case CalibrationStatus.calibrated:
          return 'Монитор откалиброван';
      case CalibrationStatus.uncalibrated:
          return 'Монитор не откалиброван';
      case CalibrationStatus.unknown:
          return 'Калибровка неизвестна';
    }
  }

  /// Returns a [Color] reflecting [status]:
  /// - Green for calibrated
  /// - Amber for uncalibrated
  /// - Grey for unknown
  Color statusColor(CalibrationStatus status) {
    switch (status) {
      case CalibrationStatus.calibrated:
        return const Color(0xFF4CAF50); // green
      case CalibrationStatus.uncalibrated:
        return const Color(0xFFFFC107); // amber
      case CalibrationStatus.unknown:
        return const Color(0xFF9E9E9E); // grey
    }
  }
}

/// Riverpod provider that asynchronously resolves the monitor calibration
/// status (Requirement 75.5).
final monitorCalibrationProvider = FutureProvider<CalibrationStatus>((
  ref,
) async {
  final service = MonitorCalibrationService();
  return service.checkCalibrationStatus();
});
