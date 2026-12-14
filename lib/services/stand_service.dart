import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/fixture.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Сервис управления стойками и привязкой приборов.
///
/// Реализует требования 26.5, 26.6, 26.10:
/// - Привязка прибора к стойке
/// - Ограничение высоты прибора высотой стойки
/// - Обновление позиции прибора при изменении высоты стойки
class StandService {
  final Ref _ref;

  StandService(this._ref);

  /// Привязать прибор [fixtureId] к стойке [standId].
  void attachFixtureToStand(String fixtureId, String standId) {
    final scene = _ref.read(sceneControllerProvider);

    final fixtureIdx = scene.fixtures.indexWhere((f) => f.id == fixtureId);
    final standIdx = scene.stands.indexWhere((s) => s.id == standId);
    if (fixtureIdx < 0 || standIdx < 0) return;
    // AUDIT C9: запись в undo — только после валидации, иначе фантомный шаг.
    _ref.read(undoManagerProvider.notifier).recordAction(scene);

    final stand = scene.stands[standIdx];
    final fixture = scene.fixtures[fixtureIdx];

    // Ограничиваем высоту прибора высотой стойки (Req 26.10)
    final clampedZ = fixture.position.z.clamp(stand.minHeight, stand.maxHeight);

    final updated = fixture.copyWith(
      standId: standId,
      position: fixture.position.copyWith(
        x: stand.position.x,
        y: stand.position.y,
        z: clampedZ,
      ),
    );

    _ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateFixtureAt(fixtureIdx, updated));
  }

  /// Отвязать прибор от стойки.
  void detachFixture(String fixtureId) {
    final scene = _ref.read(sceneControllerProvider);

    final idx = scene.fixtures.indexWhere((f) => f.id == fixtureId);
    if (idx < 0) return;
    _ref.read(undoManagerProvider.notifier).recordAction(scene);

      final updated = scene.fixtures[idx].copyWith(clearStandId: true);
    _ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateFixtureAt(idx, updated));
  }

  /// Обновить высоту стойки и синхронизировать привязанные приборы (Req 26.10).
  void updateStandHeight(String standId, double newHeight) {
    final scene = _ref.read(sceneControllerProvider);

    final standIdx = scene.stands.indexWhere((s) => s.id == standId);
    if (standIdx < 0) return;
    _ref.read(undoManagerProvider.notifier).recordAction(scene);

    final stand = scene.stands[standIdx];
    final clampedHeight = newHeight.clamp(stand.minHeight, stand.maxHeight);

    // Обновляем стойку
    var updatedScene = scene.updateStandAt(
      standIdx,
      stand.copyWith(currentHeight: clampedHeight),
    );

    // Обновляем все привязанные приборы
    for (var i = 0; i < updatedScene.fixtures.length; i++) {
      final f = updatedScene.fixtures[i];
      if (f.standId == standId) {
        updatedScene = updatedScene.updateFixtureAt(
          i,
          f.copyWith(
            position: f.position.copyWith(
              x: stand.position.x,
              y: stand.position.y,
              z: clampedHeight,
            ),
          ),
        );
      }
    }

    _ref.read(sceneControllerProvider.notifier).setState(updatedScene);
  }

  /// Получить все приборы, привязанные к стойке.
  List<Fixture> getAttachedFixtures(String standId) {
    final scene = _ref.read(sceneControllerProvider);
    return scene.fixtures.where((f) => f.standId == standId).toList();
  }
}

/// Провайдер сервиса стоек.
final standServiceProvider = Provider<StandService>(
  (ref) => StandService(ref),
);
