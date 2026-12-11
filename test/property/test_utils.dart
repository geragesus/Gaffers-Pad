import 'dart:math';

/// Utility class for generating random test data for property-based tests
class PropertyTestUtils {
  static final Random _random = Random();
  
  /// Generate random coordinate in reasonable range (0-100m)
  static double randomCoordinate() {
    return (_random.nextDouble() * 100).roundToDouble() * 0.01;
  }
  
  /// Generate random angle in degrees (0-360)
  static double randomAngle() {
    return _random.nextDouble() * 360;
  }
  
  /// Generate random constrained angle (0, 45, 90, etc.)
  static double randomConstrainedAngle() {
    final angles = [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0];
    return angles[_random.nextInt(angles.length)];
  }
  
  /// Generate random zoom level (10%-500%)
  static double randomZoom() {
    return 0.1 + _random.nextDouble() * 4.9; // 0.1 to 5.0
  }
  
  /// Generate random power level (0-100%)
  static double randomPower() {
    return _random.nextDouble();
  }
  
  /// Generate random dimension (0.1m to 10m)
  static double randomDimension() {
    return 0.1 + _random.nextDouble() * 9.9;
  }
  
  /// Run property test with specified iterations
  static void runPropertyTest({
    required String propertyName,
    required int propertyNumber,
    required List<String> requirements,
    required Function() testFunction,
    int iterations = 100,
  }) {
    print('\n=== Property $propertyNumber: $propertyName ===');
    print('Validates: ${requirements.join(", ")}');
    print('Running $iterations iterations...\n');
    
    for (int i = 0; i < iterations; i++) {
      try {
        testFunction();
      } catch (e) {
        print('❌ Failed on iteration ${i + 1}');
        rethrow;
      }
    }
    
    print('✅ All $iterations iterations passed');
  }
}
