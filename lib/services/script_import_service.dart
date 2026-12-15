/// Импорт сценария из файлов (Фаза 2, шаг 2.4): TXT, FDX (Final Draft),
/// DOCX (Word). Парсеры чистые и тестируемые; результат — предпросмотр
/// ([ScriptImportPreview]), проект меняется только после подтверждения
/// в UI: сцены добавляются в конец проекта одним шагом undo.
///
/// TXT разбирается эвристиками экранного формата: заголовки ИНТ./ЭКСТ.,
/// реплики по имени персонажа капсом, действия абзацами. DOCX-абзацы без
/// стилей идут через те же эвристики; заголовки DOCX (стиль Heading*)
/// распознаются явно. FDX использует типы Paragraph напрямую.
/// Зависимостей не добавляем: FDX — регулярный разбор XML, DOCX —
/// минимальный ZIP-ридер поверх ZLibCodec (вход word/document.xml).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/project/script_scene.dart';
import 'sqlite_reader.dart';

/// Результат разбора файла сценария — то, что показывает предпросмотр.
class ScriptImportPreview {
  final String sourceName;
  final List<ScriptScene> scenes;

  const ScriptImportPreview({required this.sourceName, required this.scenes});

  int get blockCount => scenes.fold(0, (sum, s) => sum + s.blocks.length);

  int get dialogueCount => scenes.fold(
      0,
      (sum, s) =>
          sum + s.blocks.where((b) => b.kind == kScriptBlockDialogue).length);
}

/// Строитель сцен по строкам/типизированным абзацам (общий для TXT и DOCX).
class _ScriptBuilder {
  static final _headingRe = RegExp(
      r'^\s*(ИНТ\.|ЭКСТ\.|ВНУТР\.|НАРУЖ\.|INT\.|EXT\.)',
      caseSensitive: false);

  final _uuid = const Uuid();
  final List<ScriptScene> _scenes = [];
  String? _heading;
  List<ScriptBlock> _blocks = [];
  bool _started = false;
  String? _pendingCharacter;
  String? _pendingParen;
  int? _openIndex;

  void _ensureScene() {
    if (!_started) {
      _started = true;
      _heading ??= 'Сцена ${_scenes.length + 1}';
    }
  }

  void _flushScene() {
    if (_started) {
      _scenes.add(ScriptScene(
        id: _uuid.v4(),
        heading: _heading ?? 'Сцена ${_scenes.length + 1}',
        order: _scenes.length,
        blocks: _blocks,
      ));
    }
    _started = false;
    _heading = null;
    _blocks = [];
    _pendingCharacter = null;
    _pendingParen = null;
    _openIndex = null;
  }

  List<ScriptScene> finish() {
    _flushScene();
    return _scenes;
  }

  void newScene(String heading) {
    _flushScene();
    _started = true;
    _heading = heading.trim().replaceAll(RegExp(r'\s+'), ' ');
    _openIndex = null;
  }

  void _addBlock(String kind, String character, String text) {
    _ensureScene();
    _blocks = [
      ..._blocks,
      ScriptBlock(
        id: _uuid.v4(),
        kind: kind,
        character: character,
        text: text.trim(),
        order: _blocks.length,
      ),
    ];
    _openIndex = _blocks.length - 1;
  }

  void blank() {
    _pendingCharacter = null;
    _pendingParen = null;
    _openIndex = null;
  }

  void parenthetical(String text) {
    _addBlock(kScriptBlockRemark, '', text);
    _openIndex = null;
  }

  /// Строка, похожая на имя персонажа перед репликой: коротко, капсом,
  /// без конца предложения. Эвристика — предпросмотр показывает результат.
  bool _isCue(String line) {
    if (line.length > 32) return false;
    if (line.endsWith('.') ||
        line.endsWith(',') ||
        line.endsWith('!') ||
        line.endsWith('?') ||
        line.endsWith(';')) {
      return false;
    }
    final words =
        line.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty || words.length > 3) return false;
    final letters =
        line.replaceAll(RegExp(r'[^A-Za-zА-Яа-яЁё]'), '');
    if (letters.isEmpty) return false;
    return letters.toUpperCase() == letters && letters != letters.toLowerCase();
  }

  void _emitDialogue(String line) {
    final character = _pendingCharacter!;
    _pendingCharacter = null;
    if (_pendingParen != null) {
      final paren = _pendingParen!;
      _pendingParen = null;
      _addBlock(kScriptBlockRemark, '', paren);
    }
    _addBlock(kScriptBlockDialogue, character, line);
  }

  /// Одна строка текста (TXT или DOCX без стиля заголовка).
  void feedLine(String raw) {
    final line = raw.trim();
    if (line.isEmpty) {
      blank();
      return;
    }
    if (_headingRe.hasMatch(line)) {
      newScene(line);
      return;
    }
    if (line.startsWith('(') && line.endsWith(')')) {
      parenthetical(line);
      return;
    }
    if (_pendingCharacter != null && !_isCue(line)) {
      _emitDialogue(line);
      return;
    }
    if (_isCue(line)) {
      var cue = line;
      final parenAt = line.indexOf('(');
      if (parenAt > 0) {
        _pendingParen = line.substring(parenAt).trim();
        cue = line.substring(0, parenAt).trim();
      } else {
        _pendingParen = null;
      }
      _pendingCharacter = cue.replaceAll(RegExp(r'[:\s]+$'), '');
      _openIndex = null;
      return;
    }
    if (_openIndex != null) {
      final block = _blocks[_openIndex!];
      _blocks[_openIndex!] = block.copyWith(text: '${block.text} $line');
      return;
    }
    _addBlock(kScriptBlockAction, '', line);
  }

  /// Типизированный абзац FDX.
  void feedTyped(String type, String text) {
    final value = text.trim();
    if (value.isEmpty) return;
    switch (type) {
      case 'Scene Heading':
        newScene(value);
      case 'Action':
        blank();
        _addBlock(kScriptBlockAction, '', value);
        _openIndex = null;
      case 'Character':
        _pendingCharacter = value.replaceAll(RegExp(r'[:\s]+$'), '');
        _pendingParen = null;
        _openIndex = null;
      case 'Parenthetical':
        parenthetical(value.startsWith('(') ? value : '($value)');
      case 'Dialogue':
        if (_pendingCharacter == null) {
          _addBlock(kScriptBlockDialogue, '', value);
        } else {
          _emitDialogue(value);
        }
        _openIndex = null;
      case 'Transition':
        blank();
        _addBlock(kScriptBlockRemark, '', value);
        _openIndex = null;
      default:
        break; // Shot, Cast List и прочие типы в сценарий не попадают.
    }
  }
}

String _unescapeXml(String text) => text
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|\d+);'), (m) {
      final group = m.group(1)!;
      final code = group.startsWith('x')
          ? int.parse(group.substring(1), radix: 16)
          : int.parse(group);
      return String.fromCharCode(code);
    })
    .replaceAll('&amp;', '&');

String _stripTags(String text) =>
    text.replaceAll(RegExp(r'<[^>]+>'), '');

const _cp1251Special = <int, int>{
  0xA0: 0x20, // NBSP
  0xA8: 0x0401, // Ё
  0xB8: 0x0451, // ё
  0xAB: 0x00AB,
  0xBB: 0x00BB,
  0x96: 0x2013,
  0x97: 0x2014,
  0x84: 0x201E,
  0x93: 0x201C,
  0x94: 0x201D,
  0x85: 0x2026,
};

String _decodeCp1251(List<int> bytes) {
  final out = StringBuffer();
  for (final byte in bytes) {
    if (byte < 0x80) {
      out.writeCharCode(byte);
    } else if (byte >= 0xC0) {
      // 0xC0–0xDF → А–Я (U+0410–U+042F), 0xE0–0xFF → а–я (U+0430–U+044F):
      // единый сдвиг +0x350.
      out.writeCharCode(byte + 0x350);
    } else {
      out.writeCharCode(_cp1251Special[byte] ?? 0xFFFD);
    }
  }
  return out.toString();
}

/// Декодировать текст сценария: сперва строгий UTF-8, затем windows-1251
/// (частый случай для русскоязычных .txt).
String decodeScriptText(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return _decodeCp1251(bytes);
  }
}

String _decodeXmlBytes(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Редкий случай: document.xml не в UTF-8 — символы по байтам.
    return String.fromCharCodes(bytes);
  }
}

Uint8List _docxDocumentXml(List<int> bytes) {
  final data = Uint8List.fromList(bytes);
  final view = ByteData.sublistView(data);
  int u16(int o) => view.getUint16(o, Endian.little);
  int u32(int o) => view.getUint32(o, Endian.little);

  var eocd = -1;
  final scanFrom = (data.length - 66000).clamp(0, data.length);
  for (var i = data.length - 22; i >= scanFrom && i >= 0; i--) {
    if (u32(i) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) {
    throw const FormatException('Файл DOCX повреждён: не найден конец архива.');
  }
  var pos = u32(eocd + 16);
  while (pos + 46 <= data.length && u32(pos) == 0x02014b50) {
    final method = u16(pos + 10);
    final compSize = u32(pos + 20);
    final nameLen = u16(pos + 28);
    final extraLen = u16(pos + 30);
    final commentLen = u16(pos + 32);
    final localOffset = u32(pos + 42);
    final name = ascii.decode(data.sublist(pos + 46, pos + 46 + nameLen));
    if (name == 'word/document.xml') {
      if (localOffset + 30 > data.length ||
          u32(localOffset) != 0x04034b50) {
        throw const FormatException('Файл DOCX повреждён: заголовок записи.');
      }
      final dataStart = localOffset +
          30 +
          u16(localOffset + 26) +
          u16(localOffset + 28);
      if (dataStart + compSize > data.length) {
        throw const FormatException('Файл DOCX обрезан: нет данных документа.');
      }
      final comp = data.sublist(dataStart, dataStart + compSize);
      if (method == 0) return comp;
      if (method == 8) {
        return Uint8List.fromList(ZLibCodec(raw: true).decode(comp));
      }
      throw FormatException('Неподдерживаемое сжатие DOCX: $method.');
    }
    pos += 46 + nameLen + extraLen + commentLen;
  }
  throw const FormatException('В DOCX не найден word/document.xml.');
}

/// Парсеры сценариев + точка входа по расширению файла.
class ScriptImportService {
  static ScriptImportPreview parseLines(List<String> lines, String sourceName) {
    final builder = _ScriptBuilder();
    for (final line in lines) {
      builder.feedLine(line);
    }
    final scenes = builder.finish();
    if (scenes.isEmpty) {
      throw const FormatException('В файле не найдено сцен и блоков сценария.');
    }
    return ScriptImportPreview(sourceName: sourceName, scenes: scenes);
  }

  static ScriptImportPreview parseText(String text, String sourceName) =>
      parseLines(text.split(RegExp(r'\r\n|\r|\n')), sourceName);

  static ScriptImportPreview parseFdx(String xmlText, String sourceName) {
    final builder = _ScriptBuilder();
    final paragraphRe = RegExp(
        r'<Paragraph[^>]*\bType="([^"]+)"[^>]*>(.*?)</Paragraph>',
        dotAll: true);
    final textRe = RegExp(r'<Text[^>]*>(.*?)</Text>', dotAll: true);
    var found = false;
    for (final match in paragraphRe.allMatches(xmlText)) {
      final type = match.group(1)!;
      final body = match.group(2)!;
      final text = _unescapeXml(
              textRe.allMatches(body).map((m) => _stripTags(m.group(1)!)).join())
          .trim();
      if (text.isEmpty) continue;
      found = true;
      builder.feedTyped(type, text);
    }
    if (!found) {
      throw const FormatException(
          'В файле FDX не найдены абзацы сценария (Paragraph).');
    }
    final scenes = builder.finish();
    if (scenes.isEmpty) {
      throw const FormatException('В файле FDX не найдено сцен.');
    }
    return ScriptImportPreview(sourceName: sourceName, scenes: scenes);
  }

  static ScriptImportPreview parseDocxBytes(
      List<int> bytes, String sourceName) {
    final xmlBytes = _docxDocumentXml(bytes);
    final xml = _decodeXmlBytes(xmlBytes);
    final builder = _ScriptBuilder();
    final paragraphRe = RegExp(r'<w:p(?:\s[^>]*)?>(.*?)</w:p>', dotAll: true);
    final styleRe = RegExp(r'w:pStyle[^>]*w:val="([^"]+)"');
    final runRe = RegExp(r'<w:t(?:\s[^>]*)?>(.*?)</w:t>', dotAll: true);
    var paragraphs = 0;
    for (final match in paragraphRe.allMatches(xml)) {
      final body = match.group(1)!;
      final text = _unescapeXml(
              runRe.allMatches(body).map((m) => m.group(1)!).join())
          .replaceAll('\u00A0', ' ')
          .trim();
      final style = styleRe.firstMatch(body)?.group(1)?.toLowerCase() ?? '';
      final isHeading = style.contains('heading') || style.contains('title');
      if (isHeading && text.isNotEmpty) {
        builder.newScene(text);
      } else if (text.isEmpty) {
        builder.blank();
      } else {
        builder.feedLine(text);
      }
      paragraphs++;
    }
    if (paragraphs == 0) {
      throw const FormatException('В DOCX не найдено абзацев текста.');
    }
    final scenes = builder.finish();
    if (scenes.isEmpty) {
      throw const FormatException('В DOCX не найдено сцен и блоков сценария.');
    }
    return ScriptImportPreview(sourceName: sourceName, scenes: scenes);
  }

  /// Проект KIT Scenarist (.kitsp): SQLite, сценарий — XML в таблице
  /// scenario (текст, черновик is_draft=0 предпочтителен), титульные данные —
  /// scenario_data. Блоки: scene_heading/character/dialog/parenthetical/
  /// action/transition/note/scene_description; папки и титульные блоки
  /// пропускаем (титул идёт из scenario_data в описание первой сцены).
  static ScriptImportPreview parseKitspBytes(
      List<int> bytes, String sourceName) {
    const magic = 'SQLite format 3\u0000';
    final header = bytes.length >= 16
        ? utf8.decode(bytes.sublist(0, 16), allowMalformed: true)
        : '';
    if (header != magic) {
      throw const FormatException(
          'Файл не является проектом KIT Scenarist (.kitsp): '
          'отсутствует сигнатура SQLite.');
    }
    final tmp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}gaffer_kitsp_'
        '${DateTime.now().microsecondsSinceEpoch}.kitsp');
    tmp.writeAsBytesSync(bytes, flush: true);
    try {
      List<Map<String, Object?>> query(String sql) {
        try {
          return MiniSqlite.queryAll(tmp.path, sql);
        } on FormatException {
          return const [];
        }
      }

      var rows = query('SELECT text FROM scenario WHERE is_draft = 0');
      if (rows.isEmpty) rows = query('SELECT text FROM scenario');
      String? xml;
      for (final r in rows) {
        final t = r['text']?.toString();
        if (t != null && t.trim().isNotEmpty) {
          xml = t;
          break;
        }
      }
      if (xml == null) {
        throw const FormatException(
            'В проекте .kitsp не найден текст сценария (таблица scenario пуста).');
      }

      final titleLines = <String>[];
      const titleKeys = {
        'name': 'Название',
        'genre': 'Жанр',
        'author': 'Автор',
        'additional_info': 'Доп. информация',
        'year': 'Год',
        'contacts': 'Контакты',
        'logline': 'Логлайн',
        'synopsis': 'Синопсис',
      };
      final dataRows =
          query('SELECT data_name, data_value FROM scenario_data');
      final values = {
        for (final r in dataRows)
          r['data_name']?.toString(): r['data_value']?.toString(),
      };
      for (final e in titleKeys.entries) {
        final v = values[e.key]?.trim() ?? '';
        if (v.isNotEmpty) titleLines.add('${e.value}: $v');
      }

      final builder = _ScriptBuilder();
      // Только известные имена блоков: иначе внешняя обёртка <scenario>
      // съедается одним матчем с содержимым.
      final blockRe = RegExp(
          r'<(scene_heading|time_and_place|scene_characters|action|character|parenthetical|dialog|transition|note|title_header|title|noprintable_text|folder_header|folder_footer|scene_description|lyrics|undefined)(\s[^>]*)?>(.*?)</\1>',
          dotAll: true);
      var dialogBuffer = <String>[];
      void flushDialog() {
        if (dialogBuffer.isNotEmpty) {
          builder.feedTyped('Dialogue', dialogBuffer.join(' '));
          dialogBuffer = [];
        }
      }

      for (final m in blockRe.allMatches(xml)) {
        final name = m.group(1)!;
        final text = _kitTextOf(m.group(3) ?? '');
        switch (name) {
          case 'scene_heading' || 'time_and_place':
            flushDialog();
            builder.feedTyped('Scene Heading', text);
          case 'character':
            flushDialog();
            builder.feedTyped('Character', text);
          case 'dialog':
            if (text.isNotEmpty) dialogBuffer.add(text);
          case 'parenthetical' || 'note' || 'lyrics':
            flushDialog();
            builder.feedTyped('Parenthetical', text);
          case 'action' || 'scene_characters' || 'undefined':
            flushDialog();
            builder.feedTyped('Action', text);
          case 'transition':
            flushDialog();
            builder.feedTyped('Transition', text);
          case 'scene_description':
            flushDialog();
            builder.feedTyped('Parenthetical', text);
          default:
            break; // folder_*, title*, splitter_*, noprintable_text
        }
      }
      flushDialog();

      var scenes = builder.finish();
      if (scenes.isEmpty) {
        throw const FormatException(
            'В проекте .kitsp не найдено сцен и блоков сценария.');
      }
      if (titleLines.isNotEmpty) {
        final first = scenes.first;
        scenes = [
          first.copyWith(
            description: [
              ...titleLines,
              if (first.description.isNotEmpty) first.description,
            ].join('\n'),
          ),
          ...scenes.skip(1),
        ];
      }
      return ScriptImportPreview(sourceName: sourceName, scenes: scenes);
    } finally {
      try {
        tmp.deleteSync();
      } catch (_) {}
    }
  }

  static String _kitTextOf(String inner) {
    final parts = RegExp(r'<v>(.*?)</v>', dotAll: true)
        .allMatches(inner)
        .map((m) => m.group(1)!)
        .toList();
    final joined = parts.isEmpty ? _stripTags(inner) : parts.join('');
    return _unescapeXml(joined).replaceAll('\u2029', '\n').trim();
  }

  static Future<ScriptImportPreview> parseFile(File file) async {
    final name = file.uri.pathSegments.last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    final bytes = await file.readAsBytes();
    switch (ext) {
      case 'txt':
        return parseText(decodeScriptText(bytes), name);
      case 'fdx':
        return parseFdx(decodeScriptText(bytes), name);
      case 'docx':
        return parseDocxBytes(bytes, name);
      case 'kitsp':
        return parseKitspBytes(bytes, name);
      default:
        throw FormatException(
            'Неподдерживаемый формат файла сценария: .$ext (нужны txt, fdx или docx).');
    }
  }
}
