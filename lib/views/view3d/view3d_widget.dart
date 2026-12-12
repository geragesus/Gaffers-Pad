import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/camera.dart';
import '../../models/scene_state.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';
import '../../services/fly_state.dart';
import '../../services/mise_playback.dart';
import '../../services/occlusion.dart';
import '../../models/scene_objects/actor_path.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../services/view3d_scene_export.dart';
import '../../services/view3d_server.dart';
import '../app_section.dart';

/// Режим просмотра центра: план, 3D, или оба рядом (Фаза 1).
enum ViewMode { plan, view3d, both }

/// Следующий режим по клавише F4: план ↔ 3D («оба» → план).
ViewMode nextViewModeOnF4(ViewMode mode) =>
    mode == ViewMode.plan ? ViewMode.view3d : ViewMode.plan;

final viewModeProvider = StateProvider<ViewMode>((ref) => ViewMode.plan);

/// Диагностические данные 3D (FPS, счётчики, тени) в шапке вьювера.
/// По умолчанию скрыты; включаются из Справка → Диагностика.
final showDiagnosticsProvider = StateProvider<bool>((ref) => false);

/// Скрывать стены между камерой и актёрами (Шаг 1, по умолчанию включено).
final hideWallsBetweenCameraProvider = StateProvider<bool>((ref) => true);

/// Вид из камеры текущего кадра вместо свободной орбиты (Шаг 3).
final cameraViewProvider = StateProvider<bool>((ref) => false);

/// Тяжёлая синтетическая сцена (20 приборов с тенями) в 3D-виде: только JS-сторона,
/// состояние проекта не трогает. Переключается кнопкой в шапке 3D-вида или F9.
final heavy3DProvider = StateProvider<bool>((ref) => false);

/// 3D-вид: WebView2 + three.js. Мост Dart↔JS:
/// - Dart→JS: `window.__gaffer3d.setScene(json)` при каждом изменении сцены;
/// - JS→Dart: `chrome.webview.postMessage` — select/move/ready/fps/error.
class View3DWidget extends ConsumerStatefulWidget {
  const View3DWidget({super.key});

  @override
  ConsumerState<View3DWidget> createState() => _View3DWidgetState();
}

class _View3DWidgetState extends ConsumerState<View3DWidget> {
  final _controller = WebviewController();
  StreamSubscription<dynamic>? _msgSub;
  StreamSubscription<LoadingState>? _loadSub;
  bool _ready = false;
  String? _error;
  int? _fps;
  String _counts = '';
  String _shadowText = '';
  // Плановая позиция камеры (x, three z) для окклюзии; старт — начальная камера JS.
  ({double x, double y}) _cameraPlan = (x: 6, y: 8);
  String _gizmoMode = 'move'; // 'move' | 'rotate' | 'off'

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final version = await WebviewController.getWebViewVersion();
      if (version == null) {
        if (mounted) {
          setState(() => _error =
              'Не найден Microsoft Edge WebView2 Runtime. Установите его с '
              'официальной страницы Microsoft (WebView2 Runtime Evergreen) и перезапустите приложение.');
        }
        return;
      }
      await _controller.initialize();
      await _controller.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
      _msgSub = _controller.webMessage.listen(_onMessage);
      _loadSub = _controller.loadingState.listen((state) {
        if (state == LoadingState.navigationCompleted) _sendScene();
      });
      final url = await View3dServer.pageUrl();
      await _controller.loadUrl(url);
    } catch (e) {
      if (mounted) setState(() => _error = 'Ошибка запуска 3D-вида: $e');
    }
  }

  void _onMessage(dynamic raw) {
    dynamic decoded;
    try {
      decoded = jsonDecode(raw as String);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    switch (decoded['type']) {
      case 'ready':
        _ready = true;
        _sendScene();
        _sendTransformMode();
        _sendCameraView();
        if (ref.read(heavy3DProvider)) _sendHeavy();
      case 'heavyKey':
        ref.read(heavy3DProvider.notifier).state =
            !ref.read(heavy3DProvider);
        _sendHeavy();
      case 'shadows':
        final ids = (decoded['ids'] as List?)?.cast<String>() ?? const [];
        if (mounted) {
          final scene = ref.read(sceneControllerProvider);
          final names = ids.map((id) {
            if (id.startsWith('heavy')) return 'тяжёлая сцена';
            final idx = scene.fixtures.indexWhere((f) => f.id == id);
            return idx >= 0 ? scene.fixtures[idx].model : id;
          }).toSet();
          setState(() => _shadowText =
              'Тени: ${ids.length}${names.isEmpty ? '' : ' (${names.join(', ')})'}');
        }
      case 'camera':
        final cx = (decoded['x'] as num?)?.toDouble();
        final cy = (decoded['y'] as num?)?.toDouble();
        if (cx != null && cy != null) {
          _cameraPlan = (x: cx, y: cy);
          _sendOcclusion();
        }
      case 'flyEnter':
        ref.read(flyRuntimeProvider.notifier).enter(fallback: decoded['fallback'] == true);
        _sendFlyInfo();
        _sendFlySettings();
      case 'flyExit':
        ref.read(flyRuntimeProvider.notifier).exit();
      case 'flyPose':
        final p = decoded['pose'] as Map<String, dynamic>?;
        if (p != null) {
          ref.read(flyRuntimeProvider.notifier).poseUpdated((
            x: (p['x'] as num).toDouble(),
            y: (p['y'] as num).toDouble(),
            z: (p['z'] as num).toDouble(),
            yaw: (p['yaw'] as num).toDouble(),
            pitch: (p['pitch'] as num).toDouble(),
            focal: (p['focal'] as num).toDouble(),
          ));
        }
      case 'flyFocal':
        final f = (decoded['focal'] as num?)?.toDouble();
        if (f != null) {
          ref.read(shotControllerProvider.notifier).applyFocalLive(f);
        }
      case 'flyKey':
        final p = decoded['pose'] as Map<String, dynamic>?;
        executeFlyKey(
          <T>(provider) => ref.read(provider),
          decoded['key'] as String? ?? '',
          shift: decoded['shift'] == true,
          pose: p == null
              ? null
              : (
                  x: (p['x'] as num).toDouble(),
                  y: (p['y'] as num).toDouble(),
                  z: (p['z'] as num).toDouble(),
                  yaw: (p['yaw'] as num).toDouble(),
                  pitch: (p['pitch'] as num).toDouble(),
                  focal: (p['focal'] as num).toDouble(),
                ),
        );
        _sendFlyInfo();
      case 'counts':
        if (mounted) {
          setState(() => _counts =
              'dyn:${decoded['dyn']} heavy:${decoded['heavy']}');
        }
      case 'fps':
        final v = decoded['value'];
        if (v is num && mounted) setState(() => _fps = v.toInt());
      case 'error':
        if (mounted) {
          setState(() => _error = 'Ошибка в 3D-виде: ${decoded['message']}');
        }
      case 'select':
        _applySelect(decoded['id'] as String?);
      case 'move':
        _applyMove(
          decoded['id'] as String?,
          (decoded['x'] as num?)?.toDouble(),
          (decoded['y'] as num?)?.toDouble(),
        );
      case 'rotate':
        _applyRotate(
          decoded['id'] as String?,
          (decoded['rotation'] as num?)?.toDouble(),
        );
    }
  }

  void _applySelect(String? id) {
    final scene = ref.read(sceneControllerProvider);
    final sel = ref.read(selectionControllerProvider.notifier);
    if (id == null) {
      sel.clearSelection();
      return;
    }
    final wi = scene.walls.indexWhere((w) => w.id == id);
    if (wi >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.wall, index: wi));
      return;
    }
    final oi = scene.openings.indexWhere((o) => o.id == id);
    if (oi >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.opening, index: oi));
      return;
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (fi >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.fixture, index: fi));
      return;
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (ai >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.actor, index: ai));
      return;
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (ci >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.camera, index: ci));
      return;
    }
    final si = scene.stands.indexWhere((s) => s.id == id);
    if (si >= 0) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.stand, index: si));
      return;
    }
    final fui = scene.furniture.indexWhere((f) => f.id == id);
    if (fui >= 0) {
      sel.selectOne(SelectedObject(
          id: id, type: SelectionType.furniture, index: fui));
    }
  }

  void _applyMove(String? id, double? x, double? y) {
    if (id == null || x == null || y == null) return;
    final scene = ref.read(sceneControllerProvider);
    SceneState? next;
    final fui = scene.furniture.indexWhere((f) => f.id == id);
    if (fui >= 0 && !scene.furniture[fui].locked) {
      next = scene.updateFurnitureAt(
          fui, scene.furniture[fui].copyWith(position: Point(x, y)));
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (next == null && fi >= 0) {
      next = scene.updateFixtureAt(
          fi, scene.fixtures[fi].copyWith(position: scene.fixtures[fi].position.copyWith(x: x, y: y)));
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (next == null && ai >= 0) {
      next = scene.updateActorAt(ai, scene.actors[ai].copyWith(position: Point(x, y)));
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (next == null && ci >= 0) {
      next = scene.updateCameraAt(
          ci, scene.cameras[ci].copyWith(position: scene.cameras[ci].position.copyWith(x: x, y: y)));
    }
    if (next == null) return;
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).setState(next);
  }

  void _applyRotate(String? id, double? rotation) {
    if (id == null || rotation == null) return;
    final scene = ref.read(sceneControllerProvider);
    SceneState? next;
    final fui = scene.furniture.indexWhere((f) => f.id == id);
    if (fui >= 0 && !scene.furniture[fui].locked) {
      next = scene.updateFurnitureAt(
          fui, scene.furniture[fui].copyWith(rotation: rotation));
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (next == null && fi >= 0) {
      next = scene.updateFixtureAt(
          fi, scene.fixtures[fi].copyWith(rotation: rotation));
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (next == null && ai >= 0) {
      next = scene.updateActorAt(
          ai, scene.actors[ai].copyWith(rotation: rotation));
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (next == null && ci >= 0) {
      next = scene.updateCameraAt(
          ci, scene.cameras[ci].copyWith(rotation: rotation));
    }
    if (next == null) return;
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).setState(next);
  }

  Future<void> _sendTransformMode() async {
    try {
      await _controller.executeScript(
          "window.__gaffer3d && window.__gaffer3d.setTransformMode('$_gizmoMode');");
    } catch (_) {}
  }

  Future<void> _sendFlySettings() async {
    if (!_ready) return;
    final payload = {
      'sens': ref.read(flySensProvider),
      'invertY': ref.read(flyInvertYProvider),
      'moveMode': ref.read(flyMoveModeProvider),
    };
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setFlySettings(${jsonEncode(payload)});');
    } catch (_) {}
  }

  int _lastFlyInfoBucket = -1;

  Future<void> _sendFlyInfo() async {
    if (!_ready) return;
    final structure = ref.read(shotControllerProvider);
    final shot = structure.currentShot;
    final cam = shot?.sceneState.cameras.firstOrNull;
    final pose = ref.read(flyRuntimeProvider).pose;
    final payload = {
      'shotNumber': shot?.number ?? '',
      'time': ref.read(misePlaybackProvider).time,
      'duration': globalMiseDuration(<T>(provider) => ref.read(provider)),
      'points': (shot?.cameraPoints ?? const []).map((e) => e.time).toList(),
      'focal': pose?.focal ?? cam?.effectiveFocalLength ?? 35.0,
      'sensorH': cam?.sensorSize.heightMm ?? 24.0,
    };
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setFlyInfo(${jsonEncode(payload)});');
    } catch (_) {}
  }

  Future<void> _sendCameraView() async {
    if (!_ready) return;
    final active = ref.read(cameraViewProvider);
    final shot = ref.read(shotControllerProvider).currentShot;
    final cam = shot?.sceneState.cameras.firstOrNull;
    Map<String, dynamic> payload;
    if (!active || cam == null) {
      payload = {'active': false};
    } else {
      final parts = (shot?.format ?? '16:9').split(':');
      final aspect = parts.length == 2
          ? (double.tryParse(parts[0]) ?? 16) / (double.tryParse(parts[1]) ?? 9)
          : 16 / 9;
      payload = {
        'active': true,
        'x': cam.position.x,
        'y': cam.position.y,
        'z': cam.position.z,
        'yaw': cam.rotation,
        'tilt': cam.tilt,
        'vFov': cam.verticalFieldOfView,
        'aspect': aspect,
      };
    }
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setCameraView(${jsonEncode(payload)});');
    } catch (_) {}
  }

  Future<void> _sendOcclusion() async {
    if (!_ready) return;
    final scene = ref.read(sceneControllerProvider);
    final playback = ref.read(misePlaybackProvider);
    // Точки окклюзии: актёры (с позами проигрывания), мебель, приборы, стойки, камеры.
    final points = <({double x, double y})>[];
    for (final actor in scene.actors) {
      final path = scene.pathForActor(actor.id);
      final sample =
          path != null ? sampleActorPath(path, playback.time) : null;
      points.add(sample != null
          ? (x: sample.x, y: sample.y)
          : (x: actor.position.x, y: actor.position.y));
    }
    for (final f in scene.furniture) {
      points.add((x: f.position.x, y: f.position.y));
    }
    for (final f in scene.fixtures) {
      points.add((x: f.position.x, y: f.position.y));
    }
    for (final s in scene.stands) {
      points.add((x: s.position.x, y: s.position.y));
    }
    for (final c in scene.cameras) {
      points.add((x: c.position.x, y: c.position.y));
    }
    final ids = occludedWallIds(
      camera: _cameraPlan,
      walls: scene.walls,
      actorPoints: points,
      enabled: ref.read(hideWallsBetweenCameraProvider),
    );
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setOccludedWalls(${jsonEncode(ids.toList())});');
    } catch (_) {}
  }

  Future<void> _sendScene() async {
    if (!_ready || _error != null) return;
    final scene = ref.read(sceneControllerProvider);
    final selected = ref.read(selectionControllerProvider).selectedIds;
    final json = jsonEncode(exportSceneFor3D(scene, selected));
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setScene($json);');
      _sendOcclusion();
    } catch (_) {}
  }

  Future<void> _sendHeavy() async {
    final heavy = ref.read(heavy3DProvider);
    try {
      await _controller.executeScript(
          'window.__gaffer3d && window.__gaffer3d.setHeavy($heavy);');
    } catch (_) {}
  }

  @override
  void dispose() {
    _msgSub?.cancel();
    _loadSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Синхронизация Dart→JS при любом изменении сцены/выделения.
    ref.listen(sceneControllerProvider, (_, __) => _sendScene());
    ref.listen(selectionControllerProvider, (_, __) => _sendScene());
    // Позы проигрывания мизансцены — каждый тик в JS.
    ref.listen(misePlaybackProvider, (prev, next) {
      if (!_ready || next.time == prev?.time) return;
      _controller
          .executeScript(
              'window.__gaffer3d && window.__gaffer3d.setPlaybackTime(${next.time});')
          .catchError((_) {});
      // HUD полёта: обновляем на каждой десятой доле секунды.
      final bucket = (next.time * 10).floor();
      if (bucket != _lastFlyInfoBucket &&
          ref.read(flyRuntimeProvider).active) {
        _lastFlyInfoBucket = bucket;
        _sendFlyInfo();
      }
    });
    // Камера кадра изменилась (переключение кадра/правки) — обновить вид из камеры.
    ref.listen(shotControllerProvider, (prev, next) {
      if (ref.read(cameraViewProvider)) _sendCameraView();
      if (ref.read(flyRuntimeProvider).active) _sendFlyInfo();
    });
    // Настройки полёта изменились — отправить в JS.
    ref.listen(flyMoveModeProvider, (_, __) => _sendFlySettings());
    ref.listen(flySensProvider, (_, __) => _sendFlySettings());
    ref.listen(flyInvertYProvider, (_, __) => _sendFlySettings());
    // Запросы из Dart-клавиатуры (фокус не в WebView): выход и клавиши полёта.
    ref.listen(flyEnterRequestProvider, (prev, next) {
      if (prev == next) return;
      _controller
          .executeScript('window.__gaffer3d && window.__gaffer3d.enterFly();')
          .catchError((_) {});
    });
    ref.listen(flyExitRequestProvider, (prev, next) {
      if (prev == next) return;
      _controller
          .executeScript('window.__gaffer3d && window.__gaffer3d.exitFly("dart");')
          .catchError((_) {});
    });
    ref.listen(flyKeyRequestProvider, (prev, next) {
      if (next == null || next == prev) return;
      executeFlyKey(<T>(provider) => ref.read(provider), next.code,
          shift: next.shift, pose: ref.read(flyRuntimeProvider).pose);
    });
    // Смена раздела за пределы 3D — полёт завершается.
    ref.listen(appSectionProvider, (prev, next) {
      const threeDSections = {
        AppSection.location,
        AppSection.mise,
        AppSection.board,
      };
      if (!threeDSections.contains(next) &&
          ref.read(flyRuntimeProvider).active) {
        _controller
            .executeScript(
                'window.__gaffer3d && window.__gaffer3d.exitFly("section");')
            .catchError((_) {});
      }
    });

    if (_error != null) {
      return Container(
        color: const Color(0xFF23262B),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 40, color: Colors.amber),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      );
    }

    final showDiagnostics = ref.watch(showDiagnosticsProvider);
    return Column(
      children: [
        Container(
          height: 36,
          color: const Color(0xFF2A2A2A),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            const Icon(Icons.view_in_ar, size: 16, color: Color(0xFFC9C9C9)),
            const SizedBox(width: 6),
            const Text('3D-вид',
                style: TextStyle(fontSize: 12.5, color: Color(0xFFC9C9C9))),
            if (showDiagnostics) ...[
              const SizedBox(width: 12),
              Text(_fps == null ? 'FPS: …' : 'FPS: $_fps',
                  style:
                      const TextStyle(fontSize: 12.5, color: Color(0xFF7DD87D))),
              if (_counts.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(_counts,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFF9E9E9E))),
              ],
              if (_shadowText.isNotEmpty) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(_shadowText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFFFFD54F))),
                ),
              ],
            ],
            const Spacer(),
          ]),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: _controller.value.isInitialized
                    ? Webview(_controller)
                    : const Center(child: CircularProgressIndicator()),
              ),
              // Плавающая вертикальная панель инструментов вьюпорта (Photoshop-стиль):
              // режим гизмо, тяжёлая сцена, сброс камеры — слева поверх 3D.
              Positioned(
                left: 10,
                top: 10,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xE61E2024),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white12),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _floatBtn(
                        icon: Icons.open_with,
                        tooltip: 'Перемещение (гизмо)',
                        active: _gizmoMode == 'move',
                        onTap: () {
                          setState(() => _gizmoMode = 'move');
                          _sendTransformMode();
                        },
                      ),
                      _floatBtn(
                        icon: Icons.autorenew,
                        tooltip: 'Вращение (гизмо)',
                        active: _gizmoMode == 'rotate',
                        onTap: () {
                          setState(() => _gizmoMode = 'rotate');
                          _sendTransformMode();
                        },
                      ),
                      _floatBtn(
                        icon: Icons.visibility_off_outlined,
                        tooltip: 'Гизмо выкл.',
                        active: _gizmoMode == 'off',
                        onTap: () {
                          setState(() => _gizmoMode = 'off');
                          _sendTransformMode();
                        },
                      ),
                      const Divider(height: 9, indent: 6, endIndent: 6),
                      _floatBtn(
                        icon: Icons.lightbulb_outline,
                        tooltip: 'Тяжёлая сцена: 20 приборов (F9)',
                        active: ref.watch(heavy3DProvider),
                        onTap: () {
                          ref.read(heavy3DProvider.notifier).state =
                              !ref.read(heavy3DProvider);
                          _sendHeavy();
                        },
                      ),
                      _floatBtn(
                        icon: Icons.center_focus_strong,
                        tooltip: 'Сброс камеры',
                        active: false,
                        onTap: () async {
                          try {
                            await _controller.executeScript(
                                'window.__gaffer3d && window.__gaffer3d.resetCamera();');
                          } catch (_) {}
                        },
                      ),
                      _floatBtn(
                        icon: Icons.visibility_outlined,
                        tooltip: 'Скрывать стены между камерой и сценой',
                        active: ref.watch(hideWallsBetweenCameraProvider),
                        onTap: () {
                          ref
                              .read(hideWallsBetweenCameraProvider.notifier)
                              .state = !ref.read(
                                  hideWallsBetweenCameraProvider);
                          _sendOcclusion();
                        },
                      ),
                      _floatBtn(
                        icon: Icons.videocam_outlined,
                        tooltip: 'Вид из камеры кадра',
                        active: ref.watch(cameraViewProvider),
                        onTap: () {
                          ref.read(cameraViewProvider.notifier).state =
                              !ref.read(cameraViewProvider);
                          _sendCameraView();
                        },
                      ),
                      _floatBtn(
                        icon: Icons.sports_esports_outlined,
                        tooltip: ref.watch(flyRuntimeProvider).active
                            ? 'Выйти из полёта (Tab/Esc)'
                            : 'Полёт: свободная камера (Tab)',
                        active: ref.watch(flyRuntimeProvider).active,
                        onTap: () async {
                          final fun = ref.read(flyRuntimeProvider).active
                              ? 'exitFly("panel")'
                              : 'enterFly()';
                          try {
                            await _controller.executeScript(
                                'window.__gaffer3d && window.__gaffer3d.$fun;');
                          } catch (_) {}
                        },
                      ),
                      _floatBtn(
                        icon: Icons.swap_horiz,
                        tooltip:
                            'Движение WASD: ${ref.watch(flyMoveModeProvider) == 'view' ? 'вдоль взгляда' : 'по горизонту'}',
                        active: ref.watch(flyMoveModeProvider) == 'view',
                        onTap: () {
                          ref.read(flyMoveModeProvider.notifier).state =
                              ref.read(flyMoveModeProvider) == 'view'
                                  ? 'horizon'
                                  : 'view';
                        },
                      ),
                      _floatBtn(
                        icon: Icons.speed,
                        tooltip:
                            'Чувствительность мыши: ${ref.watch(flySensProvider)}',
                        active: false,
                        onTap: () {
                          final cur = ref.read(flySensProvider);
                          ref.read(flySensProvider.notifier).state =
                              cur >= 2 ? 0.5 : cur + 0.5;
                        },
                      ),
                      _floatBtn(
                        icon: Icons.swap_vert,
                        tooltip: 'Инверсия Y мыши',
                        active: ref.watch(flyInvertYProvider),
                        onTap: () {
                          ref.read(flyInvertYProvider.notifier).state =
                              !ref.read(flyInvertYProvider);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _floatBtn({
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF2E7CC2).withValues(alpha: 0.35)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon,
              size: 18,
              color: active ? const Color(0xFF8EC9FF) : const Color(0xFFC9C9C9)),
        ),
      ),
    );
  }
}
