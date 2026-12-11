/// Tests for .gpd save: real errors must surface (throw), saves must be
/// atomic (temp file + rename) and must not leave temp files behind,
/// and a failed save must not clobber the existing file.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

void main() {
  group('ProjectService.save error handling + atomicity', () {
    late Directory tmp;
    late ProviderContainer container;
    late ProjectService service;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('gaffer_save_test_');
      container = ProviderContainer();
      addTearDown(container.dispose);
      service = container.read(projectServiceProvider);
    });

    tearDown(() async {
      if (await tmp.exists()) {
        await tmp.delete(recursive: true);
      }
    });

    test('save to a path in a non-existent directory throws (no silent false)',
        () async {
      final badPath = '${tmp.path}/no_such_dir/proj.gpd';
      await expectLater(service.save(filePath: badPath), throwsA(anything));
    });

    test('save without any file path throws', () async {
      await expectLater(service.save(), throwsA(anything));
    });

    test('successful save writes a loadable .gpd and leaves no temp files',
        () async {
      final path = '${tmp.path}/proj.gpd';
      await service.save(filePath: path);

      final file = File(path);
      expect(await file.exists(), isTrue);
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(json['version'], '2.0');
      expect(json['locations'], isNotNull);

      final leftovers = tmp
          .listSync()
          .where((e) => e.path.contains('.tmp'))
          .toList();
      expect(leftovers, isEmpty, reason: 'no temp files left behind: $leftovers');

      // And it must be loadable by the deserializer.
      final result = await ProjectDeserializer().load(path);
      expect(result.scene.walls, isEmpty);
    });

    test('save over an existing file fully replaces its content', () async {
      final path = '${tmp.path}/proj.gpd';
      await File(path).writeAsString('SENTINEL-OLD-CONTENT');

      await service.save(filePath: path);

      final content = await File(path).readAsString();
      expect(content, isNot('SENTINEL-OLD-CONTENT'));
      expect(() => jsonDecode(content), returnsNormally);
    });

    test('failed save does not clobber the existing target file', () async {
      // Target path is an existing directory: the temp write succeeds but
      // the final rename onto a directory must fail — and throw.
      final dirTarget = Directory('${tmp.path}/proj.gpd');
      await dirTarget.create();
      final sentinel = File('${tmp.path}/keep.txt')
        ..writeAsStringSync('KEEP-ME');

      await expectLater(
        service.save(filePath: dirTarget.path),
        throwsA(anything),
      );

      // Directory target untouched, sentinel untouched, no temp leftovers.
      expect(await dirTarget.exists(), isTrue);
      expect(await sentinel.readAsString(), 'KEEP-ME');
      final leftovers =
          tmp.listSync().where((e) => e.path.contains('.tmp')).toList();
      expect(leftovers, isEmpty);
    });
  });
}
