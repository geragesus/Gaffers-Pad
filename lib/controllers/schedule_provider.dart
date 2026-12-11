import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/shot.dart';
import '../models/scene_state.dart';
import '../services/production_schedule.dart';

/// Notifier that manages [ProductionSchedule] with full CRUD for
/// shooting days and their shots.
///
/// Implements Requirement 61.6 – production schedule UI.
class ScheduleNotifier extends StateNotifier<ProductionSchedule> {
  static const _uuid = Uuid();

  ScheduleNotifier()
      : super(ProductionSchedule(
          id: const Uuid().v4(),
          projectName: 'Новый проект',
        ));

  // ── Shooting Days ─────────────────────────────────────────────────────────

  /// Add a new shooting day with the given [date], [location], and [notes].
  void addShootingDay({
    required DateTime date,
    required String location,
    String notes = '',
  }) {
    final day = ShootingDay(
      id: _uuid.v4(),
      date: date,
      location: location,
      notes: notes,
    );
    state = state.addDay(day);
  }

  /// Remove the shooting day at [index].
  void removeShootingDay(int index) {
    state = state.removeDayAt(index);
  }

  /// Update (replace) the shooting day at [index] with [day].
  void updateShootingDay(int index, ShootingDay day) {
    if (index < 0 || index >= state.days.length) return;
    state = state.updateDayAt(index, day);
  }

  // ── Shots within a day ────────────────────────────────────────────────────

  /// Add a labelled shot (by [shotNumber]) to the day at [dayIndex].
  ///
  /// Creates a minimal [Shot] that carries only the number/label.
  void addShotToDay(int dayIndex, String shotNumber) {
    if (dayIndex < 0 || dayIndex >= state.days.length) return;
    final shot = Shot(
      id: _uuid.v4(),
      number: shotNumber,
      description: '',
      sceneState: const SceneState(),
    );
    final day = state.days[dayIndex];
    state = state.updateDayAt(dayIndex, day.addShot(shot));
  }

  /// Remove the shot with [shotId] from the day at [dayIndex].
  void removeShotFromDay(int dayIndex, String shotId) {
    if (dayIndex < 0 || dayIndex >= state.days.length) return;
    final day = state.days[dayIndex];
    state = state.updateDayAt(dayIndex, day.removeShot(shotId));
  }

  // ── Drag-and-drop ─────────────────────────────────────────────────────────

  /// Move a shot identified by [shotId] from [sourceDayIndex] to [targetDayIndex].
  void moveShotToDay({
    required int sourceDayIndex,
    required int targetDayIndex,
    required String shotId,
  }) {
    if (sourceDayIndex == targetDayIndex) return;
    if (sourceDayIndex < 0 || sourceDayIndex >= state.days.length) return;
    if (targetDayIndex < 0 || targetDayIndex >= state.days.length) return;

    final sourceDay = state.days[sourceDayIndex];
    final shot = sourceDay.shots.where((s) => s.id == shotId).firstOrNull;
    if (shot == null) return;

    final updatedSource = sourceDay.removeShot(shotId);
    final updatedTarget = state.days[targetDayIndex].addShot(shot);

    final days = [...state.days];
    days[sourceDayIndex] = updatedSource;
    days[targetDayIndex] = updatedTarget;
    state = state.copyWith(days: days);
  }
}

/// Global [StateNotifierProvider] for the production schedule.
///
/// Implements Requirement 61.6.
final scheduleProvider =
    StateNotifierProvider<ScheduleNotifier, ProductionSchedule>(
  (ref) => ScheduleNotifier(),
);
