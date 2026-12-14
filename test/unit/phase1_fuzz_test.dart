/// Фаза 1, п. 1.3: fuzz JSON проекта. Случайные мутации настоящих
/// v1.1/v2.0 файлов не должны ронять загрузчик ничем, кроме
/// ProjectLoadException, и никогда не должны менять файл на диске.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/project_serializer.dart';

/// Все слоты (родитель, ключ/индекс) JSON-дерева.
List<(dynamic, dynamic)> _slots(dynamic node, List<(dynamic, dynamic)> out) {
  if (node is Map) {
    node.forEach((key, value) {
      out.add((node, key));
      _slots(value, out);
    });
  } else if (node is List) {
    for (var i = 0; i < node.length; i++) {
      out.add((node, i));
      _slots(node[i], out);
    }
  }
  return out;
}

Object? _randomValue(Random rng) => switch (rng.nextInt(7)) {
      0 => null,
      1 => 42,
      2 => 'мусор',
      3 => true,
      4 => <dynamic>[],
      5 => <String, dynamic>{},
      _ => rng.nextDouble(),
    };

dynamic _mutate(dynamic root, Random rng) {
  final slots = _slots(root, <(dynamic, dynamic)>[]);
  if (slots.isEmpty) return root;
  final (parent, key) = slots[rng.nextInt(slots.length)];
  switch (rng.nextInt(4)) {
    case 0: // удалить слот
      if (parent is Map) {
        parent.remove(key);
      } else if (parent is List && key is int && key < parent.length) {
        parent.removeAt(key);
      }
    case 1: // заменить мусорным значением
      if (parent is Map) {
        parent[key] = _randomValue(rng);
      } else if (parent is List && key is int && key < parent.length) {
        parent[key] = _randomValue(rng);
      }
    case 2: // перемешать список
      if (parent is List && key is int && key < parent.length) {
        final value = parent[key];
        if (value is List) value.shuffle(rng);
      }
    default: // продублировать слот (дубли id и т.п.)
      if (parent is Map) {
        parent['${key}_дубль'] = parent[key];
      } else if (parent is List && key is int && key < parent.length) {
        parent.add(parent[key]);
      }
  }
  return root;
}

dynamic _deepCopy(dynamic value) =>
    value == null ? null : jsonDecode(jsonEncode(value));

void main() {
  test('300 случайных мутаций v1+v2: только успех или ProjectLoadException',
      () async {
    final tmp = await Directory.systemTemp.createTemp('gaffer_fuzz_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final bases = <String, dynamic>{
      'v1': jsonDecode(
          await File('test/fixtures/phase1-basic-v1.gpd').readAsString()),
      'v2': jsonDecode(
          await File('test/fixtures/phase1-kitchen-v2.gpd').readAsString()),
    };

    final rng = Random(42);
    var loaded = 0;
    var rejected = 0;
    for (var i = 0; i < 300; i++) {
      final kind = i.isEven ? 'v1' : 'v2';
      final mutated = _mutate(_deepCopy(bases[kind]), rng);
      final text = jsonEncode(mutated);
      final path = '${tmp.path}/fuzz.gpd';
      await File(path).writeAsString(text);
      try {
        await ProjectDeserializer().load(path);
        loaded++;
      } on ProjectLoadException {
        rejected++;
      } catch (e) {
        fail('итерация $i ($kind): необработанное исключение ${e.runtimeType}: '
            '$e\nмутация сохранена в $path');
      }
      expect(await File(path).readAsString(), text,
          reason: 'итерация $i: загрузка не должна менять файл');
    }
    // ignore: avoid_print
    print('FUZZ phase1: loaded=$loaded rejected=$rejected of 300');
    expect(loaded + rejected, 300);
  });
}
