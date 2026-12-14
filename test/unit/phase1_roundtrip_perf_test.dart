/// Фаза 1 (план 2026-12-14), п. 1.2 и 1.4:
/// - round-trip настоящих файлов-примеров на копиях: v1.1 не меняется при
///   загрузке, первая v2-запись создаёт побайтово равный .bak, v2-файл
///   грузится/пишется без .bak, битый файл не трогается;
/// - замер производительности на сцене из 200+ объектов
///   (fromJson / toJson+encode / save / load) с мягкими порогами.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

// Фикстуры, а не docs/examples: kitchen-example.gpd другие тесты
// перегенерируют параллельно, копия могла ловиться посреди записи.
String _example(String name) => 'test/fixtures/$name';

Future<Directory> _tmp() => Directory.systemTemp.createTemp('gaffer_phase1_');

Map<String, int> _countsOfV1Scene(Map<String, dynamic> scene) =>
    <String, int>{
      'walls': (scene['walls'] as List).length,
      'openings': (scene['openings'] as List).length,
      'fixtures': (scene['fixtures'] as List).length,
      'actors': (scene['actors'] as List).length,
      'cameras': (scene['cameras'] as List).length,
      'stands': (scene['stands'] as List).length,
    };

void main() {
  group('1.2 round-trip на копиях реальных файлов', () {
    late Directory tmp;
    setUp(() async => tmp = await _tmp());
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('v1.1: загрузка не трогает файл; save → 2.0 + побайтовый .bak',
        () async {
      final original =
          await File(_example('phase1-basic-v1.gpd')).readAsBytes();
      final path = '${tmp.path}/copy-v1.gpd';
      await File(path).writeAsBytes(original);
      final before = _countsOfV1Scene(
          (jsonDecode(utf8.decode(original)) as Map<String, dynamic>)['scene']
              as Map<String, dynamic>);

      final result = await ProjectDeserializer().load(path);
      expect(await File(path).readAsBytes(), original,
          reason: 'load не должен переписывать файл');

      await ProjectSerializer().save(result.scene, path,
          projectStructure: result.projectStructure,
          schedule: result.schedule);

      final savedBytes = await File(path).readAsBytes();
      final saved =
          jsonDecode(utf8.decode(savedBytes)) as Map<String, dynamic>;
      expect(saved['version'], '2.0');

      final backups = tmp
          .listSync()
          .where((e) => e.path.contains('.v1.1.bak.'))
          .toList();
      expect(backups, hasLength(1));
      expect(await File(backups.single.path).readAsBytes(), original,
          reason: '.bak обязан быть побайтовой копией оригинала v1');

      final reloaded = await ProjectDeserializer().load(path);
      expect(reloaded.scene.walls.length, before['walls']);
      expect(reloaded.scene.openings.length, before['openings']);
      expect(reloaded.scene.fixtures.length, before['fixtures']);

      // Вторая запись поверх v2 — без новых бэкапов.
      await ProjectSerializer().save(reloaded.scene, path,
          projectStructure: reloaded.projectStructure,
          schedule: reloaded.schedule);
      expect(
          tmp.listSync().where((e) => e.path.contains('.bak.')).toList(),
          hasLength(1));
    });

    test('v2 (Кухня): load/save/reload без .bak, кадры и геометрия целы',
        () async {
      final path = '${tmp.path}/copy-v2.gpd';
      await File(_example('phase1-kitchen-v2.gpd')).copy(path);

      final result = await ProjectDeserializer().load(path);
      expect(result.scene.walls.length, 4);
      expect(result.scene.furniture.length, 4);

      await ProjectSerializer().save(result.scene, path,
          projectStructure: result.projectStructure,
          schedule: result.schedule);

      expect(tmp.listSync().where((e) => e.path.contains('.bak.')).toList(),
          isEmpty);

      final saved =
          jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;
      expect(saved['version'], '2.0');
      expect((saved['locations'] as List).length, 1);
      expect((saved['shots'] as List).length, 3);

      final reloaded = await ProjectDeserializer().load(path);
      expect(reloaded.scene.walls.length, 4);
      expect(reloaded.scene.furniture.length, 4);
    });

    test('битые файлы: исключение, байты исходника не тронуты', () async {
      final cases = <String, String>{
        'garbage.gpd': 'это вообще не json',
        'truncated.gpd': '{"version":"2.0","locations":[',
        'future.gpd': jsonEncode({'version': '9.9'}),
        'noversion.gpd': jsonEncode({'scene': {}}),
      };
      for (final entry in cases.entries) {
        final path = '${tmp.path}/${entry.key}';
        await File(path).writeAsString(entry.value);
        await expectLater(
          ProjectDeserializer().load(path),
          throwsA(isA<ProjectLoadException>()),
          reason: entry.key,
        );
        expect(await File(path).readAsString(), entry.value, reason: entry.key);
      }
    });
  });

  group('1.4 производительность на 200+ объектах', () {
    late Directory tmp;
    setUp(() async => tmp = await _tmp());
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('fromJson/toJson/save/load большой сцены укладываются в пороги',
        () async {
      final v1 = jsonDecode(
              await File(_example('phase1-basic-v1.gpd')).readAsString())
          as Map<String, dynamic>;
      final sceneJson = Map<String, dynamic>.from(
          v1['scene'] as Map<String, dynamic>);

      List<Map<String, dynamic>> cloneList(String key, int copies) {
        final src = (sceneJson[key] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final out = <Map<String, dynamic>>[...src];
        for (var i = 0; i < copies; i++) {
          for (final item in src) {
            final copy = Map<String, dynamic>.from(item);
            copy['id'] = '${item['id']}-clone$i';
            out.add(copy);
          }
        }
        return out;
      }

      sceneJson['walls'] = cloneList('walls', 20); // 4*21 = 84
      sceneJson['fixtures'] = cloneList('fixtures', 20); // 3*21 = 63
      sceneJson['actors'] = cloneList('actors', 30); // 1*31 = 31
      sceneJson['cameras'] = cloneList('cameras', 20); // 1*21 = 21
      sceneJson['stands'] = cloneList('stands', 10); // 2*11 = 22

      final total = (sceneJson['walls'] as List).length +
          (sceneJson['fixtures'] as List).length +
          (sceneJson['actors'] as List).length +
          (sceneJson['cameras'] as List).length +
          (sceneJson['stands'] as List).length +
          (sceneJson['openings'] as List).length;
      expect(total, greaterThanOrEqualTo(200));

      var sw = Stopwatch()..start();
      final scene = SceneState.fromJson(sceneJson);
      sw.stop();
      final fromJsonMs = sw.elapsedMilliseconds;
      expect(scene.walls.length, 84);
      expect(scene.fixtures.length, 63);
      expect(scene.actors.length, 31);

      sw = Stopwatch()..start();
      final encoded = jsonEncode(scene.toJson());
      sw.stop();
      final toJsonMs = sw.elapsedMilliseconds;
      expect(encoded.length, greaterThan(30000));

      final path = '${tmp.path}/big.gpd';
      sw = Stopwatch()..start();
      await ProjectSerializer().save(scene, path);
      sw.stop();
      final saveMs = sw.elapsedMilliseconds;

      sw = Stopwatch()..start();
      final reloaded = await ProjectDeserializer().load(path);
      sw.stop();
      final loadMs = sw.elapsedMilliseconds;
      expect(reloaded.scene.walls.length, 84);
      expect(reloaded.scene.fixtures.length, 63);

      // ignore: avoid_print
      print('PERF phase1: objects=$total fromJson=${fromJsonMs}ms '
          'toJson+encode=${toJsonMs}ms save=${saveMs}ms load=${loadMs}ms '
          'encodedBytes=${encoded.length}');

      // Пороги — страховка от катастрофических регрессий, не бенчмарк-норма:
      // фактические значения печатаются выше и фиксируются в коммите.
      expect(fromJsonMs, lessThan(3000));
      expect(toJsonMs, lessThan(3000));
      expect(saveMs, lessThan(5000));
      expect(loadMs, lessThan(5000));
    });
  });
}
