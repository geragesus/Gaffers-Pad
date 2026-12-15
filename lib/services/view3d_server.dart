import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Локальный HTTP-сервер для 3D-вида (Этап 3б): раздаёт ассеты
/// `assets/web3d/` только на 127.0.0.1. Виртуальный хост WebView2 в плагине
/// отдавал index.html, но не подресурсы (three.js) — проверено в Этапе 3а.
///
/// Сервер общий на всё приложение: стартует один раз, живёт до выхода.
class View3dServer {
  View3dServer._();

  static const _files = [
    'index.html',
    'three.module.js',
    'three.core.js',
    'fly_math.js',
    'addons/controls/OrbitControls.js',
    'addons/loaders/GLTFLoader.js',
    'addons/utils/BufferGeometryUtils.js',
    'addons/utils/SkeletonUtils.js',
    'addons/libs/meshopt_decoder.module.js',
    'addons/environments/RoomEnvironment.js',
    'addons/controls/TransformControls.js',
    'models/mannequin_m.glb',
    'models/mannequin_f.glb',
  ];

  static Future<int>? _portFuture;

  /// URL страницы 3D-вида; первый вызов извлекает ассеты во временную папку.
  static Future<String> pageUrl() async {
    _portFuture ??= _start();
    final port = await _portFuture!;
    return 'http://127.0.0.1:$port/index.html';
  }

  static Future<int> _start() async {
    final dir = Directory('${Directory.systemTemp.path}\\gafferspad_web3d');
    await dir.create(recursive: true);
    for (final rel in _files) {
      final data = await rootBundle.load('assets/web3d/$rel');
      final file = File('${dir.path}\\$rel');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    }

    // Модели каталога паков (Фаза 3): пути GLB — из манифестов
    // (models/catalog/<stem>.glb у фильм-пака, подкаталоги у городского);
    // отсутствие индекса/файлов сервер не роняет (каталог опционален).
    try {
      final indexJson =
          await rootBundle.loadString('assets/catalog/index.json');
      final stems =
          ((jsonDecode(indexJson) as Map<String, dynamic>)['stems'] as List? ??
                  [])
              .cast<String>();
      for (final stem in stems) {
        String rel = 'models/catalog/$stem.glb';
        try {
          final manifestRaw =
              await rootBundle.loadString('assets/catalog/$stem.json');
          final glb = (jsonDecode(manifestRaw)
              as Map<String, dynamic>)['glb'] as String?;
          if (glb != null && glb.isNotEmpty) rel = glb;
        } catch (_) {}
        final data = await rootBundle.load('assets/web3d/$rel');
        final file = File('${dir.path}\\$rel');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      }
    } catch (_) {
      // Каталог необязателен: без него 3D работает на процедурных моделях.
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      try {
        if (req.uri.pathSegments.contains('..')) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        final rel = req.uri.pathSegments.isEmpty
            ? 'index.html'
            : req.uri.pathSegments.join('/');
        final file = File('${dir.path}\\$rel');
        if (!await file.exists()) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        const mime = {
          '.html': 'text/html; charset=utf-8',
          '.js': 'text/javascript; charset=utf-8',
          '.glb': 'model/gltf-binary',
        };
        final dot = rel.lastIndexOf('.');
        final ext = dot >= 0 ? rel.substring(dot).toLowerCase() : '';
        req.response.headers
            .set('Content-Type', mime[ext] ?? 'application/octet-stream');
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        await req.response.addStream(file.openRead());
        await req.response.close();
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });
    return server.port;
  }
}
