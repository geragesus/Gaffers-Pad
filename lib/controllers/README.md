# Controllers

This directory contains Riverpod state providers and notifiers.

## Structure

- `scene_controller.dart` - Main scene state management
- `tool_controller.dart` - Active tool and tool state
- `selection_controller.dart` - Object selection state
- `undo_controller.dart` - Undo/redo history management
- `library_controller.dart` - Equipment library state
- `project_controller.dart` - Project-level state

Controllers use Riverpod for reactive state management and follow
the immutable state pattern.
