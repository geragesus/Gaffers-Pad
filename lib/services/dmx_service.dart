import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/fixture.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Конфликт DMX-адресации.
class DmxConflict {
  final String fixtureId1;
  final String fixtureId2;
  final int universe;
  final int startAddress;
  final int endAddress;

  const DmxConflict({
    required this.fixtureId1,
    required this.fixtureId2,
    required this.universe,
    required this.startAddress,
    required this.endAddress,
  });
}

/// Сервис DMX-адресации.
///
/// Реализует требования:
/// - 45.1: DMX-свойства в модели Fixture (уже есть)
/// - 45.2: Автоматическая адресация без конфликтов
/// - 45.3: Соблюдение границ юниверса (512 каналов)
/// - 45.4: Обнаружение конфликтов
class DmxService {
  final Ref _ref;

  DmxService(this._ref);

  static const int _channelsPerUniverse = 512;
  static const int _defaultChannelCount = 1;

  /// Автоматически назначить DMX-адреса всем приборам (Req 45.2).
  ///
  /// Назначает адреса последовательно, переходя на следующий юниверс
  /// при достижении границы 512 каналов (Req 45.3).
  void autoAddress() {
    final scene = _ref.read(sceneControllerProvider);
    // AUDIT C9: без приборов записывать нечего — шага undo не должно быть.
    if (scene.fixtures.isEmpty) return;
    _ref.read(undoManagerProvider.notifier).recordAction(scene);

    int universe = 1;
    int nextAddress = 1;
    var updatedScene = scene;

    for (var i = 0; i < scene.fixtures.length; i++) {
      final fixture = scene.fixtures[i];
      final channels = _getChannelCount(fixture);

      // Проверяем, помещается ли прибор в текущий юниверс
      if (nextAddress + channels - 1 > _channelsPerUniverse) {
        universe++;
        nextAddress = 1;
      }

      final updated = fixture.copyWith(
        dmxUniverse: universe,
        dmxAddress: nextAddress,
      );
      updatedScene = updatedScene.updateFixtureAt(i, updated);
      nextAddress += channels;
    }

    _ref.read(sceneControllerProvider.notifier).setState(updatedScene);
  }

  /// Назначить конкретный адрес прибору.
  bool assignAddress(String fixtureId, int universe, int address) {
    final scene = _ref.read(sceneControllerProvider);
    final idx = scene.fixtures.indexWhere((f) => f.id == fixtureId);
    if (idx < 0) return false;

    final fixture = scene.fixtures[idx];
    final channels = _getChannelCount(fixture);

    // Проверяем границы юниверса (Req 45.3)
    if (address < 1 || address + channels - 1 > _channelsPerUniverse) {
      return false;
    }

    // Проверяем конфликты (Req 45.4)
    final conflicts = _findConflicts(
      scene.fixtures,
      fixtureId,
      universe,
      address,
      channels,
    );
    if (conflicts.isNotEmpty) return false;

    _ref.read(undoManagerProvider.notifier).recordAction(scene);
    final updated = fixture.copyWith(
      dmxUniverse: universe,
      dmxAddress: address,
    );
    _ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateFixtureAt(idx, updated));
    return true;
  }

  /// Найти все конфликты адресации (Req 45.4).
  List<DmxConflict> detectAllConflicts() {
    final scene = _ref.read(sceneControllerProvider);
    final conflicts = <DmxConflict>[];

    for (var i = 0; i < scene.fixtures.length; i++) {
      final f1 = scene.fixtures[i];
      if (f1.dmxUniverse == null || f1.dmxAddress == null) continue;

      for (var j = i + 1; j < scene.fixtures.length; j++) {
        final f2 = scene.fixtures[j];
        if (f2.dmxUniverse == null || f2.dmxAddress == null) continue;
        if (f1.dmxUniverse != f2.dmxUniverse) continue;

        final f1End = f1.dmxAddress! + _getChannelCount(f1) - 1;
        final f2End = f2.dmxAddress! + _getChannelCount(f2) - 1;

        // Проверяем перекрытие диапазонов
        if (f1.dmxAddress! <= f2End && f2.dmxAddress! <= f1End) {
          conflicts.add(DmxConflict(
            fixtureId1: f1.id,
            fixtureId2: f2.id,
            universe: f1.dmxUniverse!,
            startAddress: f2.dmxAddress!,
            endAddress: f2End,
          ));
        }
      }
    }

    return conflicts;
  }

  List<DmxConflict> _findConflicts(
    List<Fixture> fixtures,
    String excludeId,
    int universe,
    int address,
    int channels,
  ) {
    final end = address + channels - 1;
    final conflicts = <DmxConflict>[];

    for (final f in fixtures) {
      if (f.id == excludeId) continue;
      if (f.dmxUniverse != universe || f.dmxAddress == null) continue;

      final fEnd = f.dmxAddress! + _getChannelCount(f) - 1;
      if (address <= fEnd && f.dmxAddress! <= end) {
        conflicts.add(DmxConflict(
          fixtureId1: excludeId,
          fixtureId2: f.id,
          universe: universe,
          startAddress: address,
          endAddress: end,
        ));
      }
    }

    return conflicts;
  }

  int _getChannelCount(Fixture fixture) => _defaultChannelCount;
}

/// Провайдер DMX-сервиса.
final dmxServiceProvider = Provider<DmxService>((ref) => DmxService(ref));
