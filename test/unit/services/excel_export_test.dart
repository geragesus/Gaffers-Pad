/// Tests for silent Excel export failures: when `Excel.save()` returns
/// null, the exporter must throw instead of silently writing nothing
/// while the UI reports success.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/excel_exporter.dart';

void main() {
  group('writeExcelBytesOrThrow', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_excel_test_');
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    test('null bytes (serialization failed) throws and writes no file',
        () async {
      final path = '${tmp.path}/out.xlsx';
      await expectLater(
        writeExcelBytesOrThrow(null, path),
        throwsA(isA<StateError>()),
      );
      expect(await File(path).exists(), isFalse);
    });

    test('valid bytes are written to the file', () async {
      final path = '${tmp.path}/out.xlsx';
      await writeExcelBytesOrThrow([1, 2, 3], path);
      expect(await File(path).readAsBytes(), [1, 2, 3]);
    });
  });
}
