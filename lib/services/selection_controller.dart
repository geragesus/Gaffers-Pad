import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Тип выбранного объекта.
enum SelectionType {
  wall,
  opening,
  fixture,
  actor,
  camera,
  stand,
  furniture,
  note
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
