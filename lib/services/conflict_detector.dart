import '../models/schedule/schedule_models.dart';
import '../models/scene_state.dart';

/// Сервис обнаружения конфликтов оборудования.
///
/// Реализует требования 66.1–66.4, 71.1–71.5.
class ConflictDetector {
  const ConflictDetector();

  /// Обнаружить конфликты оборудования в производственном расписании.
  ///
  /// Конфликт возникает, когда суммарное количество единицы оборудования,
  /// требуемое всеми шотами одного съёмочного дня, превышает доступное
  /// количество (req 71.2, 71.3).
  ///
  /// [schedule] — производственное расписание с днями и доступностью.
  /// [shotScenes] — карта shotId → SceneState для разрешения содержимого шотов.
  List<EquipmentConflict> detectConflicts({
    required ProductionSchedule schedule,
    required Map<String, SceneState> shotScenes,
  }) {
    final conflicts = <EquipmentConflict>[];

    for (final day in schedule.days) {
      // Собрать все шоты дня, у которых есть сцена
      final dayShots =
          day.shotIds.where((id) => shotScenes.containsKey(id)).toList();

      if (dayShots.isEmpty) continue;

      // Агрегировать: equipmentId -> { totalQty, shotIds }
      final equipmentUsage = <String, _EquipmentUsage>{};

      for (final shotId in dayShots) {
        final scene = shotScenes[shotId]!;

        // Осветительные приборы — используем model как equipmentId
        for (final fixture in scene.fixtures) {
          final eqId = _fixtureEquipmentId(fixture.manufacturer, fixture.model);
          final eqName =
              _fixtureEquipmentName(fixture.manufacturer, fixture.model);
          final usage = equipmentUsage.putIfAbsent(
            eqId,
            () => _EquipmentUsage(id: eqId, name: eqName),
          );
          usage.shotIds.add(shotId);
          usage.totalQty++;
        }

        // Стойки — используем тип как equipmentId
        for (final stand in scene.stands) {
          final eqId = 'stand:${stand.type}';
          final eqName = stand.type;
          final usage = equipmentUsage.putIfAbsent(
            eqId,
            () => _EquipmentUsage(id: eqId, name: eqName),
          );
          usage.shotIds.add(shotId);
          usage.totalQty++;
        }
      }

      // Сравнить с доступным количеством и создать конфликты
      for (final entry in equipmentUsage.entries) {
        final eqId = entry.key;
        final usage = entry.value;
        final available = schedule.availability[eqId]?.maxQuantity ?? 1;

        if (usage.totalQty > available) {
          // Определить серьёзность (req 71.3)
          final severity = usage.totalQty > available * 2
              ? ConflictSeverity.critical
              : ConflictSeverity.warning;

          conflicts.add(EquipmentConflict(
            equipmentId: eqId,
            equipmentName: usage.name,
            date: day.date,
            conflictingShotIds: usage.shotIds.toList(),
            requiredQuantity: usage.totalQty,
            availableQuantity: available,
            severity: severity,
          ));
        }
      }
    }

    return conflicts;
  }

  /// Проверить, есть ли конфликт для конкретной единицы оборудования в указанную дату.
  ///
  /// [equipmentId] — идентификатор оборудования.
  /// [date] — дата съёмочного дня.
  /// [schedule] — производственное расписание.
  bool hasConflict(
    String equipmentId,
    DateTime date,
    ProductionSchedule schedule,
  ) {
    final available = schedule.availability[equipmentId]?.maxQuantity ?? 1;

    for (final day in schedule.days) {
      if (!_sameDay(day.date, date)) continue;

      // Count how many shots on this day reference this equipment
      // We can only check against availability here without sceneStates
      // If there's availability info, use it to detect
      final unavailable =
          schedule.availability[equipmentId]?.unavailableDates ?? const [];
      if (unavailable.any((d) => _sameDay(d, date))) {
        return true;
      }

      // Without sceneStates we check if more shots than available quantity
      if (day.shotIds.length > available) {
        return true;
      }
    }
    return false;
  }

  /// Получить конфликты, сгруппированные по серьёзности.
  ///
  /// Возвращает карту [ConflictSeverity] → список конфликтов.
  Map<ConflictSeverity, List<EquipmentConflict>> groupBySeverity(
    List<EquipmentConflict> conflicts,
  ) {
    final result = <ConflictSeverity, List<EquipmentConflict>>{};
    for (final conflict in conflicts) {
      result.putIfAbsent(conflict.severity, () => []).add(conflict);
    }
    return result;
  }

  // ── Вспомогательные методы ────────────────────────────────────────────────

  String _fixtureEquipmentId(String manufacturer, String model) {
    final key = '$manufacturer $model'.trim();
    return 'fixture:$key';
  }

  String _fixtureEquipmentName(String manufacturer, String model) =>
      '$manufacturer $model'.trim();

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// Внутренняя структура для агрегации использования оборудования.
class _EquipmentUsage {
  final String id;
  final String name;
  int totalQty = 0;
  final Set<String> shotIds = {};

  _EquipmentUsage({required this.id, required this.name});
}
