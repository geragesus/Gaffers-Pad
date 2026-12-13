/// Самопроверка при запуске: чистые проверки без WebView/loopback проходят.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/self_test.dart';

void main() {
  test('runStartupSelfTest без платформенных проверок: все пункты успешны', () async {
    final results = await runStartupSelfTest(
      checkWebView: false,
      checkLoopback: false,
    );
    expect(results.length, 4);
    expect(results.every((r) => r.ok), isTrue,
        reason: results.map((r) => '${r.name}: ${r.detail}').join('\n'));
  });

  test('loopback-проверка при включении проходит на 127.0.0.1', () async {
    final results = await runStartupSelfTest(
      checkWebView: false,
      checkLoopback: true,
    );
    final server = results.firstWhere((r) => r.name.contains('сервер'));
    expect(server.ok, isTrue, reason: server.detail);
  });
}
