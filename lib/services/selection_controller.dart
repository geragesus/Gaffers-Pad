import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/actor_path.dart';
import '../models/scene_state.dart';

/// Тип выбранного объекта.
enum SelectionType {
  wall,
  opening,
  fixture,
  actor,
  camera,
  stand,
  furniture,
  note,

  /// Точка маршрута актёра (Этап 4): id = id точки, index = позиция в маршруте.
  pathPoint
}

/// Один выбранный объект.
@immutable
class SelectedObject {
  final String id;
  final SelectionType type;
  final int index;

  const SelectedObject({
    required this.id,
    required this.type,
    required this.index,
  });

  @override
  bool operator ==(Object other) =>
      other is SelectedObject && other.id == id && other.type == type;

  @override
  int get hashCode => Object.hash(id, type);
}

/// Состояние выделения.
@immutable
class SelectionState {
  final List<SelectedObject> selected;

  const SelectionState({this.selected = const []});

  bool get isEmpty => selected.isEmpty;
  bool get isNotEmpty => selected.isNotEmpty;
  bool get isSingle => selected.length == 1;
  bool get isMulti => selected.length > 1;

  bool isSelected(String id) => selected.any((s) => s.id == id);

  Set<String> get selectedIds => selected.map((s) => s.id).toSet();

  SelectedObject? get single => isSingle ? selected.first : null;

  SelectionState copyWith({List<SelectedObject>? selected}) =>
      SelectionState(selected: selected ?? this.selected);
}

/// Контроллер выделения объектов.
///
/// Реализует требования:
/// - 17.1: Клик для выбора одного объекта
/// - 17.2: Ctrl+клик для мультивыбора
/// - 17.3: Прямоугольное выделение
/// - 17.4: Перемещение нескольких объектов
/// - 17.5: Общая панель свойств
class SelectionController extends StateNotifier<SelectionState> {
  SelectionController() : super(const SelectionState());

  /// Выбрать один объект (сбрасывает предыдущий выбор).
  void selectOne(SelectedObject obj) {
    state = SelectionState(selected: [obj]);
  }

  /// Добавить/убрать объект из выбора (Ctrl+клик).
  void toggleSelection(SelectedObject obj) {
    final current = [...state.selected];
    final idx = current.indexWhere((s) => s.id == obj.id);
    if (idx >= 0) {
      current.removeAt(idx);
    } else {
      current.add(obj);
    }
    state = state.copyWith(selected: current);
  }

  /// Выбрать несколько объектов (прямоугольное выделение).
  void selectMultiple(List<SelectedObject> objects) {
    state = SelectionState(selected: objects);
  }

  /// Снять выделение со всех объектов.
  void clearSelection() {
    state = const SelectionState();
  }

  /// Привести выделение в соответствие с [scene]: переразрешить индексы
  /// по id, отсутствующие объекты отбросить. Вызывать после любой смены
  /// сцены целиком (load, new project, undo, redo).
  void pruneToScene(SceneState scene) {
    final resolved = resolveSelection(scene, state.selected);
    var unchanged = resolved.length == state.selected.length;
    if (unchanged) {
      for (var i = 0; i < resolved.length; i++) {
        if (resolved[i].id != state.selected[i].id ||
            resolved[i].index != state.selected[i].index) {
          unchanged = false;
          break;
        }
      }
    }
    if (!unchanged) {
      state = SelectionState(selected: resolved);
    }
  }

  /// Снять выделение с конкретного объекта.
  void deselect(String id) {
    state = state.copyWith(
      selected: state.selected.where((s) => s.id != id).toList(),
    );
  }
}

/// Провайдер состояния выделения.
final selectionControllerProvider =
    StateNotifierProvider<SelectionController, SelectionState>(
  (ref) => SelectionController(),
);

// ── Разрешение selection по id (AUDIT C1/C2) ────────────────────────────────
//
// SelectedObject хранит и id, и index. Индекс устаревает при любом
// удалении/смене сцены, поэтому авторитетен именно id: все потребители
// обязаны получать актуальный индекс через эти функции, а не доверять
// сохранённому index. Кандидат с отсутствующим id отбрасывается.

int? _indexOfId(List<dynamic> items, String id) {
  final i = items.indexWhere((o) => (o as dynamic).id == id);
  return i < 0 ? null : i;
}

/// Актуальный индекс выбранного объекта в сцене — по id, не по сохранённому
/// index. Null, если объекта с таким id в сцене больше нет.
int? resolveSelectionIndex(SceneState scene, SelectedObject sel) {
  switch (sel.type) {
    case SelectionType.wall:
      return _indexOfId(scene.walls, sel.id);
    case SelectionType.opening:
      return _indexOfId(scene.openings, sel.id);
    case SelectionType.fixture:
      return _indexOfId(scene.fixtures, sel.id);
    case SelectionType.actor:
      return _indexOfId(scene.actors, sel.id);
    case SelectionType.camera:
      return _indexOfId(scene.cameras, sel.id);
    case SelectionType.stand:
      return _indexOfId(scene.stands, sel.id);
    case SelectionType.furniture:
      return _indexOfId(scene.furniture, sel.id);
    case SelectionType.note:
      return _indexOfId(scene.notes, sel.id);
    case SelectionType.pathPoint:
      for (final path in scene.actorPaths) {
        final i = path.points.indexWhere((p) => p.id == sel.id);
        if (i >= 0) return i;
      }
      return null;
  }
}

/// Перезаполнить индексы выбранных объектов по их id в текущей сцене,
/// отсутствующие — отбросить.
List<SelectedObject> resolveSelection(
    SceneState scene, List<SelectedObject> selected) {
  final resolved = <SelectedObject>[];
  for (final sel in selected) {
    final index = resolveSelectionIndex(scene, sel);
    if (index != null) {
      resolved.add(
          SelectedObject(id: sel.id, type: sel.type, index: index));
    }
  }
  return resolved;
}

/// Удалить все выбранные объекты из сцены.
///
/// Индексы разрешаются по id, затем объекты каждого типа удаляются по
/// убыванию индекса — иначе удаление пары соседних объектов одного типа
/// сдвигало индексы и удаляло не те объекты (AUDIT C1).
SceneState deleteSelectedObjects(
    SceneState scene, List<SelectedObject> selected) {
  var result = scene;
  // Точки маршрутов: удалить точку, перерассчитать времена (Этап 4).
  for (final sel in selected.where((s) => s.type == SelectionType.pathPoint)) {
    for (final path in result.actorPaths) {
      if (path.points.any((p) => p.id == sel.id)) {
        final kept = path.points.where((p) => p.id != sel.id).toList();
        result = kept.isEmpty
            ? result.removeActorPath(path.actorId)
            : result.upsertActorPath(
                ActorPath(actorId: path.actorId, points: retimePoints(kept)));
        break;
      }
    }
  }
  for (final type in SelectionType.values) {
    // Все индексы этого типа разрешаем ДО любых удалений типа.
    final indices = selected
        .where((s) => s.type == type)
        .map((s) => resolveSelectionIndex(result, s))
        .whereType<int>()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    for (final index in indices) {
      result = switch (type) {
        SelectionType.wall => result.removeWallAt(index),
        SelectionType.opening => result.removeOpeningAt(index),
        SelectionType.fixture => result.removeFixtureAt(index),
        SelectionType.actor => result.removeActorAt(index),
        SelectionType.camera => result.removeCameraAt(index),
        SelectionType.stand => result.removeStandAt(index),
        SelectionType.furniture => result.removeFurnitureAt(index),
        SelectionType.note => result.removeNoteAt(index),
        SelectionType.pathPoint => result,
      };
    }
  }
  return result;
}
