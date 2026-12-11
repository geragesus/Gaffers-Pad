import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/shot.dart';

/// Съёмочный день.
///
/// Реализует требования 61.2, 61.4.
@immutable
class ShootingDay {
  /// Уникальный ID.
  final String id;

  /// Дата съёмки.
  final DateTime date;

  /// Название локации.
  final String location;

  /// Список шотов, запланированных на этот день (Req 61.2, 61.3).
  final List<Shot> shots;

  /// Заметки по дню.
  final String notes;

  const ShootingDay({
    required this.id,
    required this.date,
    this.location = '',
    this.shots = const [],
    this.notes = '',
  });

  /// Расчётное время съёмки в часах (Req 61.4).
  ///
  /// Суммирует [Shot.durationSeconds] всех шотов и конвертирует в часы.
  double get estimatedDuration =>
      shots.fold(0.0, (sum, s) => sum + s.durationSeconds) / 3600.0;

  ShootingDay copyWith({
    String? id,
    DateTime? date,
    String? location,
    List<Shot>? shots,
    String? notes,
  }) =>
      ShootingDay(
        id: id ?? this.id,
        date: date ?? this.date,
        location: location ?? this.location,
        shots: shots ?? this.shots,
        notes: notes ?? this.notes,
      );

  /// Добавить шот в день (Req 61.3).
  ShootingDay addShot(Shot shot) => copyWith(shots: [...shots, shot]);

  /// Удалить шот из дня (Req 61.3).
  ShootingDay removeShot(String shotId) =>
      copyWith(shots: shots.where((s) => s.id != shotId).toList());

  /// Переупорядочить шоты (Req 61.5).
  ShootingDay reorderShots(int oldIndex, int newIndex) {
    final list = [...shots];
    final item = list.removeAt(oldIndex);
    final insertAt = oldIndex < newIndex ? newIndex - 1 : newIndex;
    list.insert(insertAt, item);
    return copyWith(shots: list);
  }

  factory ShootingDay.fromJson(Map<String, dynamic> json) => ShootingDay(
        id: json['id'] as String,
        date: DateTime.parse(json['date'] as String),
        location: json['location'] as String? ?? '',
        shots: (json['shots'] as List<dynamic>? ?? [])
            .map((e) => Shot.fromJson(e as Map<String, dynamic>))
            .toList(),
        notes: json['notes'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'location': location,
        'shots': shots.map((s) => s.toJson()).toList(),
        'notes': notes,
      };
}

/// Производственный расписание.
///
/// Реализует требования 61.1–61.6, 62.4, 62.5.
@immutable
class ProductionSchedule {
  /// Уникальный ID.
  final String id;

  /// Название проекта.
  final String projectName;

  /// Список съёмочных дней (Req 61.1, 61.2).
  final List<ShootingDay> days;

  /// Количество подготовительных дней перед началом съёмок (Req 62.5).
  final int prepDays;

  /// Количество заключительных дней после окончания съёмок (Req 62.5).
  final int wrapDays;

  const ProductionSchedule({
    required this.id,
    this.projectName = 'Проект',
    this.days = const [],
    this.prepDays = 1,
    this.wrapDays = 1,
  });

  /// Дата первого съёмочного дня (или null если дней нет).
  DateTime? get firstDay => days.isEmpty
      ? null
      : days.map((d) => d.date).reduce((a, b) => a.isBefore(b) ? a : b);

  /// Дата последнего съёмочного дня (или null если дней нет).
  DateTime? get lastDay => days.isEmpty
      ? null
      : days.map((d) => d.date).reduce((a, b) => a.isAfter(b) ? a : b);

  /// Общий период аренды в днях (Req 62.4).
  ///
  /// Формула: (last_day - first_day + 1) + prepDays + wrapDays.
  int get totalRentalDays {
    if (days.isEmpty) return prepDays + wrapDays;
    final first = firstDay!;
    final last = lastDay!;
    final shootDays = last.difference(first).inDays + 1;
    return shootDays + prepDays + wrapDays;
  }

  ProductionSchedule copyWith({
    String? id,
    String? projectName,
    List<ShootingDay>? days,
    int? prepDays,
    int? wrapDays,
  }) =>
      ProductionSchedule(
        id: id ?? this.id,
        projectName: projectName ?? this.projectName,
        days: days ?? this.days,
        prepDays: prepDays ?? this.prepDays,
        wrapDays: wrapDays ?? this.wrapDays,
      );

  /// Добавить съёмочный день.
  ProductionSchedule addDay(ShootingDay day) => copyWith(days: [...days, day]);

  /// Удалить съёмочный день по индексу.
  ProductionSchedule removeDayAt(int index) {
    final list = [...days]..removeAt(index);
    return copyWith(days: list);
  }

  /// Обновить съёмочный день по индексу.
  ProductionSchedule updateDayAt(int index, ShootingDay day) {
    final list = [...days]..[index] = day;
    return copyWith(days: list);
  }

  /// Собрать список уникального оборудования с максимальным количеством
  /// одновременного использования (Req 62.1–62.3).
  ///
  /// Количество = максимум среди всех дней (Req 62.3).
  Map<String, int> buildRentalList() {
    final maxQty = <String, int>{};
    for (final day in days) {
      final dayQty = <String, int>{};
      for (final shot in day.shots) {
        for (final fixture in shot.sceneState.fixtures) {
          final key = '${fixture.manufacturer} ${fixture.model}'.trim();
          dayQty[key] = (dayQty[key] ?? 0) + 1;
        }
        for (final stand in shot.sceneState.stands) {
          final key = stand.type;
          dayQty[key] = (dayQty[key] ?? 0) + 1;
        }
      }
      // Обновляем максимум (Req 62.3)
      for (final entry in dayQty.entries) {
        if ((maxQty[entry.key] ?? 0) < entry.value) {
          maxQty[entry.key] = entry.value;
        }
      }
    }
    return maxQty;
  }

  /// Обнаружить конфликты оборудования (Req 66.1, 71.1–71.5).
  ///
  /// Конфликт — одно и то же оборудование используется в нескольких шотах
  /// в один и тот же день.
  List<String> detectEquipmentConflicts() {
    final conflicts = <String>[];
    // Группируем дни по дате
    final byDate = <String, List<ShootingDay>>{};
    for (final day in days) {
      final key = _dateKey(day.date);
      byDate.putIfAbsent(key, () => []).add(day);
    }

    for (final sameDays in byDate.values) {
      if (sameDays.length < 2) continue;
      for (var i = 0; i < sameDays.length; i++) {
        for (var j = i + 1; j < sameDays.length; j++) {
          final eq1 = _collectEquipment(sameDays[i]);
          final eq2 = _collectEquipment(sameDays[j]);
          final overlap = eq1.keys.toSet().intersection(eq2.keys.toSet());
          for (final item in overlap) {
            conflicts.add(
              'Конфликт: $item используется в нескольких группах '
              '${sameDays[i].date.toString().substring(0, 10)}',
            );
          }
        }
      }
    }
    return conflicts;
  }

  Map<String, int> _collectEquipment(ShootingDay day) {
    final eq = <String, int>{};
    for (final shot in day.shots) {
      for (final fixture in shot.sceneState.fixtures) {
        final key = '${fixture.manufacturer} ${fixture.model}'.trim();
        eq[key] = (eq[key] ?? 0) + 1;
      }
      for (final stand in shot.sceneState.stands) {
        eq[stand.type] = (eq[stand.type] ?? 0) + 1;
      }
    }
    return eq;
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  factory ProductionSchedule.fromJson(Map<String, dynamic> json) =>
      ProductionSchedule(
        id: json['id'] as String,
        projectName: json['projectName'] as String? ?? 'Проект',
        days: (json['days'] as List<dynamic>? ?? [])
            .map((e) => ShootingDay.fromJson(e as Map<String, dynamic>))
            .toList(),
        prepDays: (json['prepDays'] as int? ?? 1),
        wrapDays: (json['wrapDays'] as int? ?? 1),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectName': projectName,
        'days': days.map((d) => d.toJson()).toList(),
        'prepDays': prepDays,
        'wrapDays': wrapDays,
      };
}

/// Провайдер производственного расписания.
final productionScheduleProvider =
    StateProvider<ProductionSchedule>((ref) => ProductionSchedule(
          id: const Uuid().v4(),
          projectName: 'Новый проект',
        ));
