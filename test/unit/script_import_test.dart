/// Фаза 2, шаг 2.4: импорт сценария TXT/FDX/DOCX (предпросмотр строится
/// парсерами; применение — importScriptScenes одним шагом undo).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/script_scene.dart';
import 'package:gaffers_pad/services/script_import_service.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

Future<String> _readFixture(String name) =>
    File('test/fixtures/$name').readAsString();

List<int> _encodeCp1251(String s) => s.codeUnits.map((c) {
      if (c < 0x80) return c;
      if (c >= 0x0410 && c <= 0x042F) return 0xC0 + (c - 0x0410);
      if (c >= 0x0430 && c <= 0x044F) return 0xE0 + (c - 0x0430);
      if (c == 0x0401) return 0xA8;
      if (c == 0x0451) return 0xB8;
      throw ArgumentError('символ вне cp1251-образца: $c');
    }).toList();

void main() {
  group('TXT', () {
    test('сцены, действия, ремарки и реплики с переносом строки', () async {
      final preview =
          ScriptImportService.parseText(await _readFixture('script-sample.txt'), 'script-sample.txt');
      expect(preview.scenes, hasLength(2));
      expect(preview.scenes[0].heading, 'ИНТ. КУХНЯ — ДЕНЬ');
      final blocks = preview.scenes[0].blocks;
      expect(blocks.map((b) => b.kind), [
        kScriptBlockAction,
        kScriptBlockRemark,
        kScriptBlockDialogue,
        kScriptBlockDialogue,
      ]);
      expect(blocks[0].text, 'На столе две кружки. За окном дождь.');
      expect(blocks[1].text, '(тихо)');
      expect(blocks[2].character, 'МАША');
      expect(blocks[2].text, 'Привет. Ты рано.');
      expect(blocks[3].character, 'ПЕТЯ');
      expect(blocks[3].text, 'Я не спал всю ночь, думал о тебе.');
      expect(preview.scenes[1].heading, 'ЭКСТ. УЛИЦА — НОЧЬ');
      expect(preview.scenes[1].blocks.single.kind, kScriptBlockAction);
      expect(preview.dialogueCount, 2);
    });

    test('cp1251 декодируется в кириллицу', () {
      const sample = 'ИНТ. ДОМ\n\nЁЖ\nПривет, ёжик!';
      final decoded = decodeScriptText(_encodeCp1251(sample));
      expect(decoded, sample);
      final preview = ScriptImportService.parseText(decoded, 'cp1251.txt');
      expect(preview.scenes.single.heading, 'ИНТ. ДОМ');
    });
  });

  group('FDX', () {
    test('типы абзацев, сущности XML, диалоги с персонажем', () async {
      final preview =
          ScriptImportService.parseFdx(await _readFixture('script-sample.fdx'), 'script-sample.fdx');
      expect(preview.scenes, hasLength(1));
      final blocks = preview.scenes.single.blocks;
      expect(blocks.map((b) => b.kind), [
        kScriptBlockAction,
        kScriptBlockRemark,
        kScriptBlockDialogue,
        kScriptBlockRemark,
      ]);
      expect(blocks[0].text, contains('"Стой"'));
      expect(blocks[1].text, '(испуганно)');
      expect(blocks[2].character, 'АННА');
      expect(blocks[2].text, 'Кто здесь?');
      expect(blocks[3].text, 'CUT TO:');
    });

    test('не-FDX текст отклоняется с понятной ошибкой', () {
      expect(() => ScriptImportService.parseFdx('<x/>', 'bad.fdx'),
          throwsA(isA<FormatException>()));
    });
  });

  group('DOCX', () {
    test('стиль Heading1 — сцена, абзацы — блоки по эвристикам', () async {
      final bytes = await File('test/fixtures/script-sample.docx').readAsBytes();
      final preview = ScriptImportService.parseDocxBytes(bytes, 'script-sample.docx');
      expect(preview.scenes, hasLength(1));
      expect(preview.scenes.single.heading, 'ИНТ. ОФИС — ДЕНЬ');
      final blocks = preview.scenes.single.blocks;
      expect(blocks.map((b) => b.kind),
          [kScriptBlockAction, kScriptBlockDialogue]);
      expect(blocks[1].character, 'ОЛЕГ');
      expect(blocks[1].text, 'Отчёт готов.');
    });

    test('мусор вместо DOCX отклоняется, а не роняет загрузку', () {
      expect(() => ScriptImportService.parseDocxBytes([1, 2, 3], 'bad.docx'),
          throwsA(isA<FormatException>()));
    });
  });

  group('KITSP', () {
    test('SQLite-проект: сцены, реплики склеены, титул в описании', () async {
      final bytes =
          await File('test/fixtures/script-sample.kitsp').readAsBytes();
      final preview =
          ScriptImportService.parseKitspBytes(bytes, 'script-sample.kitsp');
      expect(preview.scenes, hasLength(2));
      expect(preview.scenes[0].heading, 'ИНТ. КУХНЯ — ДЕНЬ');
      expect(preview.scenes[0].description, contains('Автор: Автор Тест'));
      final blocks = preview.scenes[0].blocks;
      expect(blocks.map((b) => b.kind), [
        kScriptBlockAction,
        kScriptBlockRemark,
        kScriptBlockDialogue,
        kScriptBlockDialogue,
      ]);
      expect(blocks[2].character, 'МАША');
      expect(blocks[3].character, 'ПЕТЯ');
      expect(blocks[3].text, 'Я не спал всю ночь, думал о тебе.');
      expect(preview.scenes[1].heading, 'ЭКСТ. УЛИЦА — НОЧЬ');
    });

    test('не-SQLite файл отклоняется с понятной ошибкой', () {
      expect(
        () => ScriptImportService.parseKitspBytes(
            [1, 2, 3, 4], 'bad.kitsp'),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('KIT Scenarist'))),
      );
    });
  });

  test('пустой текст не считается сценарием', () {
    expect(() => ScriptImportService.parseText('  \n\n ', 'empty.txt'),
        throwsA(isA<FormatException>()));
  });

  group('применение в проект', () {
    test('append парными сценами, один undo, повторный импорт без коллизий id',
        () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final ctrl = c.read(shotControllerProvider.notifier);
      expect(c.read(shotControllerProvider).scenes, hasLength(1));

      final preview = ScriptImportService.parseText(
          await _readFixture('script-sample.txt'), 'script-sample.txt');
      ctrl.importScriptScenes(preview.scenes);

      final after = c.read(shotControllerProvider);
      expect(after.scenes, hasLength(3));
      expect(after.scriptScenes, hasLength(3));
      expect(
        after.scriptScenes.map((s) => s.id).toSet(),
        after.scenes.map((s) => s.id).toSet(),
        reason: 'каждая сцена проекта имеет парную сцену сценария',
      );
      expect(after.currentSceneId, preview.scenes.first.id);
      expect(c.read(undoManagerProvider).undoStack, hasLength(1),
          reason: 'весь импорт — один шаг undo');

      // Повторный импорт тех же данных: id не сталкиваются.
      ctrl.importScriptScenes(preview.scenes);
      final again = c.read(shotControllerProvider);
      expect(again.scenes, hasLength(5));
      expect(again.scenes.map((s) => s.id).toSet(), hasLength(5));

      c.read(undoManagerProvider.notifier).undo();
      expect(c.read(shotControllerProvider).scenes, hasLength(3));
    });
  });
}
