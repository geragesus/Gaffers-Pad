/// Widget test for AUDIT C3: deleting an object from its properties
/// panel must clear the selection. Otherwise the stale selection index
/// afterwards points at a different object (or out of bounds).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/selection_controller.dart';
import 'package:gaffers_pad/views/properties/wall_properties_panel.dart';

void main() {
  testWidgets('wall panel delete clears selection', (tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    final scene = SceneState(walls: [
      Wall(id: 'w1', start: const Point(0, 0), end: const Point(3, 0)),
      Wall(id: 'w2', start: const Point(0, 2), end: const Point(4, 2)),
    ]);
    container.read(sceneControllerProvider.notifier).setState(scene);
    container.read(selectionControllerProvider.notifier).selectOne(
          const SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: WallPropertiesPanel(wallIndex: 0)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Удалить стену'));
    await tester.tap(find.text('Удалить стену'));
    await tester.pumpAndSettle();

    // Wall deleted from the scene...
    expect(container.read(sceneControllerProvider).walls.map((w) => w.id),
        ['w2']);
    // ...and the selection must be cleared, not left pointing at index 0
    // (which now denotes w2).
    expect(container.read(selectionControllerProvider).isEmpty, isTrue);
  });
}
