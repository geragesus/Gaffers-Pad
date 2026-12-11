# Models

This directory contains immutable data models for the application.

## Structure

- `geometry/` - Point, Point3D, Dimensions classes
- `scene_objects/` - Wall, Opening, Actor, Camera, Fixture, Stand, Furniture
- `scene_state.dart` - Main scene state container
- `photometric/` - PhotometricData, IESData
- `animation/` - Animation, Keyframe models
- `project/` - Project, Scene, Shot models
- `library/` - Equipment library models

All models should be immutable and include:
- `copyWith()` methods for updates
- `toJson()` / `fromJson()` for serialization
- Proper equality and hashCode implementations
