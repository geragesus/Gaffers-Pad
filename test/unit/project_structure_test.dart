import 'package:flutter_test/flutter_test.dart';
import 'dart:io';

/// Test to verify project structure integrity (Task 1.1)
void main() {
  group('Project Structure Tests', () {
    test('Required directories exist', () {
      expect(Directory('lib/models').existsSync(), isTrue,
          reason: 'lib/models directory should exist');
      expect(Directory('lib/views').existsSync(), isTrue,
          reason: 'lib/views directory should exist');
      expect(Directory('lib/controllers').existsSync(), isTrue,
          reason: 'lib/controllers directory should exist');
      expect(Directory('lib/services').existsSync(), isTrue,
          reason: 'lib/services directory should exist');
      expect(Directory('lib/utils').existsSync(), isTrue,
          reason: 'lib/utils directory should exist');
    });

    test('Required files exist', () {
      expect(File('pubspec.yaml').existsSync(), isTrue,
          reason: 'pubspec.yaml should exist');
      expect(File('lib/main.dart').existsSync(), isTrue,
          reason: 'lib/main.dart should exist');
      expect(File('lib/views/app.dart').existsSync(), isTrue,
          reason: 'lib/views/app.dart should exist');
      expect(File('lib/utils/constants.dart').existsSync(), isTrue,
          reason: 'lib/utils/constants.dart should exist');
    });

    test('Test directories exist', () {
      expect(Directory('test').existsSync(), isTrue,
          reason: 'test directory should exist');
      expect(Directory('test/property').existsSync(), isTrue,
          reason: 'test/property directory should exist');
    });
  });
}
