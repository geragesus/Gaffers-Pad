/// Floor operations vs undo (AUDIT C5 follow-up):
/// add/delete/rename record one undo entry each; merely switching the
/// active floor (including "Все этажи") must NOT touch undo/redo stacks.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/floor.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';
import 'package:gaffers_pad/views/panels/floor_selector_panel.dart';

SceneState _scene({String? activeFloorId}) => SceneState(
      floors: const [
        Floor(id: 'f1', name: 'F1', elevationM: 0),
        Floor(id: 'f2', name: 'F2', elevationM: 3),
      ],
      activeFloorId: activeFloorId,
    );

Future<ProviderContainer> _pump(WidgetTester tester, SceneState scene) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(sceneControllerProvider.notifier).setState(scene);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: FloorSelectorPanel())),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

bool _canUndo(ProviderContainer c) => c.read(undoManagerProvider).canUndo;

/// Засеять историю: undo-стек пуст, redo содержит одну запись,
/// текущая сцена — [_scene()] (активный этаж снят).
void _seedRedo(ProviderContainer c) {
  final undo = c.read(undoManagerProvider.notifier);
  final scenes = c.read(sceneControllerProvider.notifier);
  scenes.setState(_scene());
  undo.recordAction(_scene());
  scenes.setState(_scene(activeFloorId: 'f2'));
  undo.undo();
}

void main() {
  testWidgets('tapping a floor chip does not touch undo/redo stacks',
      (tester) async {
    final c = await _pump(tester, _scene());
    _seedRedo(c);
    expect(_canUndo(c), isFalse);
    expect(c.read(undoManagerProvider).redoStack, hasLength(1));

    await tester.tap(find.text('F1'));
    await tester.pumpAndSettle();

    expect(c.read(sceneControllerProvider).activeFloorId, 'f1');
    expect(_canUndo(c), isFalse, reason: 'switching floors is not undoable');
    expect(c.read(undoManagerProvider).redoStack, hasLength(1),
        reason: 'switching floors must not erase redo');
  });

  testWidgets('tapping "Все" does not touch undo/redo stacks',
      (tester) async {
    final c = await _pump(tester, _scene(activeFloorId: 'f1'));
    _seedRedo(c);

    await tester.tap(find.text('Все'));
    await tester.pumpAndSettle();

    expect(c.read(sceneControllerProvider).activeFloorId, isNull);
    expect(_canUndo(c), isFalse);
    expect(c.read(undoManagerProvider).redoStack, hasLength(1));
  });

  testWidgets('adding a floor records undo', (tester) async {
    final c = await _pump(tester, _scene());

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'F3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();

    expect(c.read(sceneControllerProvider).floors, hasLength(3));
    expect(_canUndo(c), isTrue);
  });

  testWidgets('deleting a floor records undo', (tester) async {
    final c = await _pump(tester, _scene());

    await tester.longPress(find.text('F2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();

    expect(c.read(sceneControllerProvider).floors.map((f) => f.id), ['f1']);
    expect(_canUndo(c), isTrue);
  });

  testWidgets('renaming a floor records undo', (tester) async {
    final c = await _pump(tester, _scene());

    await tester.longPress(find.text('F2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Переименовать'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'F2-new');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();

    expect(c.read(sceneControllerProvider).floors[1].name, 'F2-new');
    expect(_canUndo(c), isTrue);
  });
}
