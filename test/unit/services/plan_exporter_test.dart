/// Tests for silent plan-export failures: when the canvas boundary is
/// unavailable, export/print methods must throw instead of returning
/// silently (the UI showed nothing — neither file nor error).
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/plan_exporter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlanExporter without a rendered canvas', () {
    late Directory tmp;
    late PlanExporter exporter;
    // A GlobalKey that is never attached to a widget tree: there is no
    // RenderRepaintBoundary to render from.
    final detachedKey = GlobalKey();

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_plan_test_');
      exporter = PlanExporter();
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    test('exportToPng throws StateError instead of silently returning',
        () async {
      final path = '${tmp.path}/plan.png';
      await expectLater(
        exporter.exportToPng(detachedKey, path),
        throwsA(isA<StateError>()),
      );
      expect(await File(path).exists(), isFalse);
    });

    test('exportToPdf throws StateError instead of silently returning',
        () async {
      final path = '${tmp.path}/plan.pdf';
      await expectLater(
        exporter.exportToPdf(detachedKey, path),
        throwsA(isA<StateError>()),
      );
      expect(await File(path).exists(), isFalse);
    });

    test('printPlan throws StateError instead of silently returning',
        () async {
      await expectLater(
        exporter.printPlan(detachedKey),
        throwsA(isA<StateError>()),
      );
    });

    test('exportTiled throws StateError instead of silently returning',
        () async {
      final path = '${tmp.path}/tiled.pdf';
      await expectLater(
        exporter.exportTiled(detachedKey, path),
        throwsA(isA<StateError>()),
      );
      expect(await File(path).exists(), isFalse);
    });
  });
}
