/// Application-wide constants
class AppConstants {
  // Canvas and Grid (Requirement 1, 13)
  static const double gridStep = 0.1; // 10 cm in meters
  static const double minZoom = 0.1; // 10%
  static const double maxZoom = 5.0; // 500%
  static const double defaultZoom = 1.0;
  
  // Coordinate System (Requirement 13)
  static const double coordinatePrecision = 0.01; // 1 cm
  static const int decimalPlaces = 2;
  
  // Wall Defaults (Requirement 2)
  static const double defaultWallHeight = 2.7; // meters
  static const double defaultWallThickness = 0.1; // meters
  
  // Angle Constraints (Requirement 2)
  static const List<double> allowedAngles = [0, 45, 90, 135, 180, 225, 270, 315];
  static const double angleTolerance = 0.1; // degrees
  
  // Actor Defaults (Requirement 5)
  static const double defaultActorHeight = 1.75; // meters
  
  // Camera Defaults (Requirement 6)
  static const double defaultFocalLength = 50.0; // mm
  static const double defaultFOV = 45.0; // degrees
  static const double defaultAperture = 2.8; // f-stop
  static const int defaultISO = 800;
  
  // Fixture Defaults (Requirement 7)
  static const double defaultFixturePower = 1.0; // 100%
  
  // Undo/Redo (Requirement 16)
  static const int maxUndoHistory = 50;
  
  // Performance (Requirement 34)
  static const int maxObjectsForOptimalPerformance = 100;
  static const int targetFPS = 30;
  
  // Colors
  static const int canvasBackgroundColor = 0xFF1E1E1E;
  static const int gridLineColor = 0xFF3A3A3A;
  static const int selectionColor = 0xFF2196F3;
  static const int wallColor = 0xFF757575;
  static const int fixtureColor = 0xFFFFC107;
  static const int actorColor = 0xFF4CAF50;
  static const int cameraColor = 0xFFE91E63;
}
