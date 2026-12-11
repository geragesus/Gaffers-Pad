/// DXF import must be a single undoable action (AUDIT C5 follow-up):
/// applying imported walls records the pre-import scene once.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/services/dxf_wall_converter.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

final _refProvider = Provider<Ref>((ref) => ref);

void main() {
  test('applyImportedWalls adds walls as one undoable step', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);

    applyImportedWalls(ref, [
      Wall(id: 'dxf1', start: const Point(0, 0), end: const Point(2, 0)),
      Wall(id: 'dxf2', start: const Point(0, 1), end: const Point(3, 1)),
    ]);

    expect(
      container.read(sceneControllerProvider).walls.map((w) => w.id),
      ['dxf1', 'dxf2'],
    );
    expect(container.read(undoManagerProvider).canUndo, isTrue);

    container.read(undoManagerProvider.notifier).undo();
    expect(container.read(sceneControllerProvider).walls, isEmpty);
  });

  test('applyImportedWalls with no walls records nothing', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ref = container.read(_refProvider);

    applyImportedWalls(ref, const []);

    expect(container.read(undoManagerProvider).canUndo, isFalse);
  });
}
