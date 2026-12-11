# Requirements Document: Gaffer's Pad Lighting Editor

## Introduction

Gaffer's Pad - это десктопное Windows-приложение на Flutter для создания схем освещения на съёмочной площадке. Приложение предназначено для осветителей, операторов-постановщиков и художников по свету, позволяя за 5-10 минут создать точный план локации, расставить осветительные приборы и получить готовую световую ведомость.

## Glossary

- **System**: Gaffer's Pad application
- **Canvas**: Рабочая область для создания схем освещения
- **Wall**: Стена с точными размерами (длина, высота, толщина)
- **Opening**: Проём в стене (окно или дверь)
- **Actor**: Объект, представляющий актёра на сцене
- **Camera**: Объект, представляющий камеру с углом обзора
- **Fixture**: Осветительный прибор из библиотеки
- **Scene**: Совокупность всех объектов на холсте (стены, проёмы, актёры, камеры, приборы)
- **Light_Ray**: Визуализация светового луча от прибора
- **Grid**: Сетка для привязки объектов (шаг 10 см)
- **Lighting_Report**: Световая ведомость с перечнем приборов
- **AI_Assistant**: Модуль генерации световых схем по шаблонам
- **Project**: Сохранённый файл проекта в формате JSON
- **Movement_Path**: Траектория движения актёра с точками и таймингом
- **Camera_Path**: Траектория движения камеры с ключевыми кадрами
- **Keyframe**: Ключевой кадр анимации с параметрами объекта и временем
- **Timeline**: Временная шкала для управления анимациями
- **Stand**: Стойка или крепление для осветительного оборудования
- **Snapshot**: Сохранённое состояние сцены в рамках проекта
- **Note**: Текстовая заметка на плане
- **Scene_Entity**: Сцена в проекте, содержащая несколько кадров
- **Shot**: Кадр внутри сцены с конкретными настройками камеры и освещения
- **Lens**: Объектив с характеристиками (фокусное расстояние, диафрагма)
- **Shot_List**: Список всех кадров проекта с техническими параметрами
- **Location**: Сохранённая геометрия локации (стены, проёмы, мебель) для переиспользования
- **Furniture**: Объекты мебели на сцене (столы, стулья, диваны и т.д.)

## Requirements

### Requirement 1: Canvas and Navigation

**User Story:** Как пользователь, я хочу работать с холстом с сеткой, зумом и панорамированием, чтобы удобно создавать схемы любого масштаба.

#### Acceptance Criteria

1. WHEN the application starts, THE System SHALL display a Canvas with a visible Grid (10 cm step)
2. WHEN a user performs a zoom gesture (mouse wheel or pinch), THE System SHALL scale the Canvas between 10% and 500%
3. WHEN a user performs a pan gesture (middle mouse button drag or two-finger drag), THE System SHALL move the Canvas viewport
4. WHEN zooming or panning, THE System SHALL maintain the Grid alignment and scale indicators
5. THE System SHALL display current zoom level and cursor coordinates in meters

### Requirement 2: Wall Editor

**User Story:** Как пользователь, я хочу создавать стены с точными размерами, чтобы построить точный план локации.

#### Acceptance Criteria

1. WHEN a user selects the Wall tool and clicks two points on the Canvas, THE System SHALL create a Wall between those points
2. WHEN creating a Wall, THE System SHALL snap endpoints to the Grid (10 cm precision)
3. WHEN creating a Wall, THE System SHALL constrain angles to 0°, 45°, or 90° relative to the Grid
4. WHEN a Wall is created, THE System SHALL assign default properties: height 2.7m, thickness 0.1m
5. WHEN a user selects a Wall, THE System SHALL display editable properties: start point, end point, length, height, thickness
6. WHEN a user modifies Wall properties, THE System SHALL update the Wall geometry immediately
7. WHEN a user hovers over a Wall endpoint, THE System SHALL highlight snap points for connecting new walls

### Requirement 3: Opening Editor

**User Story:** Как пользователь, я хочу добавлять проёмы (окна и двери) в стены, чтобы отразить реальную геометрию локации.

#### Acceptance Criteria

1. WHEN a user drags an Opening from the library onto a Wall, THE System SHALL place the Opening on that Wall
2. WHEN placing an Opening, THE System SHALL constrain its position to the Wall length
3. WHEN an Opening is created, THE System SHALL assign properties: position along wall, width, height, sill height (for windows), type (window/door)
4. WHEN a user selects an Opening, THE System SHALL display editable properties
5. WHEN an Opening width exceeds the Wall length, THE System SHALL prevent the placement and show an error message
6. THE System SHALL render Openings as gaps in the Wall with appropriate visual representation

### Requirement 4: Background Image Import

**User Story:** Как пользователь, я хочу импортировать фоновое изображение локации, чтобы использовать его как подложку для точного построения плана.

#### Acceptance Criteria

1. WHEN a user selects "Import Background", THE System SHALL open a file dialog accepting JPG and PNG formats
2. WHEN a user selects an image file, THE System SHALL load it onto the Canvas as a background layer
3. WHEN a background image is loaded, THE System SHALL provide controls for scaling (width/height in meters)
4. WHEN a background image is loaded, THE System SHALL provide controls for positioning (x, y offset)
5. WHEN a background image is loaded, THE System SHALL provide controls for opacity (0-100%)
6. THE System SHALL render the background image below all other Scene objects

### Requirement 5: Actor Placement

**User Story:** Как пользователь, я хочу размещать актёров на сцене с указанием направления взгляда и роста, чтобы планировать освещение относительно их позиций.

#### Acceptance Criteria

1. WHEN a user drags an Actor from the library onto the Canvas, THE System SHALL place the Actor at that position
2. WHEN an Actor is placed, THE System SHALL assign default properties: height 1.75m, rotation 0°
3. WHEN a user selects an Actor, THE System SHALL display editable properties: position (x, y), rotation (0-360°), height
4. WHEN a user rotates an Actor, THE System SHALL display a visual indicator of the viewing direction
5. THE System SHALL render the Actor as a human figure icon with directional arrow

### Requirement 6: Camera Placement

**User Story:** Как пользователь, я хочу размещать камеры с указанием угла обзора и фокусного расстояния, чтобы видеть зону кадра.

#### Acceptance Criteria

1. WHEN a user drags a Camera from the library onto the Canvas, THE System SHALL place the Camera at that position
2. WHEN a Camera is placed, THE System SHALL assign default properties: rotation 0°, field of view 45°, focal length 50mm, sensor size Full Frame, aperture f/2.8, ISO 800
3. WHEN a user selects a Camera, THE System SHALL display editable properties: position (x, y, z), rotation, FOV, focal length, sensor size, aperture, ISO, shutter speed
4. WHEN a Camera focal length changes, THE System SHALL recalculate and update the field of view cone
5. WHEN a Camera aperture changes, THE System SHALL display depth of field indicators on the Canvas
6. WHEN a Camera is placed or modified, THE System SHALL render a visual cone representing the field of view
7. THE System SHALL render the Camera as a camera icon with directional indicator and lens specifications label

### Requirement 7: Fixture Library and Placement

**User Story:** Как пользователь, я хочу размещать осветительные приборы из библиотеки на сцене, чтобы создать световую схему.

#### Acceptance Criteria

1. THE System SHALL provide a library of at least 10 lighting Fixtures with photometric data
2. WHEN a user drags a Fixture from the library onto the Canvas, THE System SHALL place the Fixture at that position
3. WHEN a Fixture is placed, THE System SHALL assign default properties: rotation 0°, power 100%, gel color none
4. WHEN a user selects a Fixture, THE System SHALL display editable properties: position (x, y, z), rotation, power (0-100%), gel color
5. WHEN a Fixture is placed or modified, THE System SHALL render Light_Rays showing the beam cone
6. THE System SHALL render each Fixture with an icon representing its type

### Requirement 8: Light Ray Visualization

**User Story:** Как пользователь, я хочу видеть визуализацию световых лучей от приборов, чтобы понимать зоны освещения.

#### Acceptance Criteria

1. WHEN a Fixture is placed on the Scene, THE System SHALL calculate and render Light_Rays based on the Fixture photometric data
2. WHEN a Fixture rotation or position changes, THE System SHALL update the Light_Rays in real-time
3. WHEN a Fixture power level changes, THE System SHALL adjust the Light_Ray opacity accordingly
4. WHEN a Fixture has a gel color assigned, THE System SHALL render Light_Rays with that color tint
5. THE System SHALL render Light_Rays as semi-transparent cones with falloff gradient

### Requirement 9: AI Assistant - Schema Generation

**User Story:** Как пользователь, я хочу использовать ИИ-ассистента для автоматической генерации световых схем, чтобы быстро получить профессиональные варианты освещения.

#### Acceptance Criteria

1. WHEN a user activates the AI_Assistant, THE System SHALL analyze the current Scene geometry (walls, actors, cameras)
2. WHEN the AI_Assistant analyzes the Scene, THE System SHALL generate at least 3 lighting scheme variants based on rule-based templates
3. WHEN generating schemes, THE AI_Assistant SHALL adapt Fixture placement to the Scene geometry and constraints
4. WHEN schemes are generated, THE System SHALL display them as selectable options with preview thumbnails
5. WHEN a user selects a generated scheme, THE System SHALL apply it to the Scene by placing Fixtures
6. WHEN a scheme is applied, THE System SHALL provide an explanation for each Fixture placement decision

### Requirement 10: Lighting Report Export

**User Story:** Как пользователь, я хочу экспортировать световую ведомость, чтобы передать её съёмочной группе.

#### Acceptance Criteria

1. WHEN a user selects "Export Lighting Report", THE System SHALL generate a Lighting_Report containing all Fixtures with their properties
2. WHEN generating a report, THE System SHALL include: Fixture model, position, rotation, power, gel color, quantity
3. WHEN generating a report, THE System SHALL group Fixtures by model and calculate totals
4. WHEN a user selects export format, THE System SHALL support Excel (.xlsx) and PDF formats
5. WHEN exporting to Excel, THE System SHALL create a formatted spreadsheet with headers and data rows
6. WHEN exporting to PDF, THE System SHALL create a formatted document with the Scene plan image and Fixture table

### Requirement 11: Plan Export

**User Story:** Как пользователь, я хочу экспортировать визуальный план сцены, чтобы использовать его в документации.

#### Acceptance Criteria

1. WHEN a user selects "Export Plan", THE System SHALL render the current Scene to an image
2. WHEN exporting a plan, THE System SHALL support PNG and PDF formats
3. WHEN exporting a plan, THE System SHALL include all visible Scene objects: walls, openings, actors, cameras, fixtures, light rays
4. WHEN exporting a plan, THE System SHALL provide options for resolution (DPI) and paper size (for PDF)
5. THE System SHALL render the exported plan with a scale indicator and legend

### Requirement 12: Project Save and Load

**User Story:** Как пользователь, я хочу сохранять и загружать проекты, чтобы продолжать работу позже.

#### Acceptance Criteria

1. WHEN a user selects "Save Project", THE System SHALL serialize the entire Scene to JSON format
2. WHEN serializing, THE System SHALL include all objects with their properties: walls, openings, actors, cameras, fixtures, background image settings
3. WHEN a user selects "Load Project", THE System SHALL open a file dialog accepting .json files
4. WHEN loading a project, THE System SHALL deserialize the JSON and reconstruct the Scene
5. WHEN loading a project with a background image reference, THE System SHALL attempt to load the image from the saved path
6. IF a background image file is not found, THEN THE System SHALL display a warning and allow the user to reselect the image

### Requirement 13: Coordinate System and Units

**User Story:** Как пользователь, я хочу работать с точными размерами в метрах, чтобы создавать реалистичные планы.

#### Acceptance Criteria

1. THE System SHALL use meters as the base unit for all coordinates and dimensions
2. WHEN displaying measurements, THE System SHALL show values in meters with 2 decimal precision (centimeters)
3. WHEN a user inputs dimensions, THE System SHALL accept values in meters
4. THE System SHALL maintain coordinate precision of 0.01m (1 cm) throughout all calculations
5. THE System SHALL use a right-handed coordinate system with origin at Canvas center

### Requirement 14: Keyboard Shortcuts

**User Story:** Как пользователь десктопного приложения, я хочу использовать горячие клавиши, чтобы работать быстрее.

#### Acceptance Criteria

1. THE System SHALL support keyboard shortcuts for common operations: Ctrl+S (save), Ctrl+O (open), Ctrl+Z (undo), Ctrl+Y (redo)
2. THE System SHALL support tool selection shortcuts: W (wall tool), O (opening tool), A (actor tool), C (camera tool), F (fixture tool)
3. THE System SHALL support view shortcuts: + (zoom in), - (zoom out), 0 (reset zoom), Space+Drag (pan)
4. THE System SHALL support object manipulation shortcuts: Delete (remove selected), Ctrl+D (duplicate selected), R (rotate mode)
5. WHEN a user presses a shortcut key, THE System SHALL execute the corresponding action immediately

### Requirement 15: Dark Theme

**User Story:** Как пользователь, я хочу работать в тёмной теме, чтобы снизить нагрузку на глаза при длительной работе.

#### Acceptance Criteria

1. THE System SHALL use a dark color scheme as the default theme
2. WHEN rendering the Canvas, THE System SHALL use a dark background color (#1E1E1E or similar)
3. WHEN rendering UI elements, THE System SHALL use light text on dark backgrounds with sufficient contrast (WCAG AA compliant)
4. WHEN rendering the Grid, THE System SHALL use subtle light lines that are visible but not distracting
5. WHEN rendering Scene objects, THE System SHALL use colors that are visible against the dark background

### Requirement 16: Undo/Redo System

**User Story:** Как пользователь, я хочу отменять и повторять действия, чтобы исправлять ошибки без потери работы.

#### Acceptance Criteria

1. WHEN a user performs a Scene modification action, THE System SHALL add it to the undo history
2. WHEN a user triggers undo (Ctrl+Z), THE System SHALL revert the last action and update the Scene
3. WHEN a user triggers redo (Ctrl+Y), THE System SHALL reapply the last undone action
4. THE System SHALL maintain an undo history of at least 50 actions
5. WHEN a user performs a new action after undo, THE System SHALL clear the redo history

### Requirement 17: Selection and Multi-Selection

**User Story:** Как пользователь, я хочу выбирать один или несколько объектов, чтобы редактировать их свойства или перемещать группой.

#### Acceptance Criteria

1. WHEN a user clicks on a Scene object, THE System SHALL select that object and highlight it
2. WHEN a user Ctrl+clicks on additional objects, THE System SHALL add them to the selection
3. WHEN a user drags a selection rectangle, THE System SHALL select all objects within the rectangle
4. WHEN objects are selected, THE System SHALL display their combined properties in the properties panel
5. WHEN a user drags selected objects, THE System SHALL move all selected objects together maintaining their relative positions

### Requirement 18: Modular Architecture

**User Story:** Как разработчик, я хочу модульную архитектуру с отдельными классами для каждого инструмента, чтобы код был расширяемым и поддерживаемым.

#### Acceptance Criteria

1. THE System SHALL implement each editing tool (Wall, Opening, Actor, Camera, Fixture) as a separate class
2. THE System SHALL use an immutable Scene model where modifications create new state instances
3. THE System SHALL implement a plugin architecture for adding new Fixture types
4. THE System SHALL separate rendering logic from business logic
5. THE System SHALL provide extension points for future TensorFlow Lite integration

### Requirement 19: Photometric Library

**User Story:** Как пользователь, я хочу, чтобы осветительные приборы имели реалистичные фотометрические характеристики, чтобы планировать освещение точно.

#### Acceptance Criteria

1. THE System SHALL maintain a photometric library with data for each Fixture model
2. WHEN storing Fixture data, THE System SHALL include: beam angle, field angle, lumen output, color temperature
3. WHEN rendering Light_Rays, THE System SHALL use the Fixture photometric data to calculate beam geometry
4. THE System SHALL support adding custom Fixture models to the library
5. THE System SHALL store the photometric library in a structured JSON format

### Requirement 20: Scene Blocking for Directors

**User Story:** Как режиссёр, я хочу создавать мизансцены с указанием направлений движения актёров, чтобы планировать блокировку сцены.

#### Acceptance Criteria

1. WHEN a user selects an Actor, THE System SHALL provide a "Add Movement Path" option
2. WHEN creating a movement path, THE System SHALL allow placing waypoint markers on the Canvas
3. WHEN waypoints are placed, THE System SHALL connect them with a visible path line showing Actor movement direction
4. WHEN a user selects a waypoint, THE System SHALL display editable properties: position, timing (seconds from start)
5. THE System SHALL render movement paths with directional arrows and timing labels

### Requirement 21: Camera Animation

**User Story:** Как оператор, я хочу задавать траектории движения камеры, чтобы планировать сложные кадры.

#### Acceptance Criteria

1. WHEN a user selects a Camera, THE System SHALL provide a "Add Camera Path" option
2. WHEN creating a camera path, THE System SHALL allow placing keyframe points (Point A, Point B, etc.)
3. WHEN keyframes are placed, THE System SHALL store position, rotation, FOV, and timing for each keyframe
4. WHEN a user selects a keyframe, THE System SHALL display editable properties: all Camera parameters plus timing
5. THE System SHALL render camera paths with a curved line showing the movement trajectory

### Requirement 22: Fixture Animation

**User Story:** Как осветитель, я хочу задавать изменения положения и параметров световых приборов во времени, чтобы планировать динамическое освещение.

#### Acceptance Criteria

1. WHEN a user selects a Fixture, THE System SHALL provide a "Add Animation" option
2. WHEN creating an animation, THE System SHALL allow placing keyframes with timing
3. WHEN keyframes are placed, THE System SHALL store position, rotation, power, and gel color for each keyframe
4. WHEN a user selects a keyframe, THE System SHALL display editable properties: all Fixture parameters plus timing
5. THE System SHALL interpolate Fixture parameters between keyframes for smooth transitions

### Requirement 23: Animation Timeline

**User Story:** Как пользователь, я хочу видеть временную шкалу всех анимаций, чтобы синхронизировать движения актёров, камер и света.

#### Acceptance Criteria

1. THE System SHALL provide a timeline panel showing all animations in the Scene
2. WHEN the timeline is displayed, THE System SHALL show keyframes for all animated objects on a time axis
3. WHEN a user scrubs the timeline, THE System SHALL update the Scene preview to show object positions at that time
4. WHEN a user clicks on a keyframe in the timeline, THE System SHALL select that keyframe for editing
5. THE System SHALL support playback of animations with play/pause/stop controls
6. WHEN playing an animation, THE System SHALL smoothly interpolate object positions between keyframes at real-time speed

### Requirement 24: Animation Preview

**User Story:** Как пользователь, я хочу просматривать движение всех элементов в кадре от точки A до точки B, чтобы проверить правильность анимации.

#### Acceptance Criteria

1. WHEN a user presses Play on the timeline, THE System SHALL animate all objects with movement paths simultaneously
2. WHEN animating, THE System SHALL move Actors, Cameras, and Fixtures along their defined paths
3. WHEN animating, THE System SHALL update Light_Rays in real-time to show changing lighting
4. WHEN animation is playing, THE System SHALL display a time indicator showing current position in seconds
5. THE System SHALL allow adjusting playback speed (0.25x, 0.5x, 1x, 2x, 4x)
6. WHEN animation reaches the end, THE System SHALL either stop or loop based on user preference

### Requirement 25: Comprehensive Equipment Library

**User Story:** Как пользователь, я хочу иметь доступ к полной библиотеке существующих осветительных приборов и стоек, чтобы планировать с реальным оборудованием.

#### Acceptance Criteria

1. THE System SHALL provide a library of at least 100 professional lighting Fixtures from major manufacturers (ARRI, Kino Flo, Aputure, etc.)
2. THE System SHALL provide a library of lighting stands and rigging equipment (C-stands, combo stands, boom arms, etc.)
3. WHEN a user searches the library, THE System SHALL filter equipment by name, manufacturer, or type
4. WHEN a user selects equipment, THE System SHALL display specifications: dimensions, weight, power consumption, beam characteristics
5. THE System SHALL allow users to add custom equipment to the library with manual specification entry

### Requirement 26: Stand and Rigging Placement

**User Story:** Как осветитель, я хочу размещать стойки и крепления на плане, чтобы планировать физическое размещение оборудования.

#### Acceptance Criteria

1. WHEN a user drags a stand from the library onto the Canvas, THE System SHALL place it at that position
2. WHEN a stand is placed, THE System SHALL display its footprint and height
3. WHEN a Fixture is placed, THE System SHALL allow attaching it to a stand
4. WHEN a Fixture is attached to a stand, THE System SHALL constrain the Fixture height to the stand's maximum height
5. THE System SHALL render stands with realistic dimensions and visual representation

### Requirement 27: Direct Printing

**User Story:** Как пользователь, я хочу печатать схемы напрямую из приложения, чтобы быстро получить бумажные копии для съёмочной группы.

#### Acceptance Criteria

1. WHEN a user selects "Print", THE System SHALL open the system print dialog
2. WHEN printing, THE System SHALL render the Scene plan to fit the selected paper size
3. WHEN printing, THE System SHALL include a legend with all Fixture types and symbols used
4. WHEN printing, THE System SHALL include a scale indicator and project metadata (title, date, author)
5. THE System SHALL support standard paper sizes: A4, A3, Letter, Tabloid
6. WHEN printing the Lighting_Report, THE System SHALL format it as a multi-page table with headers on each page

### Requirement 28: Equipment List with Stands

**User Story:** Как пользователь, я хочу, чтобы световая ведомость включала все оборудование включая стойки, чтобы получить полный список для заказа.

#### Acceptance Criteria

1. WHEN generating a Lighting_Report, THE System SHALL include all Fixtures, stands, and rigging equipment
2. WHEN listing equipment, THE System SHALL group items by category: fixtures, stands, rigging, cables, accessories
3. WHEN listing equipment, THE System SHALL calculate total quantities for each item
4. WHEN listing equipment, THE System SHALL include weight and power consumption totals
5. THE System SHALL allow users to add custom notes to the equipment list

### Requirement 29: Scene Snapshots

**User Story:** Как режиссёр, я хочу сохранять снимки разных мизансцен в одном проекте, чтобы планировать несколько сцен в одной локации.

#### Acceptance Criteria

1. THE System SHALL allow creating multiple scene snapshots within a single Project
2. WHEN a user creates a snapshot, THE System SHALL save the current state of all objects and animations
3. WHEN a user switches between snapshots, THE System SHALL restore the saved state
4. WHEN a user names a snapshot, THE System SHALL display the name in the snapshot list
5. THE System SHALL allow duplicating snapshots as a starting point for variations

### Requirement 30: Location Library

**User Story:** Как пользователь, я хочу сохранять созданные локации в библиотеку, чтобы переиспользовать их в разных кадрах и проектах.

#### Acceptance Criteria

1. THE System SHALL provide a Location library for storing reusable location layouts
2. WHEN a user selects "Save as Location", THE System SHALL save the current walls, openings, and furniture to the library
3. WHEN saving a location, THE System SHALL allow entering a name and description
4. WHEN a user creates a new Shot, THE System SHALL allow selecting a location from the library
5. WHEN a location is applied to a Shot, THE System SHALL load only the walls, openings, and furniture (excluding Fixtures, Actors, Cameras)
6. THE System SHALL allow editing furniture positions in a Shot without affecting the library location

### Requirement 31: Quick Shot Creation from Location

**User Story:** Как пользователь, я хочу быстро создавать новые кадры на основе существующей локации, чтобы не тратить время на повторное построение стен.

#### Acceptance Criteria

1. WHEN a user creates a new Shot, THE System SHALL provide an option "Use Location"
2. WHEN "Use Location" is selected, THE System SHALL display the location library
3. WHEN a location is selected, THE System SHALL create a new empty Shot with only the location geometry (walls, openings, furniture)
4. WHEN a new Shot is created from a location, THE System SHALL NOT include Fixtures, Actors, Cameras, or Lights from previous shots
5. THE System SHALL allow the user to immediately start placing new Fixtures and Actors in the fresh Shot

### Requirement 32: Furniture as Part of Location

**User Story:** Как пользователь, я хочу, чтобы мебель была частью локации, но с возможностью перемещения в конкретном кадре.

#### Acceptance Criteria

1. THE System SHALL provide a furniture library with common items (tables, chairs, sofas, beds, etc.)
2. WHEN a user adds furniture to a location, THE System SHALL save it as part of the location definition
3. WHEN a location is applied to a Shot, THE System SHALL include all furniture in their saved positions
4. WHEN a user moves furniture in a Shot, THE System SHALL update only that Shot without affecting the library location
5. THE System SHALL visually distinguish furniture from other objects (different color or icon)

### Requirement 33: One-Click Shot Switching

**User Story:** Как пользователь, я хочу переключаться между кадрами в один клик, чтобы быстро работать над разными сетапами.

#### Acceptance Criteria

1. THE System SHALL provide a Shot navigation panel with all Shots in the current Scene
2. WHEN a user clicks on a Shot in the navigation panel, THE System SHALL save the current Shot state and load the selected Shot
3. WHEN switching Shots, THE System SHALL preserve all unsaved changes in the current Shot
4. WHEN switching Shots, THE System SHALL load the complete state: location, furniture, Fixtures, Actors, Cameras, animations
5. THE System SHALL display a visual indicator showing which Shot is currently active

### Requirement 34: Collaboration Notes

**User Story:** Как член съёмочной группы, я хочу добавлять текстовые заметки на план, чтобы коммуницировать идеи и инструкции.

#### Acceptance Criteria

1. WHEN a user selects "Add Note", THE System SHALL place a note marker on the Canvas
2. WHEN a note is created, THE System SHALL allow entering text content
3. WHEN a note is placed, THE System SHALL display it as a numbered marker with a popup on hover
4. WHEN exporting or printing, THE System SHALL include all notes with their text
5. THE System SHALL allow assigning notes to specific team members (director, gaffer, grip, etc.)

### Requirement 35: Project Structure - Scenes and Shots

**User Story:** Как оператор, я хочу организовывать проект по сценам и кадрам, чтобы удобно вести проектность и планировать съёмку.

#### Acceptance Criteria

1. THE System SHALL allow organizing a Project into hierarchical structure: Project → Scenes → Shots
2. WHEN a user creates a Scene, THE System SHALL assign it a name and number
3. WHEN a user creates a Shot within a Scene, THE System SHALL assign it a shot number and allow entering shot description
4. WHEN a user selects a Shot, THE System SHALL load the corresponding Canvas state with all objects and animations
5. THE System SHALL display a project tree navigator showing all Scenes and Shots
6. WHEN a user switches between Shots, THE System SHALL save the current state and load the selected Shot state

### Requirement 36: Shot Properties and Metadata

**User Story:** Как оператор, я хочу задавать детальные параметры для каждого кадра, чтобы вести полную техническую документацию.

#### Acceptance Criteria

1. WHEN a user selects a Shot, THE System SHALL display editable metadata: shot number, description, duration, camera settings, lighting notes
2. WHEN editing Shot metadata, THE System SHALL allow specifying: shot type (wide/medium/close-up), camera movement type, lighting setup name
3. WHEN a Shot has a Camera assigned, THE System SHALL link the Camera settings to the Shot metadata
4. WHEN exporting a Shot list, THE System SHALL generate a document with all Shots and their metadata
5. THE System SHALL allow adding custom fields to Shot metadata

### Requirement 37: Lens Library

**User Story:** Как оператор, я хочу выбирать объективы из библиотеки с реальными характеристиками, чтобы точно планировать кадры.

#### Acceptance Criteria

1. THE System SHALL provide a library of professional cinema lenses with specifications (focal length, aperture range, minimum focus distance)
2. WHEN a user assigns a lens to a Camera, THE System SHALL apply the lens characteristics to FOV calculations
3. WHEN a lens is selected, THE System SHALL display its specifications: focal length, maximum aperture, lens type (prime/zoom)
4. THE System SHALL include common lens sets: Canon CN-E, Zeiss CP.3, Cooke S4, Sigma Cine, etc.
5. THE System SHALL allow users to add custom lenses to the library

### Requirement 38: Shot List Export

**User Story:** Как оператор, я хочу экспортировать список кадров с техническими параметрами, чтобы передать его съёмочной группе.

#### Acceptance Criteria

1. WHEN a user selects "Export Shot List", THE System SHALL generate a document with all Shots in the Project
2. WHEN generating a shot list, THE System SHALL include: scene number, shot number, description, camera settings, lens, lighting setup, duration
3. WHEN exporting, THE System SHALL support Excel and PDF formats
4. WHEN exporting to PDF, THE System SHALL include thumbnail images of each Shot
5. THE System SHALL allow filtering the shot list by Scene or by camera

### Requirement 34: Performance Requirements

**User Story:** Как пользователь, я хочу, чтобы приложение работало плавно даже со сложными сценами, чтобы не терять время на ожидание.

#### Acceptance Criteria

1. WHEN rendering a Scene with up to 100 objects, THE System SHALL maintain at least 30 FPS during pan and zoom operations
2. WHEN calculating Light_Rays for up to 50 Fixtures, THE System SHALL complete rendering within 100ms
3. WHEN saving a Project, THE System SHALL complete serialization within 1 second for scenes up to 200 objects
4. WHEN loading a Project, THE System SHALL complete deserialization and rendering within 2 seconds for scenes up to 200 objects
5. THE System SHALL use efficient rendering techniques to minimize CPU/GPU usage during idle state
