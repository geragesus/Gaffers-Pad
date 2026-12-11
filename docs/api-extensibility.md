# Gaffer's Pad — API Documentation for Extensibility

## Architecture Overview

Gaffer's Pad is built with Flutter for Windows using Riverpod for state management
and an immutable data model. The core extension points are:

1. **Tool System** — add new canvas editing tools
2. **Fixture Library** — add custom fixture types via JSON or IES
3. **Export System** — add new export formats
4. **PhotometricEngine** — extend light calculation models
5. **Scene Objects** — extend the data model with new object types

---

## 1. Adding a New Editing Tool

All tools implement the `Tool` abstract class:

```dart
// lib/services/tools/tool.dart
abstract class Tool {
  String get name;
  IconData get icon;

  void onPointerDown(PointerDownEvent event, ToolContext context);
  void onPointerMove(PointerMoveEvent event, ToolContext context);
  void onPointerUp(PointerUpEvent event, ToolContext context);
}
```

### ToolContext

Provides access to scene state and coordinate conversion:

```dart
class ToolContext {
  final SceneState scene;
  final void Function(SceneState) updateScene;
  final Size canvasSize;
  final Offset Function(Offset) screenToWorld;
  final Offset Function(Offset) worldToScreen;
}
```

### Example: Simple Point Marker Tool

```dart
class PointMarkerTool implements Tool {
  const PointMarkerTool();

  @override
  String get name => 'Marker';

  @override
  IconData get icon => Icons.place_outlined;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext ctx) {
    final worldPos = ctx.screenToWorld(event.localPosition);
    // Add a note at the clicked position
    final note = Note(
      id: const Uuid().v4(),
      position: Point(worldPos.dx, worldPos.dy),
      text: 'New marker',
      number: ctx.scene.nextNoteNumber,
    );
    ctx.updateScene(ctx.scene.addNote(note));
  }

  @override
  void onPointerMove(PointerMoveEvent event, ToolContext ctx) {}

  @override
  void onPointerUp(PointerUpEvent event, ToolContext ctx) {}
}
```

---

## 2. Adding Custom Fixtures

### Via JSON (recommended)

Add entries to `assets/fixtures/fixtures.json`:

```json
{
  "fixtures": [
    {
      "id": "custom-led-100",
      "manufacturer": "My Brand",
      "model": "CustomLED 100W",
      "type": "led",
      "wattage": 100,
      "photometricData": {
        "lumens": 8000,
        "beamAngle": 30.0,
        "fieldAngle": 40.0,
        "colorTemperature": 5600,
        "cri": 95.0
      }
    }
  ]
}
```

### Via IES File Import

Use the built-in IES parser:

```dart
final parser = IesParser();
final iesData = await parser.parse('/path/to/fixture.ies');

// Convert to PhotometricData
final photometricData = iesData.toPhotometricData();

// Create a Fixture model
final fixture = Fixture(
  id: const Uuid().v4(),
  model: 'Custom IES Fixture',
  manufacturer: 'My Brand',
  position: const Point3D(0, 0, 3),
  power: 1.0,
  photometricData: photometricData,
);
```

### Registering Custom Fixtures in the Library

Use `LibraryManager` to add custom fixtures at runtime:

```dart
// Access via Riverpod
ref.read(libraryManagerProvider).addCustomFixture(fixture);
```

---

## 3. Adding a New Export Format

Create a class that reads `SceneState` and writes to a file:

```dart
class MyCustomExporter {
  /// Export the scene to a custom format.
  Future<void> export(SceneState scene, String outputPath) async {
    final buffer = StringBuffer();

    // Write header
    buffer.writeln('# My Custom Format v1.0');
    buffer.writeln('# Generated: ${DateTime.now()}');

    // Write walls
    buffer.writeln('[WALLS]');
    for (final wall in scene.walls) {
      buffer.writeln(
        '${wall.id},${wall.start.x},${wall.start.y},'
        '${wall.end.x},${wall.end.y},${wall.height}',
      );
    }

    // Write fixtures
    buffer.writeln('[FIXTURES]');
    for (final fixture in scene.fixtures) {
      buffer.writeln(
        '${fixture.id},${fixture.model},'
        '${fixture.position.x},${fixture.position.y},${fixture.position.z},'
        '${fixture.rotation},${fixture.power}',
      );
    }

    await File(outputPath).writeAsString(buffer.toString());
  }
}
```

Register as a Riverpod provider:

```dart
final myCustomExporterProvider = Provider<MyCustomExporter>(
  (ref) => MyCustomExporter(),
);
```

---

## 4. Extending the Photometric Engine

The `PhotometricEngine` uses pure functions for all calculations. You can subclass
or compose it:

```dart
class ExtendedPhotometricEngine extends PhotometricEngine {
  const ExtendedPhotometricEngine();

  /// Override to add spectral analysis support.
  @override
  IlluminanceResult calculateIlluminance({
    required Point targetPoint,
    required List<Fixture> fixtures,
    required List<Wall> walls,
    List<Flag> flags = const [],
    double targetHeight = 1.0,
  }) {
    // Get base result
    final base = super.calculateIlluminance(
      targetPoint: targetPoint,
      fixtures: fixtures,
      walls: walls,
      flags: flags,
      targetHeight: targetHeight,
    );

    // Apply your custom corrections here
    final correctedLux = _applySpectralCorrection(base.totalLux, fixtures);

    return IlluminanceResult(
      totalLux: correctedLux,
      contributions: base.contributions,
    );
  }

  double _applySpectralCorrection(double lux, List<Fixture> fixtures) {
    // Custom spectral correction logic
    return lux;
  }
}
```

---

## 5. Data Models

All scene objects are immutable. Use `copyWith` for updates:

```dart
// SceneState — top-level container
final SceneState scene = SceneState.empty();

// Add a wall
final wall = Wall(
  id: 'wall-1',
  start: const Point(0, 0),
  end: const Point(5, 0),
  height: 2.7,
  thickness: 0.1,
);
final updated = scene.addWall(wall);

// Serialize to JSON
final json = updated.toJson();

// Deserialize from JSON
final restored = SceneState.fromJson(json);
```

### Key Model Types

| Type | Location | Description |
|------|----------|-------------|
| `SceneState` | `lib/models/scene_state.dart` | Container for all scene objects |
| `Wall` | `lib/models/scene_objects/wall.dart` | Wall with endpoints and material |
| `Opening` | `lib/models/scene_objects/opening.dart` | Door or window in a wall |
| `Fixture` | `lib/models/scene_objects/fixture.dart` | Lighting fixture with photometric data |
| `Actor` | `lib/models/scene_objects/actor.dart` | Human figure on scene |
| `Camera` | `lib/models/scene_objects/camera.dart` | Camera with FOV and DoF |
| `Stand` | `lib/models/scene_objects/stand.dart` | Lighting stand/rigging |
| `Flag` | `lib/models/scene_objects/flag.dart` | Flag, net, or silk diffuser |
| `Gel` | `lib/models/scene_objects/gel.dart` | Color gel with transmission data |
| `Floor` | `lib/models/project/floor.dart` | Building floor for multi-floor plans |
| `PhotometricData` | `lib/models/scene_objects/photometric_data.dart` | Lumens, angles, color temp |
| `AnimationTrack` | `lib/models/animation/keyframe.dart` | Keyframe animation track |

---

## 6. State Management (Riverpod)

Key providers:

```dart
// Current scene state
final sceneControllerProvider = StateNotifierProvider<SceneController, SceneState>(...);

// Canvas viewport (zoom, pan)
final canvasControllerProvider = StateNotifierProvider<CanvasController, CanvasViewport>(...);

// Selection state
final selectionControllerProvider = StateNotifierProvider<SelectionController, SelectionState>(...);

// Undo/Redo history
final undoManagerProvider = StateNotifierProvider<UndoManager, UndoState>(...);

// Project save/load service
final projectServiceProvider = Provider<ProjectService>(...);

// Photometric calculator results
final illuminanceResultProvider = StateProvider<IlluminanceResult?>(...);
```

### Recording Undo Actions

Always record the previous state before modifying the scene:

```dart
// Record before modification
ref.read(undoManagerProvider.notifier).recordAction(
  ref.read(sceneControllerProvider),
);

// Apply modification
ref.read(sceneControllerProvider.notifier).update(
  (scene) => scene.addWall(newWall),
);
```

---

## 7. Project File Format

Projects are saved as `.gpd` files (JSON). Structure:

```json
{
  "version": "1.1",
  "savedAt": "2025-01-15T10:30:00.000Z",
  "scene": {
    "walls": [...],
    "openings": [...],
    "actors": [...],
    "cameras": [...],
    "fixtures": [...],
    "stands": [...],
    "furniture": [...],
    "flags": [...],
    "notes": [...],
    "floors": [...],
    "backgroundImagePath": null,
    "backgroundImageScale": 1.0,
    "backgroundImageOpacity": 1.0
  },
  "projectStructure": {
    "scenes": [...],
    "currentSceneId": "scene-1",
    "currentShotId": "shot-1"
  },
  "schedule": {...},
  "bundles": [...]
}
```

---

## 8. Testing Extensions

Use the existing test infrastructure in `test/`:

```dart
// Unit test example
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/models/geometry/point.dart';

void main() {
  test('Custom fixture renders correctly', () {
    const wall = Wall(
      id: 'test',
      start: Point(0, 0),
      end: Point(5, 0),
    );
    expect(wall.length, closeTo(5.0, 1e-9));
  });
}
```

Property-based tests follow the pattern in `test/property/`:

```dart
// Property test example
test('Custom calculation always returns non-negative result', () {
  for (var i = 0; i < 100; i++) {
    final result = myCalculation(randomInput());
    expect(result, greaterThanOrEqualTo(0));
  }
});
```
