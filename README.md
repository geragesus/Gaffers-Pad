# Gaffer's Pad - Professional Lighting Design Application

A professional desktop application for film and television lighting design, built with Flutter for Windows.

## Features

- **Sims-like Wall Editor**: Build accurate location plans with precise measurements
- **Lighting Design**: Place fixtures from a comprehensive library with photometric accuracy
- **AI Assistant**: Generate professional lighting schemes automatically
- **Production Tools**: Export lighting reports, shot lists, and DMX patches
- **Animation**: Plan camera and actor movements with timeline
- **Production Schedule**: Manage equipment rentals and shooting days

## Project Structure

```
lib/
├── models/          # Immutable data models
├── views/           # UI widgets and screens
├── controllers/     # Riverpod state management
├── services/        # Business logic and engines
└── utils/           # Helper functions and constants

test/
├── unit/            # Unit tests
├── property/        # Property-based tests
├── integration/     # Integration tests
└── golden/          # Visual regression tests
```

## Getting Started

### Prerequisites

- Flutter SDK 3.0.0 or higher
- Windows 10/11 for desktop development
- Visual Studio 2022 with C++ desktop development workload

### Installation

1. Clone the repository
2. Install dependencies:
   ```bash
   flutter pub get
   ```

3. Run the application:
   ```bash
   flutter run -d windows
   ```

### Running Tests

```bash
# Run all tests
flutter test

# Run with coverage
flutter test --coverage

# Run specific test suite
flutter test test/unit
flutter test test/property
```

## Development Roadmap

See `.kiro/specs/gaffers-pad-lighting-editor/tasks.md` for detailed implementation plan.

### Month 1: Core Editor
- Canvas with grid, zoom, pan
- Wall editor with precise measurements
- Opening placement (windows/doors)
- Basic fixture placement

### Month 2: Lighting Tools
- Photometric engine
- Light ray visualization
- Fixture library (100+ fixtures)
- Actor and camera placement

### Month 3: Production Features
- Animation system with timeline
- Scene/shot organization
- Production schedule
- Export system (PDF, Excel, DMX)

### Month 4: Advanced Features & Polish
- AI lighting assistant
- Cloud synchronization
- Advanced rendering
- Performance optimization

## Architecture

The application follows a clean architecture with:

- **Immutable State**: All models are immutable with `copyWith()` methods
- **Riverpod**: Reactive state management
- **Modular Tools**: Each editing tool is a separate class
- **Property-Based Testing**: 44 correctness properties verified

## Requirements

See `.kiro/specs/gaffers-pad-lighting-editor/requirements.md` for complete requirements specification.

## Design

See `.kiro/specs/gaffers-pad-lighting-editor/design.md` for detailed design document.

## License

Proprietary - All rights reserved

## Contact

For questions and support, please contact the development team.
