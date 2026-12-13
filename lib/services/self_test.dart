import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../models/scene_objects/actor_path.dart' show sampleActorPath;
import '../models/scene_state.dart';
import 'example_project.dart';
import 'project_migration.dart';

/// Результат одной проверки самопроверки при запуске.
class SelfTestResult {
  final String name;
  final bool ok;
  final String detail;

  const SelfTestResult(this.name, this.ok, this.detail);
}

/// Запуск проверок целостности приложения при открытии.
/// Возвращает список результатов; исключения внутри проверок превращаются
/// в неуспешные пункты, а не в падение приложения.
Future<List<SelfTestResult>> runStartupSelfTest({
  bool checkWebView = true,
  bool checkLoopback = true,
}) async {
  final results = <SelfTestResult>[];

  SelfTestResult run(String name, SelfTestResult Function() body) {
    try {
      return body();
    } catch (e) {
      return SelfTestResult(name, false, 'Ошибка: $e');
    }
  }

  // 1) Сцена: JSON round-trip примера.
  results.add(run('Сцена: сохранение и чтение примера', () {
    final scene = buildExampleProject();
    final back = SceneState.fromJson(scene.toJson());
    final ok = back.walls.length == scene.walls.length &&
        back.actors.length == scene.actors.length &&
        back.fixtures.length == scene.fixtures.length;
    return SelfTestResult(
        'Сцена: сохранение и чтение примера',
        ok,
        ok
            ? 'стен ${back.walls.length}, актёров ${back.actors.length}, маршрутов ${back.actorPaths.length}'
            : 'число объектов не совпало после round-trip');
  }));

  // 2) Миграция v1 -> v2 -> структура.
  results.add(run('Миграция проекта v1 → v2', () {
    final scene = buildExampleProject();
    final structure = buildExampleStructure(scene);
    final v2 = buildV2(
        sceneJson: scene.toJson(),
        structureJson: structure,
        cameraPointsAreLocal: true);
    final back = structureFromV2(v2);
    final scenes = back['scenes'] as List;
    final shots = (scenes.first as Map)['shots'] as List;
    final ok = shots.length == 3;
    return SelfTestResult('Миграция проекта v1 → v2', ok,
        ok ? 'кадров после миграции: ${shots.length}' : 'кадры потеряны');
  }));

  // 3) Математика маршрутов и камеры.
  results.add(run('Математика анимации (пути, FOV)', () {
    final example = buildExampleProject();
    final path = example.pathForActor('example-actor-f');
    final sample = path == null ? null : sampleActorPath(path, 0);
    final cam = example.cameras.first;
    final ok = sample != null &&
        cam.fieldOfView > 40 &&
        cam.fieldOfView < 80 &&
        cam.verticalFieldOfView < cam.fieldOfView;
    return SelfTestResult(
        'Математика анимации (пути, FOV)',
        ok,
        ok
            ? 'FOV камеры кадра ${cam.fieldOfView.toStringAsFixed(1)}°, путь актёра сэмплируется'
            : 'сэмпл пути или FOV вне ожиданий');
  }));

  // 4) Траектория камеры.
  results.add(run('Траектория камеры: сэмпл по точкам', () {
    final example = buildExampleProject();
    final structure = buildExampleStructure(example);
    final shots = ((structure['scenes'] as List).first as Map)['shots'] as List;
    final second = shots[1] as Map;
    final points = (second['cameraPoints'] as List)
        .map((e) => e as Map<String, dynamic>)
        .toList();
    final ok = points.length == 2 &&
        ((points[0]['time'] as num) == 0) &&
        ((points[1]['time'] as num) == 2);
    return SelfTestResult('Траектория камеры: сэмпл по точкам', ok,
        ok ? 'локальные ключи кадра 2: 0 с и 2 с' : 'ключи камеры примера неожиданны');
  }));

  if (checkWebView) {
    try {
      final version = await WebviewController.getWebViewVersion();
      results.add(SelfTestResult(
        'WebView2 Runtime',
        version != null,
        version != null
            ? 'установлен, версия $version'
            : 'не найден — 3D-вид недоступен, установите Microsoft Edge WebView2 Runtime',
      ));
    } catch (e) {
      results.add(SelfTestResult('WebView2 Runtime', false, 'Ошибка проверки: $e'));
    }
  }

  if (checkLoopback) {
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      await server.close(force: true);
      results.add(SelfTestResult(
          'Локальный сервер 3D (127.0.0.1)', true, 'порт $port свободен и слушается'));
    } catch (e) {
      results.add(SelfTestResult(
          'Локальный сервер 3D (127.0.0.1)', false, 'Ошибка привязки: $e'));
    }
  }

  return results;
}

/// Автоматический запуск один раз при открытии приложения (кэшируется провайдером).
final startupSelfTestProvider = FutureProvider<List<SelfTestResult>>(
  (ref) => runStartupSelfTest(),
);
