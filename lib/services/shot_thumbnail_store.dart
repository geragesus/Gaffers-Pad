/// Миниатюры кадров (Шаг 6): кэш PNG по сигнатуре кадра.
/// Сигнатура = FNV-1a от снимка кадра (sceneState + точки камеры + формат):
/// изменилась сцена кадра или камера — изменился ключ, старая миниатюра
/// не показывается. Захват выполняет 3D-вид (WebView), здесь только хранение.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/project/shot.dart';

/// FNV-1a (32 бита) в hex. Детерминирован между запусками
/// (в отличие от [String.hashCode]).
String fnv1aHex(String input) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// Сигнатура миниатюры кадра по его снимку сцены и параметрам камеры.
String shotThumbnailSignature(Shot shot) {
  final material = StringBuffer()
    ..write('v1|${shot.id}|${shot.format}|${shot.miseStart}|'
        '${shot.durationSeconds}|${shot.type}|')
    ..write(jsonEncode(shot.cameraPoints.map((p) => p.toJson()).toList()))
    ..write('|')
    ..write(jsonEncode(shot.sceneState.toJson()));
  return fnv1aHex(material.toString());
}

/// Файловый кэш миниатюр: `<dir>/<shotId>_<signature>.png`.
class ShotThumbnailStore {
  final Directory dir;

  const ShotThumbnailStore(this.dir);

  File fileFor(String shotId, String signature) {
    final safeId = shotId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return File('${dir.path}/${safeId}_$signature.png');
  }

  Future<Uint8List?> load(String shotId, String signature) async {
    final file = fileFor(shotId, signature);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  /// Атомарная запись: temp + rename (как в сериализаторе проекта).
  /// Кэш ограничен: при >200 файлов самые старые удаляются (аудит лагов:
  /// сигнатуры плодят файлы при каждой правке сцены).
  Future<void> save(String shotId, String signature, Uint8List bytes) async {
    await dir.create(recursive: true);
    final file = fileFor(shotId, signature);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
    try {
      final files = dir.listSync().whereType<File>().toList();
      if (files.length > 200) {
        final withTime = [
          for (final f in files) (f, f.statSync().modified),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
        for (final (f, _) in withTime.take(files.length - 200)) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    } catch (_) {
      // Прунинг — best effort, запись уже выполнена.
    }
  }
}

/// Каталог кэша в application cache: переживает перезапуск.
final shotThumbnailStoreProvider = FutureProvider<ShotThumbnailStore>((ref) async {
  final base = await getApplicationCacheDirectory();
  final dir = Directory('${base.path}/shot_thumbnails');
  await dir.create(recursive: true);
  return ShotThumbnailStore(dir);
});

/// Инкрементируется после каждой успешной записи миниатюры —
/// виджеты ленты перечитывают кэш.
final shotThumbnailTickProvider = StateProvider<int>((ref) => 0);

/// Декодировать dataURL из WebView (`data:image/png;base64,…`) в байты PNG.
Uint8List? decodePngDataUrl(String? dataUrl) {
  const prefix = 'data:image/png;base64,';
  if (dataUrl == null || !dataUrl.startsWith(prefix)) return null;
  try {
    return base64Decode(dataUrl.substring(prefix.length));
  } on FormatException {
    return null;
  }
}
