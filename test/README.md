# Tests

This directory contains all tests for the application.

## Structure

### Unit Tests (`unit/`)
- `models/` - Tests for data models
- `tools/` - Tests for editing tools
- `engines/` - Tests for photometric and animation engines
- `export/` - Tests for export functionality

### Property-Based Tests (`property/`)
- `photometric_properties_test.dart` - Properties 11-13
- `serialization_properties_test.dart` - Properties 14-15
- `animation_properties_test.dart` - Properties 21-22
- `validation_properties_test.dart` - Properties 1-10, 16-20

### Integration Tests (`integration/`)
- `canvas_interaction_test.dart` - Full canvas workflow
- `project_workflow_test.dart` - Save/load workflow
- `export_workflow_test.dart` - Export workflow

### Golden Tests (`golden/`)
- `canvas_rendering_test.dart` - Visual regression tests
- `ui_components_test.dart` - UI component snapshots

## Running Tests

```bash
# Run all tests
flutter test

# Run unit tests only
flutter test test/unit

# Run property tests only
flutter test test/property

# Run with coverage
flutter test --coverage
```

## Property Test Configuration

All property-based tests must:
- Run minimum 100 iterations
- Reference design document property number
- Use tag format: **Feature: gaffers-pad-lighting-editor, Property {number}: {property_text}**
- Generate realistic test data
