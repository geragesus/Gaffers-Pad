import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_state.dart';

/// Провайдер состояния сцены.
///
/// Хранит все объекты сцены и предоставляет методы для их изменения.
class SceneController extends StateNotifier<SceneState> {
  SceneController() : super(SceneState.empty());

  /// Заменить всё состояние сцены
  void setState(SceneState newState) {
    state = newState;
  }

  /// Обновить сцену через функцию-трансформер
  void update(SceneState Function(SceneState current) transform) {
    state = transform(state);
  }
}

/// Глобальный провайдер состояния сцены.
final sceneControllerProvider =
    StateNotifierProvider<SceneController, SceneState>(
  (ref) => SceneController(),
);
