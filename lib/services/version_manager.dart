import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/bundle.dart';
import '../models/project/project_version.dart';
import '../models/scene_state.dart';
import 'production_schedule.dart';
import 'scene_controller.dart';
import 'shot_controller.dart';
import 'bundle_service.dart';

/// Максимальное количество именованных версий на проект (Requirement 49.5).
const _maxVersions = 20;

/// Состояние менеджера версий.
class VersionManagerState {
  /// Список версий, отсортированный по дате создания (новые — первые).
  final List<ProjectVersion> versions;

  /// Создать состояние менеджера версий.
  const VersionManagerState({this.versions = const []});

  /// Вернуть копию с изменёнными полями.
  VersionManagerState copyWith({List<ProjectVersion>? versions}) =>
      VersionManagerState(versions: versions ?? this.versions);
}

/// Менеджер версий проекта (Requirement 49.1–49.5).
///
/// Позволяет создавать именованные версии, просматривать историю
/// и восстанавливать состояние проекта.
class VersionManager extends StateNotifier<VersionManagerState> {
  final Ref _ref;
  static const _uuid = Uuid();

  /// Создать менеджер версий.
  VersionManager(this._ref) : super(const VersionManagerState());

  /// Создать именованную версию текущего состояния проекта (Req 49.1, 49.2).
  ///
  /// Сохраняет полный снимок проекта: сцену, структуру шотов, расписание
  /// и бандлы. Если количество версий превышает [_maxVersions], удаляет
  /// самую старую (Req 49.5).
  ProjectVersion createVersion(String name, String comment) {
    final scene = _ref.read(sceneControllerProvider);
    final structure = _ref.read(shotControllerProvider);
    final schedule = _ref.read(productionScheduleProvider);
    final bundleService = _ref.read(bundleServiceProvider);

    // Собираем полный снимок проекта (Req 49.2)
    final snapshot = <String, dynamic>{
      'scene': scene.toJson(),
      'projectStructure': {
        'scenes': structure.scenes.map((s) => s.toJson()).toList(),
        'currentSceneId': structure.currentSceneId,
        'currentShotId': structure.currentShotId,
      },
      'schedule': schedule.toJson(),
      if (bundleService.bundles.isNotEmpty)
        'bundles': bundleService.toJsonList(),
    };

    final version = ProjectVersion(
      id: _uuid.v4(),
      name: name,
      comment: comment,
      createdAt: DateTime.now(),
      projectSnapshot: snapshot,
    );

    var updated = [version, ...state.versions];

    // Ограничиваем количество версий (Req 49.5)
    if (updated.length > _maxVersions) {
      updated = updated.take(_maxVersions).toList();
    }

    state = state.copyWith(versions: updated);
    return version;
  }

  /// Получить список версий, отсортированный по дате (новые — первые) (Req 49.3).
  List<ProjectVersion> getVersionHistory() {
    final sorted = [...state.versions]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }

  /// Восстановить состояние проекта из версии (Req 49.4).
  ///
  /// Возвращает [SceneState] из снимка версии и применяет его к сцене.
  /// Также восстанавливает структуру шотов и расписание если они присутствуют.
  void restoreVersion(ProjectVersion version) {
    final snapshot = version.projectSnapshot;

    // Восстанавливаем сцену
    final sceneJson = snapshot['scene'] as Map<String, dynamic>?;
    if (sceneJson != null) {
      try {
        final scene = SceneState.fromJson(sceneJson);
        _ref.read(sceneControllerProvider.notifier).setState(scene);
      } catch (_) {
        // Если сцену не удалось восстановить — игнорируем
      }
    }

    // Восстанавливаем структуру шотов
    final structureJson = snapshot['projectStructure'] as Map<String, dynamic>?;
    if (structureJson != null) {
      try {
        _ref.read(shotControllerProvider.notifier).loadFromJson(structureJson);
      } catch (_) {
        // Если структуру не удалось восстановить — игнорируем
      }
    }

    // Восстанавливаем производственное расписание
    final scheduleJson = snapshot['schedule'] as Map<String, dynamic>?;
    if (scheduleJson != null) {
      try {
        final schedule = ProductionSchedule.fromJson(scheduleJson);
        _ref.read(productionScheduleProvider.notifier).state = schedule;
      } catch (_) {
        // Если расписание не удалось восстановить — игнорируем
      }
    }

    // Восстанавливаем бандлы
    final bundlesRaw = snapshot['bundles'] as List<dynamic>?;
    if (bundlesRaw != null) {
      try {
        final bundleService = _ref.read(bundleServiceProvider);
        final bundles = bundlesRaw
            .map((b) => Bundle.fromJson(b as Map<String, dynamic>))
            .toList();
        bundleService.loadFromList(bundles);
      } catch (_) {
        // Если бандлы не удалось восстановить — игнорируем
      }
    }
  }

  /// Загрузить версии из JSON (вызывается при загрузке проекта).
  void loadFromJson(List<dynamic> json) {
    try {
      final versions = json
          .map((e) => ProjectVersion.fromJson(e as Map<String, dynamic>))
          .toList();
      // Сортируем по дате (новые — первые)
      versions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      // Берём максимум _maxVersions
      final trimmed = versions.take(_maxVersions).toList();
      state = state.copyWith(versions: trimmed);
    } catch (_) {
      // Если версии не удалось загрузить — оставляем пустой список
    }
  }

  /// Сериализовать список версий в JSON (вызывается при сохранении проекта).
  List<Map<String, dynamic>> toJsonList() =>
      state.versions.map((v) => v.toJson()).toList();

  /// Сбросить список версий (при создании нового проекта).
  void reset() {
    state = const VersionManagerState();
  }
}

/// Провайдер менеджера версий.
final versionManagerProvider =
    StateNotifierProvider<VersionManager, VersionManagerState>(
  (ref) => VersionManager(ref),
);
