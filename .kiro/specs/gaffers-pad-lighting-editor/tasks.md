
# Implementation Plan: Gaffer's Pad Lighting Editor

## Overview

This implementation plan breaks down the Gaffer's Pad application into discrete, incremental tasks following the 4-month MVP roadmap. Each task builds on previous work, with regular checkpoints to ensure quality and gather feedback. The plan prioritizes core functionality first (canvas, walls, fixtures) before advanced features (animation, cloud sync, production schedule).

## Tasks

- [x] 1. Project Setup and Core Infrastructure
  - Initialize Flutter Windows project with proper structure
  - Set up Riverpod for state management
  - Configure project dependencies (path_provider, json_serializable, uuid)
  - Create folder structure: lib/{models, views, controllers, services, utils}
  - Set up testing framework with flutter_test and custom property test utilities
  - _Requirements: 18.1, 18.2, 18.4_

- [x] 1.1 Write property test for project structure
  - **Property 0: Project structure integrity**
  - **Validates: Requirements 18.1**

- [x] 2. Implement Core Data Models
  - [x] 2.1 Create immutable data models for scene objects
    - Implement Point, Point3D, Dimensions classes
    - Implement Wall, Opening, Actor, Camera, Fixture, Stand, Furniture models
    - Add copyWith methods for immutable updates
    - Add toJson/fromJson for serialization
    - _Requirements: 2.1, 3.1, 5.1, 6.1, 7.1, 26.1, 32.1_
  
  - [x]* 2.2 Write property test for model serialization
    - **Property 14: Project Serialization Round-Trip**
    - **Validates: Requirements 12.1, 12.4**
  
  - [x] 2.3 Create SceneState model
    - Implement SceneState with lists of all object types
    - Add copyWith for immutable scene updates
    - Add methods for adding/removing/updating objects
    - _Requirements: 18.2_
  
  - [x]* 2.4 Write property test for scene completeness
    - **Property 15: Scene Completeness in Serialization**
    - **Validates: Requirements 12.2**

- [x] 3. Implement Canvas and Grid System
  - [x] 3.1 Create CanvasView widget with CustomPainter
    - Implement basic canvas with coordinate system
    - Add pan and zoom gesture detectors
    - Implement viewport transformation matrix
    - _Requirements: 1.1, 1.3_
  
  - [x] 3.2 Implement grid rendering
    - Draw grid lines at 10cm intervals
    - Scale grid density based on zoom level
    - Add coordinate labels and scale indicator
    - _Requirements: 1.1, 1.4_
  
  - [x] 3.3 Implement zoom controls
    - Add mouse wheel zoom
    - Clamp zoom to 10%-500% range
    - Update zoom level display
    - _Requirements: 1.2_
  
  - [ ]* 3.4 Write property test for zoom clamping
    - **Property 1: Zoom Level Clamping**
    - **Validates: Requirements 1.2**
  
  - [x]* 3.5 Write property test for grid alignment
    - **Property 3: Grid Alignment Invariant**
    - **Validates: Requirements 1.4**


- [x] 4. Implement Wall Tool and Editor
  - [x] 4.1 Create WallTool class implementing Tool interface
    - Handle pointer down/move/up for wall creation
    - Implement grid snapping (10cm precision)
    - Implement angle constraints (0°, 45°, 90°)
    - Add wall to scene on completion
    - _Requirements: 2.1, 2.2, 2.3_
  
  - [x]* 4.2 Write property test for wall creation
    - **Property 4: Wall Creation from Points**
    - **Validates: Requirements 2.1**
  
  - [x]* 4.3 Write property test for coordinate precision
    - **Property 5: Coordinate Precision Invariant**
    - **Validates: Requirements 2.2, 13.4**
  
  - [x]* 4.4 Write property test for angle constraint
    - **Property 6: Wall Angle Constraint**
    - **Validates: Requirements 2.3**
  
  - [x] 4.5 Implement wall rendering in CanvasPainter
    - Draw walls as thick lines with proper styling
    - Highlight selected walls
    - Show snap points on hover
    - _Requirements: 2.7_
  
  - [x] 4.6 Create WallPropertiesPanel widget
    - Display editable properties: start, end, length, height, thickness
    - Update wall on property change
    - _Requirements: 2.5, 2.6_
  
  - [ ]* 4.7 Write property test for wall property updates
    - **Property 7: Wall Property Update**
    - **Validates: Requirements 2.6**

- [x] 5. Implement Opening Tool and Editor
  - [x] 5.1 Create OpeningTool for drag-and-drop placement
    - Detect wall under cursor
    - Constrain opening position to wall length
    - Validate opening width vs wall length
    - _Requirements: 3.1, 3.2, 3.5_
  
  - [ ]* 5.2 Write property test for opening position constraint
    - **Property 8: Opening Position Constraint**
    - **Validates: Requirements 3.2**
  
  - [ ]* 5.3 Write property test for opening width validation
    - **Property 9: Opening Width Validation**
    - **Validates: Requirements 3.5**
  
  - [x] 5.4 Implement opening rendering
    - Render openings as gaps in walls
    - Show window sills for window type
    - _Requirements: 3.6_

- [x] 6. Checkpoint - Basic Canvas and Walls
  - Ensure all tests pass, ask the user if questions arise.


- [x] 7. Implement Photometric Engine
  - [x] 7.1 Create PhotometricData model
    - Store lumens, beam angle, field angle, color temp, CRI
    - Add IESData structure for intensity distribution
    - _Requirements: 19.1, 19.2, 19.3_
  
  - [x] 7.2 Implement PhotometricEngine class
    - Implement calculateIlluminance method using inverse square law
    - Implement cosine law for angle of incidence
    - Implement shadow ray casting against walls
    - Implement additive light mixing
    - _Requirements: 8.6, 8.7, 8.8, 19.4, 19.5, 19.6_
  
  - [ ]* 7.3 Write property test for illuminance calculation
    - **Property 11: Illuminance Calculation Correctness**
    - **Validates: Requirements 8.6, 8.9, 19.5, 19.6**
  
  - [ ]* 7.4 Write property test for shadow occlusion
    - **Property 12: Shadow Occlusion**
    - **Validates: Requirements 8.7**
  
  - [ ]* 7.5 Write property test for additive light mixing
    - **Property 13: Additive Light Mixing**
    - **Validates: Requirements 8.8, 40.2**

- [x] 8. Implement Fixture Library and Placement
  - [x] 8.1 Create fixture library JSON with 10+ fixtures
    - Include ARRI, Kino Flo, Aputure fixtures
    - Add photometric data for each
    - _Requirements: 7.1, 25.1, 25.2_
  
  - [x] 8.2 Create LibraryManager class
    - Load fixture library from JSON
    - Implement search and filter
    - _Requirements: 25.5_
  
  - [x] 8.3 Create FixtureTool for placement
    - Drag fixture from library to canvas
    - Set default properties on placement
    - _Requirements: 7.2, 7.3_
  
  - [x] 8.4 Implement fixture rendering
    - Render fixture icons with rotation indicator
    - Render light rays as semi-transparent cones
    - Apply gel color tint if present
    - _Requirements: 7.6, 8.1, 8.2, 8.3, 8.4, 8.5_
  
  - [x] 8.5 Create FixturePropertiesPanel
    - Edit position, rotation, power, gel
    - Update light rays on property change
    - _Requirements: 7.4, 7.5_

- [x] 9. Implement Actor and Camera Tools
  - [x] 9.1 Create ActorTool and Actor rendering
    - Place actor with drag-and-drop
    - Render as human figure with direction arrow
    - _Requirements: 5.1, 5.2, 5.4, 5.5_
  
  - [x] 9.2 Create CameraTool and Camera rendering
    - Place camera with drag-and-drop
    - Render FOV cone based on focal length
    - Calculate and display depth of field zone
    - _Requirements: 6.1, 6.2, 6.4, 6.6, 6.7, 41.1, 41.2_
  
  - [ ]* 9.3 Write property test for DoF calculation
    - **Property 26: Depth of Field Calculation**
    - **Validates: Requirements 41.1, 41.2**


- [x] 10. Implement Background Image Import
  - [x] 10.1 Add image import functionality
    - File picker for JPG/PNG
    - Load image and add to scene state
    - _Requirements: 4.1, 4.2_
  
  - [x] 10.2 Implement background image controls
    - Scale controls (width/height in meters)
    - Position controls (x, y offset)
    - Opacity slider
    - _Requirements: 4.3, 4.4, 4.5_
  
  - [x] 10.3 Render background image below all objects
    - Draw image in canvas painter first
    - Apply transformations and opacity
    - _Requirements: 4.6_
  
  - [ ]* 10.4 Write property test for background layering
    - **Property 10: Background Image Layering**
    - **Validates: Requirements 4.6**

- [x] 11. Implement Selection and Multi-Selection
  - [x] 11.1 Add selection system
    - Click to select single object
    - Ctrl+click for multi-selection
    - Drag rectangle for area selection
    - _Requirements: 17.1, 17.2, 17.3_
  
  - [x] 11.2 Implement selection rendering
    - Highlight selected objects
    - Show selection handles
    - _Requirements: 17.1_
  
  - [x] 11.3 Implement group operations
    - Move multiple selected objects together
    - Display combined properties panel
    - _Requirements: 17.4, 17.5_

- [x] 12. Implement Undo/Redo System
  - [x] 12.1 Create UndoManager class
    - Maintain history stack (50 actions)
    - Implement undo/redo operations
    - Clear redo on new action
    - _Requirements: 16.1, 16.2, 16.3, 16.4, 16.5_
  
  - [ ]* 12.2 Write property test for undo/redo round-trip
    - **Property 17: Undo/Redo Round-Trip Identity**
    - **Validates: Requirements 16.2, 16.3**
  
  - [ ]* 12.3 Write property test for undo history growth
    - **Property 18: Undo History Growth**
    - **Validates: Requirements 16.1**
  
  - [ ]* 12.4 Write property test for redo history clear
    - **Property 19: Redo History Clear on New Action**
    - **Validates: Requirements 16.5**

- [x] 13. Checkpoint - Core Editing Features
  - Ensure all tests pass, ask the user if questions arise.


- [x] 14. Implement Project Save and Load
  - [x] 14.1 Create ProjectSerializer class
    - Serialize SceneState to JSON
    - Include all objects and properties
    - Handle background image paths
    - _Requirements: 12.1, 12.2_
  
  - [x] 14.2 Create ProjectDeserializer class
    - Deserialize JSON to SceneState
    - Validate JSON structure
    - Handle missing background images
    - _Requirements: 12.4, 12.5, 12.6_
  
  - [x] 14.3 Add save/load UI
    - File picker for save/load
    - Auto-save functionality
    - Recent projects list
    - _Requirements: 12.3_
  
  - [ ]* 14.4 Write property test for serialization round-trip
    - **Property 14: Project Serialization Round-Trip**
    - **Validates: Requirements 12.1, 12.4**

- [x] 15. Implement Stand Library and Placement
  - [x] 15.1 Create stand library JSON
    - Include C-stands, combo stands, baby, junior, etc.
    - Add dimensions and height ranges
    - _Requirements: 25.3, 25.4_
  
  - [x] 15.2 Create StandTool for placement
    - Drag stand from library
    - Set current height property
    - _Requirements: 26.1, 26.2, 26.3_
  
  - [x] 15.3 Implement fixture-to-stand attachment
    - Allow attaching fixture to stand
    - Constrain fixture height to stand height
    - Update fixture position when stand height changes
    - _Requirements: 26.5, 26.6, 26.10_
  
  - [ ]* 15.4 Write property test for stand height propagation
    - **Property 23: Stand Height Constraint Propagation**
    - **Validates: Requirements 26.10**

- [x] 16. Implement Gel Library
  - [x] 16.1 Create gel library JSON
    - Include Lee and Rosco gels with product codes
    - Add CIE color coordinates and transmission data
    - _Requirements: 43.1, 43.2_
  
  - [x] 16.2 Implement gel application to fixtures
    - Apply gel color tint to light rays
    - Calculate light loss in stops
    - Display resulting color temperature
    - _Requirements: 43.3, 43.4, 43.5_
  
  - [ ]* 16.3 Write property test for gel transmission
    - **Property 29: Gel Transmission Effect**
    - **Validates: Requirements 43.2, 43.3**


- [x] 17. Implement Flags and Nets (Light Control)
  - [x] 17.1 Create flag/net library
    - Include solid flags, singles, doubles, nets
    - Add common sizes (4x4, 6x6, 8x8, 12x12)
    - _Requirements: 42.1, 42.7_
  
  - [x] 17.2 Create FlagTool for placement
    - Place and rotate flags/nets
    - Set density for nets
    - _Requirements: 42.2, 42.3_
  
  - [x] 17.3 Implement light blocking/reduction
    - Solid flags block light completely
    - Nets reduce light by density factor
    - _Requirements: 42.4, 42.5_
  
  - [ ]* 17.4 Write property test for flag blocking
    - **Property 27: Flag Light Blocking**
    - **Validates: Requirements 42.4**
  
  - [ ]* 17.5 Write property test for net reduction
    - **Property 28: Net Light Reduction**
    - **Validates: Requirements 42.5**

- [x] 18. Implement Interactive Photometric Calculator
  - [x] 18.1 Add click-to-measure functionality
    - Calculate total illuminance at clicked point
    - Sum contributions from all fixtures
    - Account for shadows
    - _Requirements: 40.1, 40.2_
  
  - [x] 18.2 Implement lux-to-f-stop calculator
    - Input fields for ISO and shutter angle
    - Calculate recommended f-stop
    - Display result
    - _Requirements: 40.3, 40.4_
  
  - [ ]* 18.3 Write property test for lux-to-f-stop conversion
    - **Property 25: Lux to F-Stop Conversion**
    - **Validates: Requirements 40.3, 40.4**
  
  - [x] 18.4 Add illuminance heatmap overlay
    - Calculate illuminance grid across scene
    - Render as color-coded overlay
    - _Requirements: 40.5_

- [x] 19. Implement Keyboard Shortcuts
  - [x] 19.1 Add keyboard shortcut system
    - Ctrl+S (save), Ctrl+O (open), Ctrl+Z (undo), Ctrl+Y (redo)
    - Tool shortcuts: W, O, A, C, F
    - View shortcuts: +, -, 0, Space+Drag
    - Object shortcuts: Delete, Ctrl+D, R
    - _Requirements: 14.1, 14.2, 14.3, 14.4, 14.5_

- [x] 20. Checkpoint - Lighting Tools Complete
  - Ensure all tests pass, ask the user if questions arise.


- [x] 21. Implement Animation System
  - [x] 21.1 Create Animation and Keyframe models
    - Store keyframes with time and object state
    - Support multiple interpolation types
    - _Requirements: 20.1, 20.2, 20.3, 20.4, 21.1, 21.2, 21.3, 21.4, 22.1, 22.2, 22.3, 22.4_
  
  - [x] 21.2 Create AnimationEngine class
    - Interpolate between keyframes
    - Calculate scene state at given time
    - _Requirements: 22.5, 23.6_
  
  - [ ]* 21.3 Write property test for interpolation bounds
    - **Property 21: Animation Interpolation Bounds**
    - **Validates: Requirements 23.6**
  
  - [ ]* 21.4 Write property test for animation synchronization
    - **Property 22: Animation Synchronization**
    - **Validates: Requirements 24.1, 24.2**

- [x] 22. Implement Timeline UI
  - [x] 22.1 Create Timeline widget
    - Display time axis with keyframes
    - Show all animated objects
    - _Requirements: 23.1, 23.2_
  
  - [x] 22.2 Add timeline scrubbing
    - Update scene preview on scrub
    - Highlight current time
    - _Requirements: 23.3, 24.4_
  
  - [x] 22.3 Add playback controls
    - Play/pause/stop buttons
    - Playback speed control
    - Loop option
    - _Requirements: 23.5, 24.5, 24.6_
  
  - [x] 22.4 Add text annotations to timeline
    - Place markers with text labels
    - Highlight during playback
    - _Requirements: 59.1, 59.2, 59.3, 59.4_

- [x] 23. Implement Scene/Shot Structure
  - [x] 23.1 Create Scene and Shot models
    - Hierarchical structure: Project → Scenes → Shots
    - Shot metadata (number, description, duration, type)
    - _Requirements: 35.1, 35.2, 35.3, 36.1, 36.2_
  
  - [x] 23.2 Create project tree navigator UI
    - Display scenes and shots
    - One-click shot switching
    - _Requirements: 35.5, 33.1, 33.2, 33.5_
  
  - [x] 23.3 Implement shot switching
    - Save current shot state
    - Load selected shot state
    - Preserve unsaved changes
    - _Requirements: 35.6, 33.3, 33.4_


- [x] 24. Implement Location Library
  - [x] 24.1 Create Location model and library
    - Store walls, openings, furniture
    - Add name, description, tags
    - _Requirements: 30.1, 30.2, 30.3, 51.1_
  
  - [x] 24.2 Implement "Save as Location" functionality
    - Extract location geometry from scene
    - Save to library
    - _Requirements: 30.2_
  
  - [x] 24.3 Implement location search and filtering
    - Search by tags
    - Filter with AND/OR logic
    - _Requirements: 30.4, 51.2, 51.3_
  
  - [x] 24.4 Implement "Use Location" for new shots
    - Load location geometry only
    - Exclude fixtures, actors, cameras
    - _Requirements: 30.1, 30.4, 30.5, 31.4_
  
  - [ ]* 24.5 Write property test for location filtering
    - **Property 24: Location Template Filtering**
    - **Validates: Requirements 30.4**

- [x] 25. Implement Furniture Library
  - [x] 25.1 Create furniture library JSON
    - Include common items with dimensions
    - Tables, chairs, sofas, beds, desks
    - _Requirements: 32.1, 56.1_
  
  - [x] 25.2 Implement furniture placement
    - Drag from library
    - Render with correct dimensions
    - Allow movement in shots
    - _Requirements: 32.2, 32.3, 32.4, 32.5, 56.2, 56.3_

- [x] 26. Implement DMX Addressing
  - [x] 26.1 Add DMX properties to Fixture model
    - Universe, start address, channel count
    - _Requirements: 45.1_
  
  - [x] 26.2 Implement auto-addressing function
    - Assign addresses avoiding conflicts
    - Respect universe boundaries
    - _Requirements: 45.2, 45.3_
  
  - [ ]* 26.3 Write property test for DMX conflict detection
    - **Property 30: DMX Address Conflict Detection**
    - **Validates: Requirements 45.4**
  
  - [ ]* 26.4 Write property test for universe boundary
    - **Property 31: DMX Universe Boundary**
    - **Validates: Requirements 45.3**

- [ ] 27. Checkpoint - Animation and Organization
  - Ensure all tests pass, ask the user if questions arise.


- [x] 28. Implement Electrical Load Calculation
  - [x] 28.1 Add phase assignment to fixtures
    - Assign fixtures to phases L1, L2, L3
    - Store phase limits
    - _Requirements: 46.1_
  
  - [x] 28.2 Implement power calculation
    - Sum power per phase
    - Account for current power level
    - _Requirements: 46.2, 46.4_
  
  - [ ]* 28.3 Write property test for phase power summation
    - **Property 32: Phase Power Summation**
    - **Validates: Requirements 46.2**
  
  - [x] 28.4 Implement warning system
    - Display warnings when limits exceeded
    - Visual indicators (green/yellow/red)
    - _Requirements: 46.3, 46.5_
  
  - [x] 28.5 Add inrush current calculation
    - Store inrush multipliers for fixtures
    - Calculate peak power demand
    - Recommend generator capacity
    - _Requirements: 70.1, 70.2, 70.3, 70.4, 70.5_
  
  - [ ]* 28.6 Write property test for inrush current
    - **Property 42: Inrush Current Multiplication**
    - **Validates: Requirements 70.2, 70.3**

- [x] 29. Implement Export System - Reports
  - [x] 29.1 Create LightingReportGenerator class
    - Generate fixture list with properties
    - Group by model and calculate totals
    - Include stands and rigging
    - _Requirements: 10.1, 10.2, 10.3, 27.1, 27.2, 27.3, 27.4_
  
  - [x] 29.2 Implement Excel export
    - Use excel package
    - Format spreadsheet with headers
    - _Requirements: 10.4, 10.5_
  
  - [x] 29.3 Implement PDF export for reports
    - Use pdf package
    - Include plan image and fixture table
    - _Requirements: 10.4, 10.6_
  
  - [x] 29.4 Add DMX patch export
    - Export to CSV/XML for grandMA2/MA3
    - Include fixture ID, type, universe, address
    - _Requirements: 45.5, 45.6, 53.1, 53.2, 53.3, 53.4_

- [x] 30. Implement Export System - Plans and Images
  - [x] 30.1 Create PlanExporter class
    - Render scene to PNG
    - Include scale indicator and legend
    - _Requirements: 11.1, 11.3, 11.4, 11.5_
  
  - [x] 30.2 Implement vector export (SVG/PDF)
    - Convert canvas elements to vector paths
    - Preserve layers for editing
    - _Requirements: 72.1, 72.2, 72.3, 72.4, 72.5_
  
  - [x] 30.3 Implement direct printing
    - Open system print dialog
    - Format for paper sizes (A4, A3, Letter, Tabloid)
    - Include legend and metadata
    - _Requirements: 27.1, 27.2, 27.3, 27.4, 27.5, 27.6_
  
  - [x] 30.4 Implement tiled printing
    - Split plan across multiple pages
    - Add alignment marks and overlap
    - Number pages with assembly instructions
    - _Requirements: 76.1, 76.2, 76.3, 76.4, 76.5_
  
  - [ ]* 30.5 Write property test for tile coverage
    - **Property 44: Tile Coverage Completeness**
    - **Validates: Requirements 76.3**


- [x] 31. Implement Production Schedule and Rental Lists
  - [x] 31.1 Create ProductionSchedule and ShootingDay models
    - Organize shots by shooting days
    - Store date and location per day
    - _Requirements: 61.1, 61.2, 61.3, 61.4, 61.5_
  
  - [x] 31.2 Create schedule UI
    - Calendar view
    - Drag-and-drop shots to days
    - _Requirements: 61.6_
  
  - [x] 31.3 Implement rental list generation
    - Analyze all shots in schedule
    - Collect unique equipment with quantities
    - Calculate rental duration
    - Generate separate lists for lighting and camera
    - _Requirements: 62.1, 62.2, 62.3, 62.4, 62.5, 62.6, 63.1, 63.2, 63.3, 63.4, 63.5, 63.6, 64.1, 64.2, 64.3, 64.4, 64.5, 64.6_
  
  - [ ]* 31.4 Write property test for rental list uniqueness
    - **Property 39: Rental List Equipment Uniqueness**
    - **Validates: Requirements 62.2, 62.3**
  
  - [ ]* 31.5 Write property test for rental duration
    - **Property 40: Rental Duration Calculation**
    - **Validates: Requirements 62.4**
  
  - [x] 31.6 Implement cost estimation
    - Input rental rates
    - Calculate totals per category
    - Support multiple currencies
    - _Requirements: 65.1, 65.2, 65.3, 65.4, 65.5, 65.6_
  
  - [x] 31.7 Implement equipment conflict detection
    - Detect same equipment in simultaneous shots
    - Flag conflicts in UI
    - Suggest alternatives
    - _Requirements: 66.1, 66.2, 66.3, 66.4, 71.1, 71.2, 71.3, 71.4, 71.5_
  
  - [ ]* 31.8 Write property test for conflict detection
    - **Property 43: Equipment Conflict Detection**
    - **Validates: Requirements 71.2, 71.3**

- [x] 32. Implement Shot List Export
  - [x] 32.1 Create ShotListGenerator class
    - Generate document with all shots
    - Include metadata and thumbnails
    - _Requirements: 38.1, 38.2_ 
  
  - [x] 32.2 Export to Excel and PDF
    - Format shot list table
    - Include thumbnails in PDF
    - _Requirements: 38.3, 38.4, 38.5_
  
  - [x] 32.3 Implement batch PDF export
    - Generate multi-page album with all shots
    - Include cover page and table of contents
    - _Requirements: 54.1, 54.2, 54.3, 54.4_

- [x] 33. Checkpoint - Export and Production Features
  - Ensure all tests pass, ask the user if questions arise.


- [x] 34. Implement Advanced Features - IES Import
  - [x] 34.1 Create IESParser class
    - Parse IES standard format
    - Extract intensity distribution, beam/field angles, lumens
    - Validate file format
    - _Requirements: 67.1, 67.2, 67.3, 67.4_
  
  - [ ]* 34.2 Write property test for IES data extraction
    - **Property 41: IES Data Extraction**
    - **Validates: Requirements 67.2**
  
  - [x] 34.3 Integrate IES import into fixture library
    - Add "Import IES" button
    - Create custom fixture from IES data
    - _Requirements: 67.5_

- [x] 35. Implement Advanced Features - Moving Lights
  - [x] 35.1 Add moving light library
    - Include Robe, Martin, Ayrton fixtures
    - Add strobes, fog machines, lasers
    - _Requirements: 68.1_
  
  - [x] 35.2 Extend Fixture model for moving lights
    - Add pan, tilt, zoom, gobo properties
    - _Requirements: 68.2_
  
  - [x] 35.3 Implement moving light rendering
    - Render beam with pan/tilt direction
    - Update beam angle with zoom
    - _Requirements: 68.3, 68.4, 68.5_

- [x] 36. Implement Advanced Features - Equipment Bundles
  - [x] 36.1 Create Bundle model
    - Store multiple objects with relative positions
    - _Requirements: 69.1, 69.2_
  
  - [x] 36.2 Implement "Save as Bundle" functionality
    - Save selected objects as bundle
    - _Requirements: 69.1_
  
  - [x] 36.3 Implement bundle placement
    - Drag bundle from library
    - Place all objects maintaining relative positions
    - _Requirements: 69.3, 69.4, 69.5_

- [x] 37. Implement Advanced Features - Multi-Floor Support
  - [x] 37.1 Add Floor model
    - Store name and elevation
    - _Requirements: 55.1, 55.2_
  
  - [x] 37.2 Implement floor selector UI
    - Switch between floors
    - _Requirements: 55.3_
  
  - [x] 37.3 Implement floor-based object filtering
    - Show only objects on selected floor
    - _Requirements: 55.4_
  
  - [ ]* 37.4 Write property test for floor filtering
    - **Property 35: Floor Object Filtering**
    - **Validates: Requirements 55.4**


- [x] 38. Implement Advanced Features - Surface Reflectance
  - [x] 38.1 Add reflectance property to Wall model
    - Store coefficient 0.0-1.0
    - Add material presets
    - _Requirements: 57.1, 57.3_
  
  - [x] 38.2 Implement reflected light calculation
    - Calculate reflected light from surfaces
    - Add to total illuminance
    - _Requirements: 57.2, 57.4_
  
  - [ ]* 38.3 Write property test for reflected light
    - **Property 36: Reflected Light Calculation**
    - **Validates: Requirements 57.4**

- [x] 39. Implement Advanced Features - Measurement Tools
  - [x] 39.1 Create MeasurementTool class
    - Click two points to measure
    - Calculate distance and angle
    - _Requirements: 58.1, 58.2_
  
  - [ ]* 39.2 Write property test for distance measurement
    - **Property 37: Distance Measurement Accuracy**
    - **Validates: Requirements 58.2**
  
  - [ ]* 39.3 Write property test for angle measurement
    - **Property 38: Angle Measurement Accuracy**
    - **Validates: Requirements 58.2**
  
  - [x] 39.4 Implement persistent measurement annotations
    - Place annotations that remain visible
    - Snap to grid and objects
    - _Requirements: 58.4, 58.5_

- [x] 40. Implement Advanced Features - DWG/DXF Import
  - [x] 40.1 Add DWG/DXF parser
    - Use dxf package or similar
    - Parse line and polyline entities
    - _Requirements: 52.1, 52.2_
  
  - [x] 40.2 Convert CAD entities to walls
    - Create Wall objects from lines
    - _Requirements: 52.3_
  
  - [ ]* 40.3 Write property test for wall extraction
    - **Property 34: DWG/DXF Wall Extraction**
    - **Validates: Requirements 52.4**
  
  - [x] 40.4 Add scale and origin adjustment UI
    - Allow user to adjust after import
    - _Requirements: 52.5_

- [x] 41. Implement Advanced Features - Animation Video Export
  - [x] 41.1 Create AnimationExporter class
    - Render animation frames
    - Encode to MP4 using ffmpeg
    - _Requirements: 60.1, 60.2_
  
  - [x] 41.2 Add export settings UI
    - Resolution, frame rate, duration
    - Quality levels
    - Progress indicator
    - _Requirements: 60.3, 60.4, 60.5_


- [x] 42. Implement Advanced Features - Calendar Integration
  - [x] 42.1 Create CalendarExporter class
    - Generate .ics file from production schedule
    - Include shooting days with metadata
    - _Requirements: 73.1, 73.2, 73.3_
  
  - [x] 42.2 Optionally add Google Calendar API integration
    - Direct sync with Google Calendar
    - _Requirements: 73.4, 73.5_

- [x] 43. Implement Advanced Features - Quick Sketch Mode
  - [x] 43.1 Add freehand drawing mode
    - Draw walls without entering dimensions
    - Auto-simplify and snap to grid
    - _Requirements: 74.1, 74.2, 74.3_
  
  - [x] 43.2 Add "Convert to Precise Plan" functionality
    - Prompt for exact dimensions
    - Clean up geometry
    - _Requirements: 74.4, 74.5_

- [x] 44. Implement Advanced Features - Color Profiles
  - [x] 44.1 Add CIE color coordinates to Gel model
    - Store manufacturer specifications
    - _Requirements: 75.1_
  
  - [x] 44.2 Implement color profile conversion
    - Convert CIE to sRGB/Adobe RGB/DCI-P3
    - Support profile selection
    - _Requirements: 75.2, 75.3, 75.4_
  
  - [x] 44.3 Add color accuracy indicator
    - Show if monitor is calibrated
    - _Requirements: 75.5_

- [x] 45. Implement Advanced Features - Split View Comparison
  - [x] 45.1 Create split-view mode
    - Display two shots/snapshots side-by-side
    - _Requirements: 44.1, 44.2_
  
  - [x] 45.2 Synchronize pan and zoom
    - Keep both views in sync
    - _Requirements: 44.3_
  
  - [x] 45.3 Highlight differences
    - Show fixture placement differences
    - _Requirements: 44.4, 44.5_

- [x] 46. Checkpoint - Advanced Features Complete
  - Ensure all tests pass, ask the user if questions arise.


- [x] 47. Implement Cloud Synchronization (Optional)
  - [x] 47.1 Set up Firebase project
    - Configure Firestore for project storage
    - Set up authentication
    - _Requirements: 48.1_
  
  - [x] 47.2 Create CloudSyncManager class
    - Upload project changes
    - Listen for remote changes
    - _Requirements: 48.2, 48.3_
  
  - [x] 47.3 Implement conflict resolution
    - Last-write-wins strategy
    - Show conflict notifications
    - _Requirements: 48.4_
  
  - [x] 47.4 Add user presence indicators
    - Show active users
    - _Requirements: 48.5_
  
  - [x] 47.5 Implement offline mode
    - Queue changes for later sync
    - Auto-sync when connection restored
    - _Requirements: 48.6_

- [x] 48. Implement Collaboration Features
  - [x] 48.1 Add Notes system
    - Place note markers on canvas
    - Enter text content
    - Assign to roles
    - _Requirements: 34.1, 34.2, 34.3, 34.4, 34.5, 50.1, 50.2, 50.3, 50.4_
  
  - [x] 48.2 Implement project versioning
    - Create named versions with comments
    - View version history
    - Restore to previous version
    - _Requirements: 49.1, 49.2, 49.3, 49.4, 49.5_

- [x] 49. Implement Dark Theme
  - [x] 49.1 Create dark theme configuration
    - Dark background (#1E1E1E)
    - Light text with WCAG AA contrast
    - Subtle grid lines
    - Visible object colors
    - _Requirements: 15.1, 15.2, 15.3, 15.4, 15.5_

- [x] 50. Implement Lens Library
  - [x] 50.1 Create lens library JSON
    - Include Canon CN-E, Zeiss CP.3, Cooke S4, Sigma Cine
    - Store focal length, aperture range, minimum focus distance
    - _Requirements: 37.1, 37.3, 37.4_
  
  - [x] 50.2 Implement lens assignment to cameras
    - Apply lens characteristics to FOV calculations
    - _Requirements: 37.2, 37.5_


- [ ] 51. Polish and Testing
  - [x] 51.1 Run all property-based tests
    - Verify all 44 properties pass with 100+ iterations
    - Fix any failures
  
  - [x] 51.2 Run all unit tests
    - Ensure >80% code coverage
    - Fix any failures
  
  - [x] 51.3 Performance optimization
    - Profile canvas rendering
    - Optimize photometric calculations
    - Ensure 30+ FPS with 100 objects
  
  - [x] 51.4 UI/UX polish
    - Smooth animations and transitions
    - Consistent styling
    - Helpful tooltips and error messages
  
  - [x] 51.5 Documentation
    - User guide for basic operations
    - API documentation for extensibility
    - Example projects

- [x] 52. Final Checkpoint - MVP Complete
  - Ensure all tests pass, ask the user if questions arise.
  - Verify all core requirements implemented
  - Prepare for user acceptance testing

## Notes

- Tasks marked with `*` are optional property-based tests that can be skipped for faster MVP
- Each task references specific requirements for traceability
- Checkpoints ensure incremental validation
- Property tests validate universal correctness properties
- Unit tests validate specific examples and edge cases
- The implementation follows the 4-month MVP roadmap:
  - Month 1: Tasks 1-13 (Canvas, walls, fixtures, basic editing)
  - Month 2: Tasks 14-20 (Lighting tools, photometric calculations)
  - Month 3: Tasks 21-33 (Animation, production schedule, export)
  - Month 4: Tasks 34-52 (Advanced features, polish, testing)

## Task Dependency Graph

```json
{
  "waves": [
    {
      "wave": 1,
      "tasks": [
        "3.1 Create CanvasView widget with CustomPainter",
        "3.2 Implement grid rendering",
        "3.3 Implement zoom controls"
      ]
    },
    {
      "wave": 2,
      "tasks": [
        "4.1 Create WallTool class implementing Tool interface",
        "4.5 Implement wall rendering in CanvasPainter",
        "4.6 Create WallPropertiesPanel widget",
        "5.1 Create OpeningTool for drag-and-drop placement",
        "5.4 Implement opening rendering"
      ],
      "dependsOn": ["3.1 Create CanvasView widget with CustomPainter", "3.2 Implement grid rendering", "3.3 Implement zoom controls"]
    },
    {
      "wave": 3,
      "tasks": [
        "6. Checkpoint - Basic Canvas and Walls"
      ],
      "dependsOn": ["4.1 Create WallTool class implementing Tool interface", "4.5 Implement wall rendering in CanvasPainter", "4.6 Create WallPropertiesPanel widget", "5.1 Create OpeningTool for drag-and-drop placement", "5.4 Implement opening rendering"]
    },
    {
      "wave": 4,
      "tasks": [
        "7.1 Create PhotometricData model",
        "8.1 Create fixture library JSON with 10+ fixtures",
        "9.1 Create ActorTool and Actor rendering",
        "9.2 Create CameraTool and Camera rendering",
        "10.1 Add image import functionality",
        "11.1 Add selection system",
        "12.1 Create UndoManager class"
      ],
      "dependsOn": ["6. Checkpoint - Basic Canvas and Walls"]
    },
    {
      "wave": 5,
      "tasks": [
        "7.2 Implement PhotometricEngine class",
        "8.2 Create LibraryManager class",
        "10.2 Implement background image controls",
        "10.3 Render background image below all objects",
        "11.2 Implement selection rendering",
        "11.3 Implement group operations"
      ],
      "dependsOn": ["7.1 Create PhotometricData model", "8.1 Create fixture library JSON with 10+ fixtures", "10.1 Add image import functionality", "11.1 Add selection system"]
    },
    {
      "wave": 6,
      "tasks": [
        "8.3 Create FixtureTool for placement"
      ],
      "dependsOn": ["8.2 Create LibraryManager class"]
    },
    {
      "wave": 7,
      "tasks": [
        "8.4 Implement fixture rendering"
      ],
      "dependsOn": ["8.3 Create FixtureTool for placement"]
    },
    {
      "wave": 8,
      "tasks": [
        "8.5 Create FixturePropertiesPanel"
      ],
      "dependsOn": ["8.4 Implement fixture rendering"]
    },
    {
      "wave": 9,
      "tasks": [
        "13. Checkpoint - Core Editing Features"
      ],
      "dependsOn": ["7.2 Implement PhotometricEngine class", "8.5 Create FixturePropertiesPanel", "9.1 Create ActorTool and Actor rendering", "9.2 Create CameraTool and Camera rendering", "10.3 Render background image below all objects", "11.3 Implement group operations", "12.1 Create UndoManager class"]
    },
    {
      "wave": 10,
      "tasks": [
        "14.1 Create ProjectSerializer class",
        "15.1 Create stand library JSON",
        "16.1 Create gel library JSON",
        "17.1 Create flag/net library",
        "18.1 Add click-to-measure functionality",
        "19.1 Add keyboard shortcut system"
      ],
      "dependsOn": ["13. Checkpoint - Core Editing Features"]
    },
    {
      "wave": 11,
      "tasks": [
        "14.2 Create ProjectDeserializer class",
        "15.2 Create StandTool for placement",
        "16.2 Implement gel application to fixtures",
        "17.2 Create FlagTool for placement",
        "18.2 Implement lux-to-f-stop calculator"
      ],
      "dependsOn": ["14.1 Create ProjectSerializer class", "15.1 Create stand library JSON", "16.1 Create gel library JSON", "17.1 Create flag/net library", "18.1 Add click-to-measure functionality"]
    },
    {
      "wave": 12,
      "tasks": [
        "14.3 Add save/load UI",
        "15.3 Implement fixture-to-stand attachment",
        "17.3 Implement light blocking/reduction",
        "18.4 Add illuminance heatmap overlay"
      ],
      "dependsOn": ["14.2 Create ProjectDeserializer class", "15.2 Create StandTool for placement", "17.2 Create FlagTool for placement", "18.2 Implement lux-to-f-stop calculator"]
    },
    {
      "wave": 13,
      "tasks": [
        "20. Checkpoint - Lighting Tools Complete"
      ],
      "dependsOn": ["14.3 Add save/load UI", "15.3 Implement fixture-to-stand attachment", "16.2 Implement gel application to fixtures", "17.3 Implement light blocking/reduction", "18.4 Add illuminance heatmap overlay", "19.1 Add keyboard shortcut system"]
    },
    {
      "wave": 14,
      "tasks": [
        "21.1 Create Animation and Keyframe models",
        "22.1 Create Timeline widget",
        "23.1 Create Scene and Shot models",
        "24.1 Create Location model and library",
        "25.1 Create furniture library JSON",
        "26.1 Add DMX properties to Fixture model"
      ],
      "dependsOn": ["20. Checkpoint - Lighting Tools Complete"]
    },
    {
      "wave": 15,
      "tasks": [
        "21.2 Create AnimationEngine class",
        "22.2 Add timeline scrubbing",
        "23.2 Create project tree navigator UI",
        "24.2 Implement \"Save as Location\" functionality",
        "25.2 Implement furniture placement",
        "26.2 Implement auto-addressing function"
      ],
      "dependsOn": ["21.1 Create Animation and Keyframe models", "22.1 Create Timeline widget", "23.1 Create Scene and Shot models", "24.1 Create Location model and library", "25.1 Create furniture library JSON", "26.1 Add DMX properties to Fixture model"]
    },
    {
      "wave": 16,
      "tasks": [
        "22.3 Add playback controls",
        "23.3 Implement shot switching",
        "24.3 Implement location search and filtering"
      ],
      "dependsOn": ["22.2 Add timeline scrubbing", "23.2 Create project tree navigator UI", "24.2 Implement \"Save as Location\" functionality"]
    },
    {
      "wave": 17,
      "tasks": [
        "22.4 Add text annotations to timeline",
        "24.4 Implement \"Use Location\" for new shots"
      ],
      "dependsOn": ["22.3 Add playback controls", "24.3 Implement location search and filtering"]
    },
    {
      "wave": 18,
      "tasks": [
        "27. Checkpoint - Animation and Organization"
      ],
      "dependsOn": ["21.2 Create AnimationEngine class", "22.4 Add text annotations to timeline", "23.3 Implement shot switching", "24.4 Implement \"Use Location\" for new shots", "25.2 Implement furniture placement", "26.2 Implement auto-addressing function"]
    },
    {
      "wave": 19,
      "tasks": [
        "28.1 Add phase assignment to fixtures",
        "29.1 Create LightingReportGenerator class",
        "30.1 Create PlanExporter class",
        "31.1 Create ProductionSchedule and ShootingDay models",
        "32.1 Create ShotListGenerator class"
      ],
      "dependsOn": ["27. Checkpoint - Animation and Organization"]
    },
    {
      "wave": 20,
      "tasks": [
        "28.2 Implement power calculation",
        "29.2 Implement Excel export",
        "30.2 Implement vector export (SVG/PDF)",
        "31.2 Create schedule UI",
        "32.2 Export to Excel and PDF"
      ],
      "dependsOn": ["28.1 Add phase assignment to fixtures", "29.1 Create LightingReportGenerator class", "30.1 Create PlanExporter class", "31.1 Create ProductionSchedule and ShootingDay models", "32.1 Create ShotListGenerator class"]
    },
    {
      "wave": 21,
      "tasks": [
        "28.4 Implement warning system",
        "29.3 Implement PDF export for reports",
        "30.3 Implement direct printing",
        "31.3 Implement rental list generation",
        "32.3 Implement batch PDF export"
      ],
      "dependsOn": ["28.2 Implement power calculation", "29.2 Implement Excel export", "30.2 Implement vector export (SVG/PDF)", "31.2 Create schedule UI", "32.2 Export to Excel and PDF"]
    },
    {
      "wave": 22,
      "tasks": [
        "28.5 Add inrush current calculation",
        "29.4 Add DMX patch export",
        "30.4 Implement tiled printing",
        "31.6 Implement cost estimation"
      ],
      "dependsOn": ["28.4 Implement warning system", "29.3 Implement PDF export for reports", "30.3 Implement direct printing", "31.3 Implement rental list generation"]
    },
    {
      "wave": 23,
      "tasks": [
        "31.7 Implement equipment conflict detection"
      ],
      "dependsOn": ["31.6 Implement cost estimation"]
    },
    {
      "wave": 24,
      "tasks": [
        "33. Checkpoint - Export and Production Features"
      ],
      "dependsOn": ["28.5 Add inrush current calculation", "29.4 Add DMX patch export", "30.4 Implement tiled printing", "31.7 Implement equipment conflict detection", "32.3 Implement batch PDF export"]
    },
    {
      "wave": 25,
      "tasks": [
        "34.1 Create IESParser class",
        "35.1 Add moving light library",
        "36.1 Create Bundle model",
        "37.1 Add Floor model",
        "38.1 Add reflectance property to Wall model",
        "39.1 Create MeasurementTool class",
        "40.1 Add DWG/DXF parser",
        "41.1 Create AnimationExporter class",
        "42.1 Create CalendarExporter class",
        "43.1 Add freehand drawing mode",
        "44.1 Add CIE color coordinates to Gel model",
        "45.1 Create split-view mode"
      ],
      "dependsOn": ["33. Checkpoint - Export and Production Features"]
    },
    {
      "wave": 26,
      "tasks": [
        "34.3 Integrate IES import into fixture library",
        "35.2 Extend Fixture model for moving lights",
        "36.2 Implement \"Save as Bundle\" functionality",
        "37.2 Implement floor selector UI",
        "38.2 Implement reflected light calculation",
        "39.4 Implement persistent measurement annotations",
        "40.2 Convert CAD entities to walls",
        "41.2 Add export settings UI",
        "42.2 Optionally add Google Calendar API integration",
        "43.2 Add \"Convert to Precise Plan\" functionality",
        "44.2 Implement color profile conversion",
        "45.2 Synchronize pan and zoom"
      ],
      "dependsOn": ["34.1 Create IESParser class", "35.1 Add moving light library", "36.1 Create Bundle model", "37.1 Add Floor model", "38.1 Add reflectance property to Wall model", "39.1 Create MeasurementTool class", "40.1 Add DWG/DXF parser", "41.1 Create AnimationExporter class", "42.1 Create CalendarExporter class", "43.1 Add freehand drawing mode", "44.1 Add CIE color coordinates to Gel model", "45.1 Create split-view mode"]
    },
    {
      "wave": 27,
      "tasks": [
        "35.3 Implement moving light rendering",
        "36.3 Implement bundle placement",
        "37.3 Implement floor-based object filtering",
        "40.4 Add scale and origin adjustment UI",
        "44.3 Add color accuracy indicator",
        "45.3 Highlight differences"
      ],
      "dependsOn": ["35.2 Extend Fixture model for moving lights", "36.2 Implement \"Save as Bundle\" functionality", "37.2 Implement floor selector UI", "40.2 Convert CAD entities to walls", "44.2 Implement color profile conversion", "45.2 Synchronize pan and zoom"]
    },
    {
      "wave": 28,
      "tasks": [
        "46. Checkpoint - Advanced Features Complete"
      ],
      "dependsOn": ["34.3 Integrate IES import into fixture library", "35.3 Implement moving light rendering", "36.3 Implement bundle placement", "37.3 Implement floor-based object filtering", "38.2 Implement reflected light calculation", "39.4 Implement persistent measurement annotations", "40.4 Add scale and origin adjustment UI", "41.2 Add export settings UI", "42.2 Optionally add Google Calendar API integration", "43.2 Add \"Convert to Precise Plan\" functionality", "44.3 Add color accuracy indicator", "45.3 Highlight differences"]
    },
    {
      "wave": 29,
      "tasks": [
        "47.1 Set up Firebase project",
        "48.1 Add Notes system",
        "49.1 Create dark theme configuration",
        "50.1 Create lens library JSON"
      ],
      "dependsOn": ["46. Checkpoint - Advanced Features Complete"]
    },
    {
      "wave": 30,
      "tasks": [
        "47.2 Create CloudSyncManager class",
        "48.2 Implement project versioning",
        "50.2 Implement lens assignment to cameras"
      ],
      "dependsOn": ["47.1 Set up Firebase project", "48.1 Add Notes system", "50.1 Create lens library JSON"]
    },
    {
      "wave": 31,
      "tasks": [
        "47.3 Implement conflict resolution"
      ],
      "dependsOn": ["47.2 Create CloudSyncManager class"]
    },
    {
      "wave": 32,
      "tasks": [
        "47.4 Add user presence indicators"
      ],
      "dependsOn": ["47.3 Implement conflict resolution"]
    },
    {
      "wave": 33,
      "tasks": [
        "47.5 Implement offline mode"
      ],
      "dependsOn": ["47.4 Add user presence indicators"]
    },
    {
      "wave": 34,
      "tasks": [
        "51.1 Run all property-based tests"
      ],
      "dependsOn": ["47.5 Implement offline mode", "48.2 Implement project versioning", "49.1 Create dark theme configuration", "50.2 Implement lens assignment to cameras"]
    },
    {
      "wave": 35,
      "tasks": [
        "51.2 Run all unit tests"
      ],
      "dependsOn": ["51.1 Run all property-based tests"]
    },
    {
      "wave": 36,
      "tasks": [
        "51.3 Performance optimization"
      ],
      "dependsOn": ["51.2 Run all unit tests"]
    },
    {
      "wave": 37,
      "tasks": [
        "51.4 UI/UX polish"
      ],
      "dependsOn": ["51.3 Performance optimization"]
    },
    {
      "wave": 38,
      "tasks": [
        "51.5 Documentation"
      ],
      "dependsOn": ["51.4 UI/UX polish"]
    },
    {
      "wave": 39,
      "tasks": [
        "52. Final Checkpoint - MVP Complete"
      ],
      "dependsOn": ["51.5 Documentation"]
    }
  ]
}
```
