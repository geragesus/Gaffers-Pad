import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/monitor_calibration_service.dart';

/// A compact status badge that shows whether the monitor has been calibrated
/// (Requirement 75.5).
///
/// Displays an icon + short label in one of three states:
/// - Calibrated:   ✓ green   + "Monitor calibrated"
/// - Uncalibrated: ⚠ amber   + "Monitor not calibrated"
/// - Unknown:      ℹ grey    + "Calibration unknown"
///
/// A tooltip provides additional guidance for professional colour-critical
/// work.
class ColorAccuracyIndicator extends ConsumerWidget {
  const ColorAccuracyIndicator({super.key});

  static const _tooltip = 'Color accuracy depends on monitor calibration. '
      'For professional use, calibrate your monitor with a colorimeter.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncStatus = ref.watch(monitorCalibrationProvider);
    final service = MonitorCalibrationService();

    return asyncStatus.when(
      loading: () => _buildBadge(
        context,
        icon: Icons.info_outline,
        label: 'Checking calibration…',
        color: const Color(0xFF9E9E9E),
      ),
      error: (_, __) => _buildBadge(
        context,
        icon: Icons.info_outline,
        label: service.statusMessage(CalibrationStatus.unknown),
        color: service.statusColor(CalibrationStatus.unknown),
      ),
      data: (status) {
        final IconData icon;
        switch (status) {
          case CalibrationStatus.calibrated:
            icon = Icons.check_circle_outline;
          case CalibrationStatus.uncalibrated:
            icon = Icons.warning_amber_outlined;
          case CalibrationStatus.unknown:
            icon = Icons.info_outline;
        }

        return _buildBadge(
          context,
          icon: icon,
          label: service.statusMessage(status),
          color: service.statusColor(status),
        );
      },
    );
  }

  Widget _buildBadge(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Tooltip(
      message: _tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}
