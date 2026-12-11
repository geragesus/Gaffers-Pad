# Design Document: Gaffer's Pad Lighting Editor

## Overview

Gaffer's Pad is a professional desktop application for film and television lighting design, built with Flutter for Windows. The application enables gaffers, cinematographers, and directors to create accurate lighting plans, manage equipment, and generate production documentation in minutes rather than hours.

The system follows a modular architecture with immutable state management, separating concerns between UI rendering, business logic, and data persistence. The design emphasizes real-time performance for interactive canvas operations while maintaining physical accuracy in lighting calculations.

## Architecture

### High-Level Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                      Presentation Layer                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ Canvas View  │  │ Timeline View│  │ Library View │      │
│  └──────────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────────┘
                            │
┌─────────────────────────────────────────────────────────────┐
│                     Application Layer                        │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ State Mgmt   │  │ Tool System  │  │ Export System│      │
│  │ (Riverpod)   │  │              │  │              │      │
│  └──────────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────────┘
                            │
┌─────────────────────────────────────────────────────────────┐
│                       Domain Layer                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ Scene Model  │  │ Photometric  │  │ Animation    │      │
│  │              │  │ Engine       │  │ Engine       │      │
│  └──────────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────────┘
                            │
┌─────────────────────────────────────────────────────────────┐
│                    Infrastructure Layer                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐      │
│  │ File I/O     │  │ Cloud Sync   │  │ Rendering    │      │
│  │ (JSON/IES)   │  │ (Firebase)   │  │ (Canvas)     │      │
│  └──────────────┘  └──────────────┘  └──────────────┘      │
└─────────────────────────────────────────────────────────────┘
```

### State Management Strategy

The application uses Riverpod for state management with an immutable data model:

- **Project State**: Top-level container for all project data
- **Scene State**: Current canvas state with all objects
- **UI State**: View settings, tool selection, selections
- **Library State**: Equipment and location libraries
- **Schedule State**: Production schedule and rental lists

All state modifications create new immutable instances, enabling:
- Undo/redo through state history
- Conflict-free cloud synchronization
- Predictable state updates
- Easy testing

### Tool System Architecture

Each editing tool (Wall, Fixture, Camera, etc.) implements a common `Tool` interface:

```dart
abstract class Tool {
  void onPointerDown(PointerDownEvent event, SceneState scene);
  void onPointerMove(PointerMoveEvent event, SceneState scene);
  void onPointerUp(PointerUpEvent event, SceneState scene);
  void onKeyPress(KeyEvent event, SceneState scene);
  Widget buildPropertiesPanel(SceneObject object);
}
```

This enables:
- Hot-swapping tools without UI changes
- Consistent interaction patterns
- Easy addition of new tools
- Testable tool logic

## Components and Interfaces

### Core Components

#### 1. Canvas Renderer

Responsible for rendering the 2D scene using Flutter's CustomPainter.

**Responsibilities:**
- Render grid with zoom-appropriate density
- Render all scene objects (walls, fixtures, actors, cameras)
- Render light rays with gradients and shadows
- Handle pan and zoom transformations
- Render selection highlights and measurement overlays

**Key Methods:**
```dart
class SceneCanvasPainter extends CustomPainter {
  void paint(Canvas canvas, Size size);
  void paintGrid(Canvas canvas, Size size, double zoom);
  void paintWalls(Canvas canvas, List<Wall> walls);
  void paintLightRays(Canvas canvas, List<Fixture> fixtures);
  void paintShadows(Canvas canvas, List<Wall> walls, List<Fixture> fixtures);
}
```

#### 2. Photometric Engine

Calculates physically accurate lighting based on fixture photometric data.

**Responsibilities:**
- Parse IES files for intensity distribution
- Calculate illuminance at any point using inverse square law
- Account for beam angle, field angle, and cosine law
- Calculate additive light mixing from multiple fixtures
- Generate shadow maps from wall occlusion

**Key Methods:**
```dart
class PhotometricEngine {
  double calculateIlluminance(Point point, List<Fixture> fixtures, List<Wall> walls);
  double calculateFixtureContribution(Point point, Fixture fixture);
  bool isPointInShadow(Point point, Fixture fixture, List<Wall> walls);
  Color mixLightColors(List<LightContribution> contributions);
  double lumensTolux(double lumens, double distance, double beamAngle);
}
```

#### 3. Scene Model

Immutable data structure representing the complete scene state.

**Structure:**
```dart
@immutable
class SceneState {
  final List<Wall> walls;
  final List<Opening> openings;
  final List<Actor> actors;
  final List<Camera> cameras;
  final List<Fixture> fixtures;
  final List<Stand> stands;
  final List<Furniture> furniture;
  final List<Flag> flags;
  final List<Note> notes;
  final BackgroundImage? backgroundImage;
  final Map<String, Animation> animations;
  
  SceneState copyWith({...});
}
```

#### 4. Animation Engine

Manages keyframe-based animations for objects.

**Responsibilities:**
- Store keyframes for position, rotation, and properties
- Interpolate between keyframes (linear, ease-in-out, bezier)
- Update scene state at given time point
- Export animation to video frames

**Key Methods:**
```dart
class AnimationEngine {
  void addKeyframe(String objectId, double time, ObjectState state);
  SceneState getSceneAtTime(double time);
  void interpolate(Keyframe from, Keyframe to, double t);
  List<Frame> renderAnimation(double duration, double fps);
}
```

#### 5. Export System

Handles all export formats: images, PDFs, Excel, video, ICS, patch files.

**Responsibilities:**
- Render scene to PNG/SVG/PDF
- Generate lighting reports in Excel/PDF
- Generate shot lists with thumbnails
- Export DMX patch for lighting consoles
- Export production schedule to calendar
- Render animation to MP4

**Key Methods:**
```dart
class ExportSystem {
  Future<void> exportPlanImage(SceneState scene, ImageFormat format);
  Future<void> exportLightingReport(SceneState scene, ReportFormat format);
  Future<void> exportDMXPatch(List<Fixture> fixtures, ConsoleType type);
  Future<void> exportAnimation(Animation animation, VideoFormat format);
  Future<void> exportCalendar(ProductionSchedule schedule);
}
```

#### 6. Library Manager

Manages equipment libraries, locations, and user presets.

**Responsibilities:**
- Load and save fixture/stand/lens libraries
- Parse IES files for custom fixtures
- Manage location templates
- Manage equipment bundles (presets)
- Search and filter library items

**Key Methods:**
```dart
class LibraryManager {
  List<Fixture> searchFixtures(String query, {FixtureType? type});
  Future<Fixture> importIESFile(File iesFile);
  void saveBundle(String name, List<SceneObject> objects);
  Location saveLocation(String name, SceneState scene);
  List<Location> searchLocations(List<String> tags);
}
```

#### 7. Cloud Sync Manager

Handles real-time synchronization with Firebase.

**Responsibilities:**
- Upload project changes to Firestore
- Listen for remote changes
- Resolve conflicts (last-write-wins)
- Manage user presence
- Handle offline mode

**Key Methods:**
```dart
class CloudSyncManager {
  Future<void> syncProject(Project project);
  Stream<ProjectUpdate> listenToChanges(String projectId);
  Future<void> resolveConflict(ProjectUpdate local, ProjectUpdate remote);
  void setUserPresence(String projectId, bool active);
}
```

#### 8. Production Schedule Manager

Manages shooting days, equipment tracking, and rental lists.

**Responsibilities:**
- Organize scenes/shots by shooting days
- Calculate equipment requirements across days
- Detect equipment conflicts
- Generate rental lists with quantities and durations
- Calculate rental costs

**Key Methods:**
```dart
class ProductionScheduleManager {
  void addShootingDay(DateTime date, List<Shot> shots);
  RentalList generateRentalList(DateRange range, EquipmentCategory category);
  List<EquipmentConflict> detectConflicts(ProductionSchedule schedule);
  double calculateRentalCost(RentalList list, Map<String, double> rates);
}
```

## Data Models

### Core Object Models

#### Wall
```dart
@immutable
class Wall {
  final String id;
  final Point start;
  final Point end;
  final double height;        // meters
  final double thickness;     // meters
  final double reflectance;   // 0.0 - 1.0
  final Color color;
}
```

#### Opening
```dart
@immutable
class Opening {
  final String id;
  final String wallId;
  final double position;      // meters along wall
  final double width;         // meters
  final double height;        // meters
  final double sillHeight;    // meters (for windows)
  final OpeningType type;     // window, door
}
```

#### Fixture
```dart
@immutable
class Fixture {
  final String id;
  final String model;
  final Point3D position;     // x, y, z in meters
  final double rotation;      // degrees
  final double tilt;          // degrees (for moving lights)
  final double power;         // 0.0 - 1.0
  final String? gelId;
  final PhotometricData photometricData;
  final DMXAddress? dmxAddress;
  final String? standId;      // attached stand
}
```

#### PhotometricData
```dart
@immutable
class PhotometricData {
  final double lumens;
  final double beamAngle;     // degrees
  final double fieldAngle;    // degrees
  final int colorTemperature; // Kelvin
  final double cri;           // 0-100
  final IESData? iesData;     // optional intensity distribution
}
```

#### Camera
```dart
@immutable
class Camera {
  final String id;
  final Point3D position;
  final double rotation;
  final double focalLength;   // mm
  final double aperture;      // f-stop
  final int iso;
  final double shutterAngle;  // degrees
  final SensorSize sensorSize;
  final String? lensId;
}
```

#### Stand
```dart
@immutable
class Stand {
  final String id;
  final String type;          // c-stand, combo, baby, junior, etc.
  final Point position;
  final double currentHeight; // meters
  final double maxHeight;     // meters
  final double minHeight;     // meters
  final Dimensions footprint;
}
```

#### Flag
```dart
@immutable
class Flag {
  final String id;
  final FlagType type;        // solid, single, double, net
  final Point position;
  final double rotation;
  final Dimensions size;      // e.g., 4x4 feet
  final double density;       // 0.0 - 1.0 (for nets)
}
```

#### Gel
```dart
@immutable
class Gel {
  final String id;
  final String manufacturer;  // Lee, Rosco
  final String productCode;   // e.g., "106", "3202"
  final String name;
  final Color color;
  final CIECoordinates cieColor;
  final double transmission;  // 0.0 - 1.0
  final int colorTempShift;   // Kelvin
}
```

#### Animation
```dart
@immutable
class Animation {
  final String objectId;
  final List<Keyframe> keyframes;
  final InterpolationType interpolation;
}

@immutable
class Keyframe {
  final double time;          // seconds
  final ObjectState state;    // position, rotation, properties
}
```

#### Shot
```dart
@immutable
class Shot {
  final String id;
  final String sceneId;
  final String number;
  final String description;
  final double duration;      // seconds
  final ShotType type;        // wide, medium, close-up
  final SceneState sceneState;
  final Map<String, dynamic> metadata;
}
```

#### ProductionSchedule
```dart
@immutable
class ProductionSchedule {
  final List<ShootingDay> days;
  final Map<String, EquipmentAvailability> availability;
}

@immutable
class ShootingDay {
  final DateTime date;
  final String location;
  final List<String> shotIds;
  final double estimatedDuration; // hours
}
```

#### RentalList
```dart
@immutable
class RentalList {
  final EquipmentCategory category; // lighting, camera
  final List<RentalItem> items;
  final int prepDays;
  final int shootDays;
  final int wrapDays;
  final double totalCost;
}

@immutable
class RentalItem {
  final String equipmentId;
  final String name;
  final int quantity;
  final int rentalDays;
  final double? dailyRate;
}
```

### File Formats

#### Project JSON Structure
```json
{
  "version": "1.0",
  "metadata": {
    "title": "Project Name",
    "author": "User Name",
    "created": "2024-01-15T10:30:00Z",
    "modified": "2024-01-16T14:20:00Z"
  },
  "scenes": [...],
  "shots": [...],
  "schedule": {...},
  "libraries": {
    "customFixtures": [...],
    "locations": [...],
    "bundles": [...]
  }
}
```

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system—essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*


### Property 1: Zoom Level Clamping

*For any* zoom operation (in or out), the resulting zoom level should be constrained to the range [10%, 500%].

**Validates: Requirements 1.2**

### Property 2: Pan Viewport Update

*For any* pan gesture with delta (dx, dy), the viewport offset should change by exactly (dx, dy).

**Validates: Requirements 1.3**

### Property 3: Grid Alignment Invariant

*For any* zoom or pan operation, the grid alignment should be preserved (grid lines remain at 10cm intervals in world space).

**Validates: Requirements 1.4**

### Property 4: Wall Creation from Points

*For any* two valid points on the canvas, creating a wall should produce a wall object connecting those points.

**Validates: Requirements 2.1**

### Property 5: Coordinate Precision Invariant

*For any* coordinate value in the system (wall endpoints, object positions), the value should have at most 2 decimal places (1cm precision).

**Validates: Requirements 2.2, 13.4**

### Property 6: Wall Angle Constraint

*For any* wall created or modified, its angle relative to the grid should be 0°, 45°, or 90° (within 0.1° tolerance).

**Validates: Requirements 2.3**

### Property 7: Wall Property Update

*For any* wall property modification (length, height, thickness), the wall geometry should immediately reflect the new values.

**Validates: Requirements 2.6**

### Property 8: Opening Position Constraint

*For any* opening placed on a wall, its position should be within the range [0, wall.length].

**Validates: Requirements 3.2**

### Property 9: Opening Width Validation

*For any* opening with width exceeding its wall's length, the placement operation should be rejected with an error.

**Validates: Requirements 3.5**

### Property 10: Background Image Layering

*For any* scene with a background image, the image should be rendered below all other scene objects (walls, fixtures, actors, cameras).

**Validates: Requirements 4.6**

### Property 11: Illuminance Calculation Correctness

*For any* point in the scene and any fixture, the illuminance contribution from that fixture should follow the inverse square law: I = (lumens × cos(θ)) / (4π × distance²), where θ is the angle of incidence.

**Validates: Requirements 8.6, 8.9, 19.5, 19.6**

### Property 12: Shadow Occlusion

*For any* point, fixture, and wall, if the wall intersects the line segment from fixture to point, the point should be in shadow from that fixture (illuminance contribution = 0).

**Validates: Requirements 8.7**

### Property 13: Additive Light Mixing

*For any* point illuminated by multiple fixtures, the total illuminance should equal the sum of individual fixture contributions (accounting for shadows).

**Validates: Requirements 8.8, 40.2**

### Property 14: Project Serialization Round-Trip

*For any* valid scene state, serializing to JSON then deserializing should produce an equivalent scene state (all objects and properties preserved).

**Validates: Requirements 12.1, 12.4**

### Property 15: Scene Completeness in Serialization

*For any* scene with objects (walls, openings, actors, cameras, fixtures, stands, furniture), the serialized JSON should contain entries for all objects.

**Validates: Requirements 12.2**

### Property 16: Measurement Display Precision

*For any* measurement value displayed in the UI, it should be formatted with exactly 2 decimal places (centimeter precision).

**Validates: Requirements 13.2**

### Property 17: Undo/Redo Round-Trip Identity

*For any* scene modification, performing undo then redo should restore the scene to its post-modification state.

**Validates: Requirements 16.2, 16.3**

### Property 18: Undo History Growth

*For any* scene modification operation, the undo history size should increase by exactly 1.

**Validates: Requirements 16.1**

### Property 19: Redo History Clear on New Action

*For any* state where redo history is non-empty, performing a new modification should clear the redo history.

**Validates: Requirements 16.5**

### Property 20: Photometric Library Serialization Round-Trip

*For any* photometric library with fixture data, serializing to JSON then deserializing should preserve all fixture specifications (lumens, beam angle, field angle, color temperature, CRI).

**Validates: Requirements 19.8**

### Property 21: Animation Interpolation Bounds

*For any* two keyframes at times t1 and t2, the interpolated position at time t (where t1 < t < t2) should lie on the line segment between the keyframe positions.

**Validates: Requirements 23.6**

### Property 22: Animation Synchronization

*For any* set of animated objects, when playing animation at time t, all objects should be at their interpolated positions for time t simultaneously.

**Validates: Requirements 24.1, 24.2**

### Property 23: Stand Height Constraint Propagation

*For any* fixture attached to a stand, when the stand height is modified, the fixture's z-coordinate should equal the new stand height.

**Validates: Requirements 26.10**

### Property 24: Location Template Filtering

*For any* location applied to a new shot, the resulting scene should contain only walls, openings, and furniture from the location (no fixtures, actors, or cameras).

**Validates: Requirements 30.4**

### Property 25: Lux to F-Stop Conversion

*For any* illuminance value in lux, ISO, and shutter angle, the calculated f-stop should follow the formula: f-stop = sqrt((lux × ISO × shutter_angle) / (2.5 × 360)).

**Validates: Requirements 40.3, 40.4**

### Property 26: Depth of Field Calculation

*For any* camera with focal length f, aperture N, focus distance s, and sensor size, the depth of field should be calculated using the standard DoF formula: DoF = (2 × N × CoC × s²) / (f² - N × CoC × s), where CoC is the circle of confusion for the sensor.

**Validates: Requirements 41.1, 41.2**

### Property 27: Flag Light Blocking

*For any* solid flag intersecting a light ray path, the light intensity beyond the flag should be 0 (complete shadow).

**Validates: Requirements 42.4**

### Property 28: Net Light Reduction

*For any* net with density d intersecting a light ray path, the light intensity should be reduced by factor (1 - d).

**Validates: Requirements 42.5**

### Property 29: Gel Transmission Effect

*For any* fixture with gel having transmission t, the output light intensity should be multiplied by t, and the color should be shifted according to the gel's color.

**Validates: Requirements 43.2, 43.3**

### Property 30: DMX Address Conflict Detection

*For any* two fixtures in the same DMX universe, if their address ranges overlap (fixture1.address to fixture1.address + fixture1.channels overlaps with fixture2's range), a conflict should be detected.

**Validates: Requirements 45.4**

### Property 31: DMX Universe Boundary

*For any* fixture with DMX address and channel count, the end address (start_address + channel_count - 1) should not exceed 512 (universe boundary).

**Validates: Requirements 45.3**

### Property 32: Phase Power Summation

*For any* set of fixtures assigned to a phase, the total power consumption for that phase should equal the sum of individual fixture power consumptions at their current power levels.

**Validates: Requirements 46.2**

### Property 33: Phase Limit Warning

*For any* phase with a configured limit, when the total power exceeds the limit, a warning should be generated.

**Validates: Requirements 46.3**

### Property 34: DWG/DXF Wall Extraction

*For any* valid DWG/DXF file containing line or polyline entities, importing should create wall objects corresponding to those entities.

**Validates: Requirements 52.4**

### Property 35: Floor Object Filtering

*For any* scene with multiple floors, when a floor is selected, only objects with floor_id matching the selected floor should be visible.

**Validates: Requirements 55.4**

### Property 36: Reflected Light Calculation

*For any* surface with reflectance coefficient r, the reflected light contribution should be proportional to r × incident_light.

**Validates: Requirements 57.4**

### Property 37: Distance Measurement Accuracy

*For any* two points P1(x1, y1) and P2(x2, y2), the measured distance should equal sqrt((x2-x1)² + (y2-y1)²) within 0.01m tolerance.

**Validates: Requirements 58.2**

### Property 38: Angle Measurement Accuracy

*For any* two points P1 and P2, the measured angle should equal atan2(y2-y1, x2-x1) converted to degrees, within 0.1° tolerance.

**Validates: Requirements 58.2**

### Property 39: Rental List Equipment Uniqueness

*For any* production schedule, the generated rental list should contain each unique equipment item exactly once, with quantity reflecting maximum simultaneous usage.

**Validates: Requirements 62.2, 62.3**

### Property 40: Rental Duration Calculation

*For any* equipment used across multiple shooting days, the rental duration should equal (last_day - first_day + 1) + prep_days + wrap_days.

**Validates: Requirements 62.4**

### Property 41: IES Data Extraction

*For any* valid IES file, parsing should extract beam angle, field angle, and lumen output matching the values specified in the file header.

**Validates: Requirements 67.2**

### Property 42: Inrush Current Multiplication

*For any* fixture with inrush multiplier m and working power p, the peak power should equal p × m.

**Validates: Requirements 70.2, 70.3**

### Property 43: Equipment Conflict Detection

*For any* two shots scheduled on the same day using the same equipment item, a conflict should be detected and flagged.

**Validates: Requirements 71.2, 71.3**

### Property 44: Tile Coverage Completeness

*For any* plan exported with tiled printing, the union of all tiles should cover the entire plan area with specified overlap margins.

**Validates: Requirements 76.3**

## Error Handling

### Input Validation

**Invalid Coordinates:**
- Coordinates outside reasonable bounds (e.g., > 1000m) should be rejected
- Non-numeric input should be rejected with clear error message
- Negative dimensions (height, width, length) should be rejected

**Invalid File Formats:**
- Unsupported image formats should show error dialog
- Malformed JSON project files should show detailed parse error
- Invalid IES files should show validation errors with line numbers

**Invalid Equipment Configuration:**
- Fixture attached to non-existent stand should be rejected
- Opening wider than wall should be rejected
- DMX address > 512 should be rejected

### Resource Errors

**File System:**
- Missing background image files should show warning with option to reselect
- Insufficient disk space for export should show error before operation
- File permission errors should show clear message

**Memory:**
- Large scenes (>1000 objects) should show performance warning
- Out of memory during export should gracefully fail with error message

**Network:**
- Cloud sync failures should retry with exponential backoff
- Offline mode should queue changes for later sync
- Conflict resolution should preserve both versions for user review

### Calculation Errors

**Photometric:**
- Division by zero in illuminance calculation (distance = 0) should return maximum safe value
- Invalid beam angles (< 0° or > 180°) should be clamped to valid range
- Missing photometric data should use default values with warning

**Animation:**
- Keyframes with identical timestamps should use last-write-wins
- Interpolation beyond keyframe range should hold first/last value
- Invalid interpolation types should fall back to linear

## Testing Strategy

### Dual Testing Approach

The application requires both unit testing and property-based testing for comprehensive coverage:

**Unit Tests:**
- Specific examples demonstrating correct behavior
- Edge cases (empty scenes, single objects, boundary values)
- Error conditions (invalid input, missing data, conflicts)
- Integration points between components
- UI interactions and state updates

**Property-Based Tests:**
- Universal properties across all inputs (see Correctness Properties section)
- Comprehensive input coverage through randomization
- Invariant verification (grid alignment, coordinate precision, layering)
- Mathematical correctness (photometric calculations, DoF, measurements)
- Round-trip properties (serialization, undo/redo)

### Property Test Configuration

All property-based tests must:
- Run minimum 100 iterations per test (due to randomization)
- Reference the design document property number
- Use tag format: **Feature: gaffers-pad-lighting-editor, Property {number}: {property_text}**
- Generate realistic test data (coordinates in reasonable ranges, valid object configurations)

### Testing Framework

**Dart/Flutter Testing:**
- Use `flutter_test` for unit tests
- Use `test` package with custom generators for property-based tests
- Use `mockito` for mocking dependencies
- Use `golden_toolkit` for visual regression tests

**Property Test Generators:**

```dart
// Example generator for random points
Arbitrary<Point> pointGen() => Arbitrary.generate((random) {
  final x = random.nextDouble() * 100; // 0-100m range
  final y = random.nextDouble() * 100;
  return Point(x, y);
});

// Example generator for random fixtures
Arbitrary<Fixture> fixtureGen() => Arbitrary.generate((random) {
  return Fixture(
    id: uuid.v4(),
    model: randomFixtureModel(random),
    position: randomPoint3D(random),
    rotation: random.nextDouble() * 360,
    power: random.nextDouble(),
    photometricData: randomPhotometricData(random),
  );
});
```

### Test Organization

```
test/
├── unit/
│   ├── models/
│   │   ├── wall_test.dart
│   │   ├── fixture_test.dart
│   │   └── scene_state_test.dart
│   ├── tools/
│   │   ├── wall_tool_test.dart
│   │   └── fixture_tool_test.dart
│   ├── engines/
│   │   ├── photometric_engine_test.dart
│   │   └── animation_engine_test.dart
│   └── export/
│       ├── pdf_export_test.dart
│       └── dmx_export_test.dart
├── property/
│   ├── photometric_properties_test.dart
│   ├── serialization_properties_test.dart
│   ├── animation_properties_test.dart
│   └── validation_properties_test.dart
├── integration/
│   ├── canvas_interaction_test.dart
│   ├── project_workflow_test.dart
│   └── export_workflow_test.dart
└── golden/
    ├── canvas_rendering_test.dart
    └── ui_components_test.dart
```

### Critical Test Scenarios

**Photometric Accuracy:**
- Verify inverse square law with known fixture at known distance
- Verify shadow calculation with simple wall geometry
- Verify additive mixing with multiple fixtures
- Verify gel transmission effects

**Serialization Integrity:**
- Round-trip test with complex scenes (50+ objects)
- Verify all object types preserved
- Verify nested relationships (fixtures on stands, openings in walls)
- Verify animation keyframes preserved

**DMX and Power:**
- Verify conflict detection with overlapping addresses
- Verify universe boundary enforcement
- Verify phase power summation with multiple fixtures
- Verify inrush current calculation

**Animation:**
- Verify interpolation between keyframes
- Verify synchronization of multiple animated objects
- Verify timeline scrubbing accuracy

**Production Schedule:**
- Verify rental list generation with complex schedule
- Verify equipment conflict detection
- Verify quantity calculation with simultaneous usage

### Performance Testing

**Benchmarks:**
- Canvas rendering with 100 objects: < 16ms per frame (60 FPS)
- Photometric calculation for 50 fixtures: < 100ms
- Project serialization (200 objects): < 1 second
- Project deserialization (200 objects): < 2 seconds

**Load Testing:**
- Test with maximum expected scene complexity (200 objects)
- Test with maximum animation duration (10 minutes)
- Test with maximum production schedule (30 shooting days)

### Continuous Integration

- Run all unit tests on every commit
- Run property tests on pull requests
- Run integration tests nightly
- Run performance benchmarks weekly
- Generate coverage reports (target: >80% line coverage)
