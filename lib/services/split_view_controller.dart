import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/project/shot.dart';
import '../models/scene_state.dart';
import '../views/canvas/canvas_state.dart';

/// Состояние режима сравнения двух видов (Requirements 44.1–44.5).
@immutable
class SplitViewState {
  /// Активен ли режим split view
  final bool isActive;

  /// Левый шот/снимок (null = текущая сцена)
  final Shot? leftShot;

  /// Правый шот/снимок для сравнения
  final Shot? rightShot;

  /// Вьюпорт левой панели
  final CanvasViewport leftViewport;

  /// Вьюпорт правой панели
  final CanvasViewport rightViewport;

  /// Синхронизировать ли пан и зум между панелями (Req 44.3)
  final bool syncViewports;

  /// Показывать ли различия в расположении приборов (Req 44.4, 44.5)
  final bool showDifferences;

  const SplitViewState({
    this.isActive = false,
    this.leftShot,
    this.rightShot,
    this.leftViewport = const CanvasViewport(),
    this.rightViewport = const CanvasViewport(),
    this.syncViewports = true,
    this.showDifferences = true,
  });

  SplitViewState copyWith({
    bool? isActive,
    Shot? leftShot,
    Shot? rightShot,
    CanvasViewport? leftViewport,
    CanvasViewport? rightViewport,
    bool? syncViewports,
    bool? showDifferences,
    bool clearLeftShot = false,
    bool clearRightShot = false,
  }) =>
      SplitViewState(
        isActive: isActive ?? this.isActive,
        leftShot: clearLeftShot ? null : (leftShot ?? this.leftShot),
        rightShot: clearRightShot ? null : (rightShot ?? this.rightShot),
        leftViewport: leftViewport ?? this.leftViewport,
        rightViewport: rightViewport ?? this.rightViewport,
        syncViewports: syncViewports ?? this.syncViewports,
        showDifferences: showDifferences ?? this.showDifferences,
      );
}

/// Контроллер режима split view (Requirements 44.1–44.5).
class SplitViewController extends StateNotifier<SplitViewState> {
  SplitViewController() : super(const SplitViewState());

  /// Включить/выключить режим split view.
  void toggle() {
    state = state.copyWith(isActive: !state.isActive);
  }

  /// Активировать режим split view.
  void activate() {
    state = state.copyWith(isActive: true);
  }

  /// Деактивировать режим split view.
  void deactivate() {
    state = state.copyWith(isActive: false);
  }

  /// Установить левый шот для сравнения (Req 44.1).
  void setLeftShot(Shot? shot) {
    if (shot == null) {
      state = state.copyWith(clearLeftShot: true);
    } else {
      state = state.copyWith(leftShot: shot);
    }
  }

  /// Установить правый шот для сравнения (Req 44.1, 44.2).
  void setRightShot(Shot? shot) {
    if (shot == null) {
      state = state.copyWith(clearRightShot: true);
    } else {
      state = state.copyWith(rightShot: shot);
    }
  }

  /// Обновить вьюпорт левой панели (Req 44.3).
  void setLeftViewport(CanvasViewport viewport) {
    if (state.syncViewports) {
      // Синхронизируем правый с левым (Req 44.3)
      state = state.copyWith(
        leftViewport: viewport,
        rightViewport: viewport,
      );
    } else {
      state = state.copyWith(leftViewport: viewport);
    }
  }

  /// Обновить вьюпорт правой панели (Req 44.3).
  void setRightViewport(CanvasViewport viewport) {
    if (state.syncViewports) {
      // Синхронизируем левый с правым (Req 44.3)
      state = state.copyWith(
        leftViewport: viewport,
        rightViewport: viewport,
      );
    } else {
      state = state.copyWith(rightViewport: viewport);
    }
  }

  /// Переключить синхронизацию вьюпортов (Req 44.3).
  void toggleSync() {
    state = state.copyWith(syncViewports: !state.syncViewports);
  }

  /// Переключить отображение различий (Req 44.4, 44.5).
  void toggleDifferences() {
    state = state.copyWith(showDifferences: !state.showDifferences);
  }

  /// Сбросить вьюпорты к начальному состоянию.
  void resetViewports() {
    const vp = CanvasViewport();
    state = state.copyWith(leftViewport: vp, rightViewport: vp);
  }
}

/// Провайдер контроллера split view.
final splitViewControllerProvider =
    StateNotifierProvider<SplitViewController, SplitViewState>(
  (ref) => SplitViewController(),
);

/// Вычисляет различия в расположении приборов между двумя сценами.
///
/// Возвращает три списка ID приборов:
/// - [onlyInLeft]: только в левой сцене
/// - [onlyInRight]: только в правой сцене
/// - [movedInRight]: в обоих, но с разными позициями (порог 0.05 м)
class FixtureDifferences {
  /// ID приборов только в левой сцене (удалены в правой) (Req 44.4)
  final Set<String> onlyInLeft;

  /// ID приборов только в правой сцене (добавлены в правой) (Req 44.4)
  final Set<String> onlyInRight;

  /// ID приборов в обоих, но перемещённых (Req 44.5)
  final Set<String> movedInRight;

  const FixtureDifferences({
    required this.onlyInLeft,
    required this.onlyInRight,
    required this.movedInRight,
  });

  bool get hasDifferences =>
      onlyInLeft.isNotEmpty ||
      onlyInRight.isNotEmpty ||
      movedInRight.isNotEmpty;

  /// Вычислить различия между двумя сценами.
  static FixtureDifferences compute(SceneState left, SceneState right) {
    const positionThreshold = 0.05; // 5 см

    // Сопоставляем приборы по модели + ближайшей позиции
    final leftModels = <String, List<_FixtureRef>>{};
    for (final f in left.fixtures) {
      leftModels
          .putIfAbsent(f.model, () => [])
          .add(_FixtureRef(f.id, x: f.position.x, y: f.position.y));
    }

    final rightModels = <String, List<_FixtureRef>>{};
    for (final f in right.fixtures) {
      rightModels
          .putIfAbsent(f.model, () => [])
          .add(_FixtureRef(f.id, x: f.position.x, y: f.position.y));
    }

    final onlyInLeft = <String>{};
    final onlyInRight = <String>{};
    final movedInRight = <String>{};

    // Все модели из обоих
    final allModels = {...leftModels.keys, ...rightModels.keys};

    for (final model in allModels) {
      final lefts = List<_FixtureRef>.from(leftModels[model] ?? []);
      final rights = List<_FixtureRef>.from(rightModels[model] ?? []);

      if (lefts.isEmpty) {
        // Только в правой
        for (final r in rights) {
          onlyInRight.add(r.id);
        }
        continue;
      }
      if (rights.isEmpty) {
        // Только в левой
        for (final l in lefts) {
          onlyInLeft.add(l.id);
        }
        continue;
      }

      // Сопоставление по расстоянию
      final matchedRight = <String>{};
      for (final l in lefts) {
        double minDist = double.infinity;
        _FixtureRef? closest;

        for (final r in rights) {
          if (matchedRight.contains(r.id)) continue;
          final dx = r.x - l.x;
          final dy = r.y - l.y;
          final dist = dx * dx + dy * dy;
          if (dist < minDist) {
            minDist = dist;
            closest = r;
          }
        }

        if (closest == null) {
          onlyInLeft.add(l.id);
        } else {
          matchedRight.add(closest.id);
          if (minDist > positionThreshold * positionThreshold) {
            movedInRight.add(closest.id);
          }
        }
      }

      // Правые без пары — только в правой
      for (final r in rights) {
        if (!matchedRight.contains(r.id)) {
          onlyInRight.add(r.id);
        }
      }
    }

    return FixtureDifferences(
      onlyInLeft: onlyInLeft,
      onlyInRight: onlyInRight,
      movedInRight: movedInRight,
    );
  }
}

/// Вспомогательная ссылка на прибор с позицией.
class _FixtureRef {
  final String id;
  final double x;
  final double y;

  const _FixtureRef(this.id, {required this.x, required this.y});
}
