/// Автоматизация приложения для тестов без мыши (MCP-подобное управление):
/// включается только при GAFFER_AUTOMATION=1 или флаге --automation.
/// Поднимает HTTP-сервер на 127.0.0.1 (случайный порт, файл с портом —
/// %TEMP%\gafferspad_automation.json) с белым списком действий:
/// статус, разделы, кадры, импорт/сборка сценария, экспорт PDF, скриншот
/// (RepaintBoundary в PNG-файл), выход. Фокус и мышь пользователя не трогаем:
/// окно позиционирует внешний лаунчер (tools/automation_smoke.ps1).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/project/shot.dart';
import '../views/app_section.dart';
import '../views/view3d/view3d_widget.dart' show ViewMode, viewModeProvider;
import 'package:uuid/uuid.dart';

import '../models/geometry/dimensions.dart';
import '../models/geometry/point.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/photometric_data.dart';
import '../models/scene_objects/stand.dart';
import 'ai_agent_service.dart';
import 'catalog_service.dart';
import 'setup_templates.dart' show nextSetupPosition;
import 'undo_manager.dart';
import 'animatic_service.dart' show AnimaticCaptureFn, animaticCaptureFnProvider;
import 'director_pdf_exporter.dart';
import 'mise_playback.dart';
import 'project_serializer.dart';
import 'scene_controller.dart';
import 'script_assembly_service.dart';
import 'script_import_service.dart';
import 'shot_controller.dart';
import 'shot_thumbnail_store.dart';

/// Граница для скриншотов автоматизации (вешается в MaterialApp.builder).
final automationBoundaryKey = GlobalKey();

/// Режим автоматизации включён (env GAFFER_AUTOMATION=1 или --automation).
bool automationModeEnabled() =>
    Platform.environment['GAFFER_AUTOMATION'] == '1' ||
    Platform.executableArguments.contains('--automation');

/// Сервер автоматизации: GET /status, POST /action {name, args}.
class AutomationServer {
  final ProviderContainer _ref;
  HttpServer? _server;
  final List<AiChatMessage> _aiHistory = [];

  AutomationServer._(this._ref);

  static Future<AutomationServer> start(ProviderContainer container) async {
    final server = AutomationServer._(container);
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server._server = http;
    http.listen(server._handle);
    final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}gafferspad_automation.json');
    await file.writeAsString(jsonEncode({
      'port': http.port,
      'pid': pid,
      'startedAt': DateTime.now().toIso8601String(),
    }));
    return server;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Map<String, dynamic> _status() {
    final structure = _ref.read(shotControllerProvider);
    final scene = _ref.read(sceneControllerProvider);
    return {
      'ok': true,
      'section': _ref.read(appSectionProvider).name,
      'currentSceneId': structure.currentSceneId,
      'currentSceneName': structure.currentScene?.name,
      'currentShotId': structure.currentShotId,
      'currentShotNumber': structure.currentShot?.number,
      'scenes': structure.scenes.length,
      'shotsTotal':
          structure.scenes.fold<int>(0, (s, e) => s + e.shots.length),
      'fixtures': scene.fixtures.length,
      'actors': scene.actors.length,
      'scriptScenes': structure.scriptScenes.length,
      'characterCards': structure.characterCards.length,
      'ready3dCapture': _ref.read(animaticCaptureFnProvider) != null,
      'projectFile': _ref.read(projectServiceProvider).currentFilePath,
      'aiBaseUrl': AiSettings.fromEnvironment().baseUrl,
      'aiModel': AiSettings.fromEnvironment().model,
      'aiConfigured': AiSettings.fromEnvironment().looksConfigured,
    };
  }

  Future<Map<String, dynamic>> _action(
      String name, Map<String, dynamic> args) async {
    final ctrl = _ref.read(shotControllerProvider.notifier);
    switch (name) {
      case 'setSection':
        final sectionName = args['section']?.toString() ?? '';
        final section = AppSection.values.firstWhere(
          (s) => s.name == sectionName,
          orElse: () => throw StateError('Неизвестный раздел: $sectionName'),
        );
        _ref.read(appSectionProvider.notifier).state = section;
        return {'section': section.name};
      case 'selectShot':
        final shotId = args['shotId']?.toString() ?? '';
        ctrl.switchToShot(shotId);
        final shot = _ref.read(shotControllerProvider).currentShot;
        if (shot != null) {
          _ref.read(misePlaybackProvider.notifier).seek(shot.miseStart);
        }
        return {'currentShotId': _ref.read(shotControllerProvider).currentShotId};
      case 'seekPlayback':
        final t = (args['time'] as num?)?.toDouble() ?? 0;
        _ref.read(misePlaybackProvider.notifier).seek(t);
        return {'time': t};
      case 'openProject':
        final path = args['path']?.toString() ?? '';
        await _ref.read(projectServiceProvider).load(path);
        return _status();
      case 'saveProject':
        final path = args['path']?.toString();
        await _ref.read(projectServiceProvider).save(filePath: path);
        return {'saved': path ?? _ref.read(projectServiceProvider).currentFilePath};
      case 'importScript':
        final path = args['path']?.toString() ?? '';
        final preview = await ScriptImportService.parseFile(File(path));
        ctrl.importScriptScenes(preview.scenes);
        return {
          'scenesImported': preview.scenes.length,
          'blocksImported': preview.blockCount,
        };
      case 'assembleCurrent':
        final structure = _ref.read(shotControllerProvider);
        final script = structure.currentScriptScene;
        if (script == null) {
          throw StateError('Нет текущей сцены сценария для сборки.');
        }
        final paired = structure.scenes
            .where((s) => s.id == script.id)
            .firstOrNull;
        if (paired == null) {
          throw StateError('Парная сцена проекта не найдена.');
        }
        final plan = planScriptAssembly(
          script: script,
          scene: _ref.read(sceneControllerProvider),
          pairedScene: paired,
        );
        ctrl.applyScriptAssembly(script.id, plan);
        return {
          'newShots': plan.newShots.length,
          'newReplicas': plan.newReplicas.length,
          'newActors': plan.newActors.length,
          'skippedDuplicates': plan.skippedDuplicates,
        };
      case 'exportDirectorPdf':
        final path = args['path']?.toString() ?? '';
        final structure = _ref.read(shotControllerProvider);
        final store = await _ref.read(shotThumbnailStoreProvider.future);
        final thumbnails = <String, Uint8List>{};
        final plans = <String, Uint8List>{};
        for (final scene in structure.scenes) {
          for (final shot in scene.shots) {
            final bytes =
                await store.load(shot.id, shotThumbnailSignature(shot));
            if (bytes != null) thumbnails[shot.id] = bytes;
            final planPng = await renderShotPlanPng(shot);
            if (planPng != null) plans[shot.id] = planPng;
          }
        }
        final rows = buildDirectorRows(structure,
            thumbnails: thumbnails, plans: plans);
        final (regular, bold) = await loadDirectorFonts();
        final bytes = await renderDirectorPdf(rows,
            projectTitle: 'Автоматизация', regular: regular, bold: bold);
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
        return {'path': path, 'bytes': bytes.length, 'rows': rows.length};
      case 'screenshot':
        final path = args['path']?.toString() ?? '';
        final ctx = automationBoundaryKey.currentContext;
        if (ctx == null) {
          throw StateError('Граница скриншота не готова.');
        }
        final boundary = ctx.findRenderObject() as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
        return {'path': path, 'bytes': data.buffer.lengthInBytes};
      case 'setViewMode':
        final modeName = args['mode']?.toString() ?? '';
        final mode = ViewMode.values.firstWhere(
          (m) => m.name == modeName,
          orElse: () => throw StateError('Неизвестный режим вида: $modeName'),
        );
        _ref.read(viewModeProvider.notifier).state = mode;
        return {'viewMode': mode.name};
      case 'captureFrame':
        // Повтор при stale-регистрации: виджет 3D мог перемонтироваться
        // между чтением функции и её вызовом — перечитываем провайдер.
        AnimaticCaptureFn? capture;
        for (var attempt = 0; attempt < 4 && capture == null; attempt++) {
          capture = _ref.read(animaticCaptureFnProvider);
          if (capture == null) {
            await Future<void>.delayed(const Duration(milliseconds: 700));
          }
        }
        if (capture == null) {
          throw StateError(
              '3D capture not ready: откройте вид 3D/Оба в раскадровке и дождитесь загрузки.');
        }
        final shotId = args['shotId']?.toString();
        Shot? shot;
        for (final scene in _ref.read(shotControllerProvider).scenes) {
          for (final s in scene.shots) {
            if (s.id == shotId) shot = s;
          }
        }
        shot ??= _ref.read(shotControllerProvider).currentShot;
        shot ??=
            _ref.read(shotControllerProvider).currentScene?.shots.firstOrNull;
        shot ??= _ref
            .read(shotControllerProvider)
            .scenes
            .where((s) => s.shots.isNotEmpty)
            .firstOrNull
            ?.shots
            .firstOrNull;
        if (shot == null) throw StateError('Кадр для захвата не найден.');
        final time = (args['time'] as num?)?.toDouble() ?? shot.miseStart;
        final w = (args['width'] as num?)?.toInt() ?? 320;
        final aspect = shotAspectFromFormat(shot.format);
        final h = (args['height'] as num?)?.toInt() ?? (w / aspect).round();
        Uint8List? bytes;
        for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
          final fn = attempt == 0
              ? capture
              : _ref.read(animaticCaptureFnProvider);
          if (fn == null) break;
          bytes = await fn(
            time: time,
            shot: shot,
            width: w,
            height: h,
            fixturesVisible: true,
          );
          if (bytes == null) {
            await Future<void>.delayed(const Duration(milliseconds: 700));
          }
        }
        if (bytes == null) {
          throw StateError('Захват кадра из 3D вернул null (тайм-аут).');
        }
        final path = args['path']?.toString() ?? '';
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
        return {'path': path, 'bytes': bytes.length};
      case 'placeCatalog':
        final stem = args['stem']?.toString() ?? '';
        final entries =
            _ref.read(catalogEntriesProvider).valueOrNull ?? const [];
        final entry = entries.where((e) => e.stem == stem).firstOrNull;
        if (entry == null) {
          throw StateError('Модель каталога не найдена: $stem');
        }
        final scene = _ref.read(sceneControllerProvider);
        final autoPos = nextSetupPosition(scene);
        final pos = Point(
          (args['x'] as num?)?.toDouble() ?? autoPos.x,
          (args['y'] as num?)?.toDouble() ?? autoPos.y,
        );
        _ref.read(undoManagerProvider.notifier).recordAction(scene);
        if (entry.category == 'stands') {
          final minH = (entry.minHeightMm ?? 800) / 1000;
          final maxH = (entry.maxHeightMm ?? 3000) / 1000;
          final sizeZ =
              entry.sizeMm != null && entry.sizeMm!.length > 2
                  ? entry.sizeMm![2]
                  : 2000.0;
          _ref.read(sceneControllerProvider.notifier).update(
                (s) => s.addStand(Stand(
                  id: const Uuid().v4(),
                  type: 'combo',
                  position: Point(pos.x, pos.y),
                  currentHeight:
                      (sizeZ / 1000).clamp(minH, maxH > minH ? maxH : minH),
                  maxHeight: maxH > minH ? maxH : minH,
                  minHeight: minH,
                  footprint: Dimensions(
                    entry.sizeMm != null && entry.sizeMm!.length > 0
                        ? entry.sizeMm![0] / 1000
                        : 0.8,
                    entry.sizeMm != null && entry.sizeMm!.length > 1
                        ? entry.sizeMm![1] / 1000
                        : 0.8,
                  ),
                  catalogStem: entry.stem,
                )),
              );
        } else {
          final beam = entry.beamAngleDeg ?? 45.0;
          _ref.read(sceneControllerProvider.notifier).update(
                (s) => s.addFixture(Fixture(
                  id: const Uuid().v4(),
                  model: entry.displayName,
                  manufacturer: entry.manufacturer ?? '',
                  position: Point3D(pos.x, pos.y, 2.5),
                  power: entry.category == 'modifiers' ? 0 : 0.8,
                  photometricData: PhotometricData(
                    lumens: entry.lumens ?? 1000,
                    beamAngle: beam,
                    fieldAngle: (beam * 1.8).clamp(10, 170),
                    colorTemperature: entry.cctK ?? 3200,
                  ),
                  catalogStem: entry.stem,
                )),
              );
        }
        return {'placed': entry.stem, 'category': entry.category};
      case 'dismissOnboarding':
        _ref.read(welcomeDismissedProvider.notifier).state = true;
        return {'dismissed': true};
      case 'aiChat':
        final text = args['text']?.toString() ?? '';
        final allowMutating = args['allowMutating'] == true;
        _aiHistory.add(AiChatMessage.user(text));
        final service = AiAgentService(_ref);
        final reply = await service.sendUserMessage(
          _aiHistory,
          confirm: (_) async => allowMutating,
        );
        return {
          'reply': reply.length > 500 ? reply.substring(0, 500) : reply,
          'historySize': _aiHistory.length,
        };
      case 'quit':
        Future<void>.delayed(
            const Duration(milliseconds: 100), () => exit(0));
        return {'quitting': true};
      default:
        throw StateError('Неизвестное действие автоматизации: $name');
    }
  }

  Future<void> _json(HttpRequest req, Map<String, dynamic> body,
      {int status = 200}) async {
    req.response.statusCode = status;
    req.response.headers.set('Content-Type', 'application/json; charset=utf-8');
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.method == 'GET' && req.uri.path == '/status') {
        await _json(req, _status());
        return;
      }
      if (req.method == 'POST' && req.uri.path == '/action') {
        final body = await utf8.decoder.bind(req).join();
        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final result = await _action(
          decoded['name']?.toString() ?? '',
          (decoded['args'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{},
        );
        await _json(req, {'ok': true, ...result});
        return;
      }
      await _json(req, {'ok': false, 'error': 'unknown endpoint'},
          status: 404);
    } catch (e, st) {
      final trace = st.toString().split('\n').take(10).join('\n');
      await _json(req, {'ok': false, 'error': '$e\n$trace'});
    }
  }
}
