/// Properties-panel edits must be undoable (AUDIT C5 follow-up):
/// every handler that mutates the scene — discrete applies, dropdowns,
/// deletes and slider drags (once per drag, not per tick) — records
/// exactly one undo entry.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/camera.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/note.dart';
import 'package:gaffers_pad/models/scene_objects/opening.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';
import 'package:gaffers_pad/views/properties/actor_properties_panel.dart';
import 'package:gaffers_pad/views/properties/camera_properties_panel.dart';
import 'package:gaffers_pad/views/properties/fixture_properties_panel.dart';
import 'package:gaffers_pad/views/properties/note_properties_panel.dart';
import 'package:gaffers_pad/views/properties/opening_properties_panel.dart';
import 'package:gaffers_pad/views/properties/wall_properties_panel.dart';

Future<void> _settle(WidgetTester tester) async {
  // Bounded pumps instead of pumpAndSettle: panels contain TextFields
  // whose blinking cursor schedules frames indefinitely.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  SceneState scene,
  Widget panel,
) async {
  tester.view.physicalSize = const Size(600, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer();
  addTearDown(container.dispose);
  container.read(sceneControllerProvider.notifier).setState(scene);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: panel)),
      ),
    ),
  );
  await _settle(tester);
  return container;
}

int _undoLen(ProviderContainer c) =>
    c.read(undoManagerProvider).undoStack.length;

Future<void> _dragSlider(WidgetTester tester, Finder slider) async {
  await tester.drag(slider, const Offset(80, 0));
  await _settle(tester);
}

SceneState _wallScene() => SceneState(walls: [
      Wall(id: 'w1', start: const Point(0, 0), end: const Point(3, 0)),
    ]);

void main() {
  testWidgets('wall reflectance slider records exactly one undo entry',
      (tester) async {
    final c = await _pump(
        tester, _wallScene(), const WallPropertiesPanel(wallIndex: 0));
    await _dragSlider(tester, find.byType(Slider).first);
    expect(_undoLen(c), 1);
  });

  testWidgets('wall delete records undo', (tester) async {
    final c = await _pump(
        tester, _wallScene(), const WallPropertiesPanel(wallIndex: 0));
    await tester.ensureVisible(find.text('Удалить стену'));
    await tester.tap(find.text('Удалить стену'));
    await _settle(tester);
    expect(c.read(sceneControllerProvider).walls, isEmpty);
    expect(_undoLen(c), 1);
  });

  testWidgets('opening type toggle records undo', (tester) async {
    final scene = SceneState(
      walls: _wallScene().walls,
      openings: const [
        Opening(id: 'o1', wallId: 'w1', position: 1.0, width: 1.0),
      ],
    );
    final c = await _pump(
        tester, scene, const OpeningPropertiesPanel(openingIndex: 0));
    await tester.tap(find.text('Окно'));
    await _settle(tester);
    expect(c.read(sceneControllerProvider).openings.single.type,
        OpeningType.window);
    expect(_undoLen(c), 1);
  });

  testWidgets('note text submit records undo', (tester) async {
    final scene = SceneState(notes: [
      Note(
        id: 'n1',
        position: const Point(0, 0),
        text: 'old',
        createdAt: DateTime(2026, 1, 1),
        number: 1,
      ),
    ]);
    final c = await _pump(
        tester, scene, const NotePropertiesPanel(noteIndex: 0));
    await tester.enterText(find.byType(TextField).first, 'new text');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _settle(tester);
    expect(c.read(sceneControllerProvider).notes.single.text, 'new text');
    expect(_undoLen(c), 1);
  });

  testWidgets('fixture rotation slider records exactly one undo entry',
      (tester) async {
    final scene = SceneState(fixtures: const [
      Fixture(
        id: 'f1',
        model: 'M',
        manufacturer: 'T',
        position: Point3D(0, 0, 3),
        photometricData: PhotometricData(
          lumens: 1000,
          beamAngle: 45,
          fieldAngle: 60,
          colorTemperature: 3200,
        ),
      ),
    ]);
    final c = await _pump(
        tester, scene, const FixturePropertiesPanel(fixtureIndex: 0));
    await _dragSlider(tester, find.byType(Slider).first);
    expect(_undoLen(c), 1);
  });

  testWidgets('camera rotation slider records exactly one undo entry',
      (tester) async {
    final scene = SceneState(cameras: const [
      Camera(id: 'c1', position: Point3D(0, 0, 1.5)),
    ]);
    final c = await _pump(
        tester, scene, const CameraPropertiesPanel(cameraIndex: 0));
    await _dragSlider(tester, find.byType(Slider).first);
    expect(_undoLen(c), 1);
  });

  testWidgets('camera shutter slider records exactly one undo entry',
      (tester) async {
    final scene = SceneState(cameras: const [
      Camera(id: 'c1', position: Point3D(0, 0, 1.5)),
    ]);
    final c = await _pump(
        tester, scene, const CameraPropertiesPanel(cameraIndex: 0));
    final sliders = find.byType(Slider);
    expect(sliders, findsNWidgets(2));
    await _dragSlider(tester, sliders.last);
    expect(_undoLen(c), 1);
  });

  testWidgets('actor rotation slider records exactly one undo entry',
      (tester) async {
    final scene = SceneState(actors: const [
      Actor(id: 'a1', position: Point(0, 0)),
    ]);
    final c = await _pump(
        tester, scene, const ActorPropertiesPanel(actorIndex: 0));
    await _dragSlider(tester, find.byType(Slider).first);
    expect(_undoLen(c), 1);
  });
}
