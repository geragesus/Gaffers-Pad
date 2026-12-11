import 'dart:io';
import 'package:flutter/material.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

// Этап 3а: прототип WebView2 + three.js. Вне lib/ основного приложения.
void main() => runApp(const MaterialApp(home: ProtoWebView()));

class ProtoWebView extends StatefulWidget {
  const ProtoWebView({super.key});
  @override
  State<ProtoWebView> createState() => _State();
}

class _State extends State<ProtoWebView> {
  final _controller = WebviewController();
  HttpServer? _server;
  String _status = 'Инициализация WebView2…';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final version = await WebviewController.getWebViewVersion();
      if (version == null) {
        setState(() => _status = 'WebView2 Runtime не найден');
        return;
      }
      await _controller.initialize();
      await _controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      // web_content лежит рядом с проектом (dev) или рядом с exe (release-сборка прототипа).
      final exeDir = Directory(Platform.resolvedExecutable).parent;
      final candidates = [
        Directory('web_content'),
        Directory('${exeDir.path}\\web_content'),
        Directory('${exeDir.path}\\..\\..\\..\\web_content'),
      ];
      Directory? folder;
      for (final c in candidates) {
        if (Directory(c.path).existsSync() && File('${c.path}\\index.html').existsSync()) {
          folder = c;
          break;
        }
      }
      if (folder == null) {
        setState(() => _status = 'web_content/index.html не найден. Проверено: ${candidates.map((c) => c.path).join('; ')}');
        return;
      }
      // Локальный HTTP-сервер раздаёт web_content: виртуальный хост WebView2
      // в этом плагине отдавал index.html, но отклонял fetch подресурсов (three.module.js).
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      server.listen((req) async {
        try {
          final rel = req.uri.pathSegments.isEmpty ? 'index.html' : req.uri.pathSegments.join('/');
          final fp = '${folder!.absolute.path}\\$rel';
          final file = File(fp);
          final exists = await file.exists();
          try {
            await File('${folder!.absolute.path}\\proto_server.log')
                .writeAsString('${DateTime.now()} $rel exists=$exists path=$fp\n', mode: FileMode.append);
          } catch (_) {}
          if (!exists) {
          req.response.statusCode = HttpStatus.notFound;
          await req.response.close();
          return;
        }
        const mime = {'.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.glb': 'model/gltf-binary'};
        final ext = rel.substring(rel.lastIndexOf('.')).toLowerCase();
        req.response.headers.set('Content-Type', mime[ext] ?? 'application/octet-stream');
        req.response.headers.set('Access-Control-Allow-Origin', '*');
        await req.response.addStream(file.openRead());
        await req.response.close();
        } catch (e) {
          try { req.response.statusCode = 500; await req.response.close(); } catch (_) {}
        }
      });
      await _controller.loadUrl('http://127.0.0.1:${server.port}/index.html');
      if (mounted) setState(() => _status = 'Загружено: ${folder!.absolute.path}');
    } catch (e) {
      if (mounted) setState(() => _status = 'Ошибка WebView2: $e');
    }
  }

  @override
  void dispose() {
    _server?.close(force: true);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Прототип 3D: WebView2 + three.js')),
      body: Column(children: [
        Container(width: double.infinity, color: Colors.black87, padding: const EdgeInsets.all(8),
          child: Text(_status, style: const TextStyle(color: Colors.white))),
        Expanded(child: _controller.value.isInitialized
            ? Webview(_controller)
            : const Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}
