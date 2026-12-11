# Setup Guide for Gaffer's Pad

## Prerequisites Installation

### 1. Install Flutter SDK

1. Download Flutter SDK for Windows from: https://docs.flutter.dev/get-started/install/windows
2. Extract the zip file to a location (e.g., `C:\flutter`)
3. Add Flutter to PATH:
   - Open System Environment Variables
   - Add `C:\flutter\bin` to PATH
4. Verify installation:
   ```bash
   flutter doctor
   ```

### 2. Install Visual Studio 2022

1. Download Visual Studio 2022 Community from: https://visualstudio.microsoft.com/
2. During installation, select:
   - Desktop development with C++
   - Windows 10 SDK
3. Restart your computer after installation

### 3. Enable Windows Desktop Development

```bash
flutter config --enable-windows-desktop
```

### 4. Verify Setup

```bash
flutter doctor -v
```

Expected output should show:
- ✓ Flutter (Channel stable)
- ✓ Windows Version (Windows 10 or later)
- ✓ Visual Studio (version 2022)

## Project Setup

### 1. Install Dependencies

```bash
flutter pub get
```

### 2. Generate Code (for future use)

```bash
flutter pub run build_runner build
```

### 3. Run the Application

```bash
flutter run -d windows
```

### 4. Run Tests

```bash
# Run all tests
flutter test

# Run specific test
flutter test test/unit/project_structure_test.dart

# Run with coverage
flutter test --coverage
```

## Development Tools

### Recommended VS Code Extensions

- Flutter
- Dart
- Flutter Widget Snippets
- Error Lens

### Recommended IntelliJ/Android Studio Plugins

- Flutter
- Dart

## Troubleshooting

### Flutter Doctor Issues

If `flutter doctor` shows issues:

1. **Visual Studio not found**: Reinstall Visual Studio with C++ workload
2. **Windows SDK not found**: Install Windows 10 SDK via Visual Studio Installer
3. **cmdline-tools not found**: Not required for Windows desktop development

### Build Errors

1. Clean the project:
   ```bash
   flutter clean
   flutter pub get
   ```

2. Rebuild:
   ```bash
   flutter run -d windows
   ```

### Performance Issues

1. Run in release mode:
   ```bash
   flutter run -d windows --release
   ```

2. Enable performance overlay:
   ```bash
   flutter run -d windows --profile
   ```

## Next Steps

After setup is complete:

1. Review the requirements: `.kiro/specs/gaffers-pad-lighting-editor/requirements.md`
2. Review the design: `.kiro/specs/gaffers-pad-lighting-editor/design.md`
3. Start implementing tasks: `.kiro/specs/gaffers-pad-lighting-editor/tasks.md`

Begin with Task 2: Implement Core Data Models
