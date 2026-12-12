/// Тесты Этапа 2 (конструктор локации): модели с locked/objectHeight,
/// снап и калибровка, дублирование/выравнивание/блокировка, точная длина стены,
/// панель мебели.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/furniture.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/object_actions.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/selection_controller.dart';
import 'package:gaffers_pad/services/tools/snap_utils.dart';
import 'package:gaffers_pad/services/tools/wall_tool.dart';
import 'package:gaffers_pad/views/properties/furniture_properties_panel.dart';

void main() {
  group('модели: locked/objectHeight, обратная совместимость JSON', () {
    test('SceneState: равенство списков по значению и поля фона (AUDIT C10a)', () {
      const a = SceneState(
        walls: [Wall(id: 'w', start: Point(0, 0), end: Point(1, 0))],
        backgroundImageScale: 4,
      );
      const b = SceneState(
        walls: [Wall(id: 'w', start: Point(0, 0), end: Point(1, 0))],
        backgroundImageScale: 4,
      );
      const c = SceneState(
        walls: [Wall(id: 'w', start: Point(0, 0), end: Point(1, 0))],
        backgroundImageScale: 5,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });

    test('fixture: clearStandId отвязывает стойку (AUDIT C8)', () {
      const f = Fixture(
        id: 'fx',
        model: 'M',
        position: Point3D(0, 0, 2),
        standId: 'stand-1',
        photometricData: PhotometricData(
            lumens: 1000, beamAngle: 40, fieldAngle: 60, colorTemperature: 5600),
      );
      expect(f.copyWith(clearStandId: true).standId, isNull);
      expect(f.copyWith(standId: null).standId, 'stand-1');
    });
    test('wall: locked пишется только когда true, читается по умолчанию false', () {
      const old = Wall(id: 'w', start: Point(0, 0), end: Point(2, 0));
      expect(old.toJson().containsKey('locked'), isFalse);
      final locked = old.copyWith(locked: true);
      expect(locked.toJson()['locked'], isTrue);
      expect(Wall.fromJson(locked.toJson()).locked, isTrue);
      final fromOld = Wall.fromJson(old.toJson());
      expect(fromOld.locked, isFalse);
    });

    test('opening: locked round-trip и старый JSON без поля', () {
      const o = Opening(id: 'o', wallId: 'w', position: 1, width: 0.9);
      expect(o.toJson().containsKey('locked'), isFalse);
      expect(Opening.fromJson(o.copyWith(locked: true).toJson()).locked, isTrue);
      expect(Opening.fromJson(o.toJson()).locked, isFalse);
    });

    test('furniture: objectHeight и locked, старый JSON без полей', () {      const f = Furniture(
        id: 'f',
        type: 'furniture',
        name: 'Стол',
        position: Point(1, 1),
        size: Dimensions(1.4, 0.8),
      );
      expect(f.toJson().containsKey('objectHeight'), isFalse);
      final withH = f.copyWith(objectHeight: 0.75, locked: true);
      final back = Furniture.fromJson(withH.toJson());
      expect(back.objectHeight, 0.75);
      expect(back.locked, isTrue);
      final fromOld = Furniture.fromJson(f.toJson());
      expect(fromOld.objectHeight, 0);
      expect(fromOld.locked, isFalse);
    });
  });

  group('snap_utils', () {
    test('snapToGrid01 округляет к 0.1 м', () {
      expect(snapToGrid01(const Offset(1.04, 2.96)), const Offset(1.0, 3.0));
      expect(snapToGrid01(const Offset(1.06, 2.94)), const Offset(1.1, 2.9));
    });

    test('constrainDirection45 выравнивает направление к кратному 45°', () {
      final out = constrainDirection45(const Offset(0, 0), const Offset(3, 0.4));
      expect(out.dy, closeTo(0, 1e-9));
      expect(out.dx, closeTo(3.026, 0.01));
      final diag =
          constrainDirection45(const Offset(0, 0), const Offset(2.9, 2.6));
      expect(diag.dx, closeTo(diag.dy, 1e-9));
    });

    test('openingPositionAlongWall зажимает проём внутри стены', () {
      const wall = Wall(id: 'w', start: Point(0, 0), end: Point(4, 0));
      // Клик левее начала: центр не ближе width/2 от конца.
      expect(openingPositionAlongWall(wall, const Offset(-5, 0), 0.9), 0.45);
      expect(openingPositionAlongWall(wall, const Offset(99, 0), 0.9), 3.55);
      expect(openingPositionAlongWall(wall, const Offset(2, 3), 0.9), 2.0);
    });

    test('calibratedBackgroundScale масштабирует пропорционально', () {
      // На плане 2 м, на самом деле 3 м — подложка шире в 1.5 раза.
      expect(
        calibratedBackgroundScale(
            currentScale: 4, distanceMeters: 2, realDistanceMeters: 3),
        6,
      );
      expect(
        calibratedBackgroundScale(
            currentScale: 4, distanceMeters: 0, realDistanceMeters: 3),
        4,
      );
    });
  });

  group('WallTool: точная длина при рисовании', () {
    test('setPreviewLength ставит конец по текущему направлению', () {
      const scene = SceneState(walls: [
        Wall(id: '__preview__', start: Point(1, 1), end: Point(4, 1)),
      ]);
      final out = WallTool.setPreviewLength(scene, 2.5);
      expect(out.walls.single.end, const Point(3.5, 1));
      expect(out.walls.single.id, '__preview__');
    });

    test('finalizePreview меняет id, длина сохраняется', () {
      const scene = SceneState(walls: [
        Wall(id: '__preview__', start: Point(0, 0), end: Point(0, 3)),
      ]);
      final out = WallTool.finalizePreview(scene, 'real-id');
      expect(out.walls.single.id, 'real-id');
      expect(out.walls.single.length, 3);
    });
  });

  group('object_actions', () {
    const wall = Wall(id: 'w1', start: Point(0, 0), end: Point(3, 0));
    final furniture = Furniture(
      id: 'f1',
      type: 'furniture',
      name: 'Стол',
      position: const Point(1, 2),
      size: const Dimensions(1.4, 0.8),
      objectHeight: 0.75,
    );

    test('duplicate: новые id, сдвиг 0.3, locked сброшен у копий стены/мебели', () {
      final scene = SceneState(
        walls: [wall.copyWith(locked: true)],
        furniture: [furniture.copyWith(locked: true)],
      );
      final (next, copies) = duplicateSelectedObjects(scene, const [
        SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
        SelectedObject(id: 'f1', type: SelectionType.furniture, index: 0),
      ]);
      expect(next.walls.length, 2);
      expect(next.furniture.length, 2);
      expect(copies.length, 2);
      final wallCopy = next.walls.last;
      expect(wallCopy.id, isNot('w1'));
      expect(wallCopy.start, const Point(0.3, 0.3));
      expect(wallCopy.locked, isFalse);
      expect(next.furniture.last.position, const Point(1.3, 2.3));
      expect(next.furniture.last.locked, isFalse);
      expect(copies.first.index, 1);
    });

    test('duplicate opening сдвигается вдоль своей стены и зажимается у конца', () {
      final scene = SceneState(
        walls: [wall],
        openings: const [
          Opening(id: 'o1', wallId: 'w1', position: 2.8, width: 0.9),
        ],
      );
      final (next, _) = duplicateSelectedObjects(scene, const [
        SelectedObject(id: 'o1', type: SelectionType.opening, index: 0),
      ]);
      expect(next.openings.length, 2);
      // 2.8 + 0.3 = 3.1 > len - width/2 (3 - 0.45): зажато.
      expect(next.openings.last.position, closeTo(2.55, 1e-9));
      expect(next.openings.last.wallId, 'w1');
    });

    test('align X/Y ставит всех по первому объекту', () {
      final scene = SceneState(furniture: [
        furniture,
        furniture.copyWith(id: 'f2', position: const Point(5, 9)),
        furniture.copyWith(id: 'f3', position: const Point(-2, 4)),
      ]);
      const sel = [
        SelectedObject(id: 'f1', type: SelectionType.furniture, index: 0),
        SelectedObject(id: 'f2', type: SelectionType.furniture, index: 1),
        SelectedObject(id: 'f3', type: SelectionType.furniture, index: 2),
      ];
      final byX = alignSelectedObjects(scene, sel, alignX: true);
      expect(byX.furniture.map((f) => f.position.x), [1.0, 1.0, 1.0]);
      expect(byX.furniture.map((f) => f.position.y), [2.0, 9.0, 4.0]);
      final byY = alignSelectedObjects(scene, sel, alignX: false);
      expect(byY.furniture.map((f) => f.position.y), [2.0, 2.0, 2.0]);
    });

    test('toggleLock переключает только стену/проём/мебель', () {
      final scene = SceneState(
        walls: [wall],
        furniture: [furniture],
        openings: const [Opening(id: 'o1', wallId: 'w1', position: 1, width: 0.9)],
      );
      final next = toggleLockSelected(scene, const [
        SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
        SelectedObject(id: 'f1', type: SelectionType.furniture, index: 0),
        SelectedObject(id: 'o1', type: SelectionType.opening, index: 0),
      ]);
      expect(next.walls.single.locked, isTrue);
      expect(next.furniture.single.locked, isTrue);
      expect(next.openings.single.locked, isTrue);
      final back = toggleLockSelected(next, const [
        SelectedObject(id: 'w1', type: SelectionType.wall, index: 0),
      ]);
      expect(back.walls.single.locked, isFalse);
    });
  });

  group('панель мебели', () {
    testWidgets('показывает подпись/размеры и удаляет с очисткой выделения',
        (tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final scene = SceneState(furniture: [
        Furniture(
          id: 'f1',
          type: 'furniture',
          name: 'Диван',
          position: const Point(1, 1),
          size: const Dimensions(2.0, 0.9),
          objectHeight: 0.8,
        ),
      ]);
      container.read(sceneControllerProvider.notifier).setState(scene);
      container.read(selectionControllerProvider.notifier).selectOne(
            const SelectedObject(
                id: 'f1', type: SelectionType.furniture, index: 0),
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: FurniturePropertiesPanel(furnitureIndex: 0)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Диван'), findsOneWidget);
      expect(find.text('Заблокировать'), findsOneWidget);

      await tester.ensureVisible(find.text('Удалить'));
      await tester.tap(find.text('Удалить'));
      await tester.pumpAndSettle();
      expect(container.read(sceneControllerProvider).furniture, isEmpty);
      expect(container.read(selectionControllerProvider).isEmpty, isTrue);
    });
  });
}
