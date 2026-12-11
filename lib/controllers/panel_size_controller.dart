import 'package:flutter_riverpod/flutter_riverpod.dart';

/// State for resizable panels
class PanelSizeState {
  /// Width of left panel (properties) in pixels
  final double leftPanelWidth;

  /// Width of right panel (inspector) in pixels
  final double rightPanelWidth;

  /// Height of timeline in pixels
  final double timelineHeight;

  const PanelSizeState({
    this.leftPanelWidth = 260.0,
    this.rightPanelWidth = 300.0,
    this.timelineHeight = 200.0,
  });

  PanelSizeState copyWith({
    double? leftPanelWidth,
    double? rightPanelWidth,
    double? timelineHeight,
  }) =>
      PanelSizeState(
        leftPanelWidth: leftPanelWidth ?? this.leftPanelWidth,
        rightPanelWidth: rightPanelWidth ?? this.rightPanelWidth,
        timelineHeight: timelineHeight ?? this.timelineHeight,
      );
}

/// Controller for managing panel sizes
class PanelSizeController extends StateNotifier<PanelSizeState> {
  PanelSizeController() : super(const PanelSizeState());

  /// Update left panel width (properties panel)
  void setLeftPanelWidth(double width) {
    // Clamp between 150 and 600
    final clamped = width.clamp(150.0, 600.0);
    state = state.copyWith(leftPanelWidth: clamped);
  }

  /// Update right panel width (inspector panel)
  void setRightPanelWidth(double width) {
    // Clamp between 180 and 600
    final clamped = width.clamp(180.0, 600.0);
    state = state.copyWith(rightPanelWidth: clamped);
  }

  /// Update timeline height
  void setTimelineHeight(double height) {
    // Clamp between 80 and 600
    final clamped = height.clamp(80.0, 600.0);
    state = state.copyWith(timelineHeight: clamped);
  }

  /// Reset to defaults
  void reset() => state = const PanelSizeState();
}

/// Provider for panel size controller
final panelSizeControllerProvider =
    StateNotifierProvider<PanelSizeController, PanelSizeState>(
  (ref) => PanelSizeController(),
);
