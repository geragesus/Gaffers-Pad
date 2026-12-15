import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/dimensions.dart';
import '../../models/geometry/point.dart';
import '../../models/scene_objects/furniture.dart';
import '../../models/project/camera_point.dart';
import '../../models/project/shot.dart';
import '../../models/scene_objects/camera.dart';
import '../../models/scene_state.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';
import '../../services/fly_state.dart';
import '../../services/actor_animation.dart';
import '../../services/light_delta_service.dart';
import '../../services/animatic_service.dart';
import '../../services/catalog_service.dart';
import '../../services/mise_playback.dart';
import '../../services/occlusion.dart';
import '../../models/scene_objects/actor_path.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../services/view3d_scene_export.dart';
import '../../services/view3d_server.dart';
import '../../services/shot_thumbnail_store.dart';
import '../../theme/app_theme.dart';
import '../app_section.dart';

/// Режим просмотра центра: план, 3D, или оба рядом (Фаза 1).
enum ViewMode { plan, view3d, both }

/// Следующий режим по клавише F4: план ↔ 3D («оба» → план).
ViewMode nextViewModeOnF4(ViewMode mode) =>
    mode == ViewMode.plan ? ViewMode.view3d : ViewMode.plan;

final viewModeProvider = StateProvider<ViewMode>((ref) => ViewMode.plan);

/// Запрос призрачного размещения мебели в 3D (R7): панель «Локации» ставит
/// его, View3DWidget шлёт в JS, клик в 3D возвращает `placeFurniture`.
class PlaceFurnitureRequest {
  final String name;
  final double widthM;
  final double depthM;
  final double heightM;
  final double stepM;
  const PlaceFurnitureRequest({
    required this.name,
    required this.widthM,
    required this.depthM,
    required this.heightM,
    required this.stepM,
  });
  Map<String, dynamic> toJson() => {
        'name': name,
        'w': widthM,
        'd': depthM,
        'h': heightM,
        'step': stepM,
      };
}

final placeFurniture3DProvider =
    StateProvider<PlaceFurnitureRequest?>((ref) => null);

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
  // Миниатюры кадров (Шаг 6): дебаунс, последняя снятая сигнатура и
  // ожидаемый ответ JS (кадр мог смениться, пока шёл захват).
  Timer? _thumbTimer;
  String? _lastThumbSig;
  ({String shotId, String sig})? _pendingThumb;
  Completer<Uint8List?>? _pendingAnimaticFrame;
  String? _lastThumbError;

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
        final pendingPlace = ref.read(placeFurniture3DProvider);
        if (pendingPlace != null) _sendBeginPlace(pendingPlace);
        _sendTransformMode();
        _sendCameraView();
        ref.read(animaticCaptureFnProvider.notifier).state =
            _captureAnimaticFrame;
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
        _autoBasePose = null;
        _pendingAutoPose = null;
        _autoTimer?.cancel();
        ref.read(flyRuntimeProvider.notifier).enter(fallback: decoded['fallback'] == true);
        _sendFlyInfo();
        _sendFlySettings();
      case 'flyExit':
        _flushAutoPoint();
        _autoBasePose = null;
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
          _maybeAutoCameraPoint(ref.read(flyRuntimeProvider).pose!);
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
      case 'placeFurniture':
        _applyPlaceFurniture(decoded);
      case 'thumbnail':
        final animaticFrame = _pendingAnimaticFrame;
        if (animaticFrame != null && !animaticFrame.isCompleted) {
          animaticFrame
              .complete(decodePngDataUrl(decoded['dataUrl'] as String?));
          _pendingAnimaticFrame = null;
        } else {
          final pending = _pendingThumb;
          if (pending != null) {
            unawaited(_saveThumbnail(pending, decoded['dataUrl']));
          }
        }
      case 'thumbnailError':
        // Следующая отправка сцены повторит захват.
        _lastThumbSig = null;
        _lastThumbError = decoded['message']?.toString();
        final animaticFrame = _pendingAnimaticFrame;
        if (animaticFrame != null && !animaticFrame.isCompleted) {
          animaticFrame.complete(null);
          _pendingAnimaticFrame = null;
        }
    }
  }

  /// Изоляция вкладок (Шаг 5): в 3D выбираются/двигаются только объекты своей вкладки.
  bool _typeAllowed(SelectionType type) {
    final section = ref.read(appSectionProvider);
    return switch (section) {
      AppSection.location =>
        type == SelectionType.wall ||
            type == SelectionType.opening ||
            type == SelectionType.furniture ||
            type == SelectionType.note,
      AppSection.mise =>
        type == SelectionType.actor ||
            type == SelectionType.pathPoint ||
            type == SelectionType.note,
      AppSection.board =>
        type == SelectionType.camera || type == SelectionType.note,
      AppSection.setups =>
        type == SelectionType.fixture ||
            type == SelectionType.stand ||
            type == SelectionType.note,
      AppSection.light =>
        type == SelectionType.fixture ||
            type == SelectionType.stand ||
            type == SelectionType.note,
      _ => false,
    };
  }

  void _applySelect(String? id) {
    final scene = ref.read(sceneControllerProvider);
    final sel = ref.read(selectionControllerProvider.notifier);
    if (id == null) {
      sel.clearSelection();
      return;
    }
    final wi = scene.walls.indexWhere((w) => w.id == id);
    if (wi >= 0 && _typeAllowed(SelectionType.wall)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.wall, index: wi));
      return;
    }
    final oi = scene.openings.indexWhere((o) => o.id == id);
    if (oi >= 0 && _typeAllowed(SelectionType.opening)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.opening, index: oi));
      return;
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (fi >= 0 && _typeAllowed(SelectionType.fixture)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.fixture, index: fi));
      return;
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (ai >= 0 && _typeAllowed(SelectionType.actor)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.actor, index: ai));
      return;
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (ci >= 0 && _typeAllowed(SelectionType.camera)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.camera, index: ci));
      return;
    }
    final si = scene.stands.indexWhere((s) => s.id == id);
    if (si >= 0 && _typeAllowed(SelectionType.stand)) {
      sel.selectOne(
          SelectedObject(id: id, type: SelectionType.stand, index: si));
      return;
    }
    final fui = scene.furniture.indexWhere((f) => f.id == id);
    if (fui >= 0 && _typeAllowed(SelectionType.furniture)) {
      sel.selectOne(SelectedObject(
          id: id, type: SelectionType.furniture, index: fui));
    }
  }

  /// Старт/стоп призрачного размещения в JS (R7).
  void _sendBeginPlace(PlaceFurnitureRequest req) {
    if (!_ready) return;
    _exec(
            'window.__gaffer3d && window.__gaffer3d.beginPlaceFurniture(${jsonEncode(req.toJson())});')
        .catchError((_) {});
  }

  void _sendCancelPlace() {
    if (!_ready) return;
    _exec(
            'window.__gaffer3d && window.__gaffer3d.cancelPlaceFurniture();')
        .catchError((_) {});
  }

  /// Клик в режиме призрака (R7): добавить предмет сцены через undo и выделить.
  void _applyPlaceFurniture(Map<String, dynamic> decoded) {
    final x = (decoded['x'] as num?)?.toDouble();
    final y = (decoded['y'] as num?)?.toDouble();
    if (x == null || y == null) return;
    final scene = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    final item = Furniture(
      id: const Uuid().v4(),
      type: 'furniture',
      name: decoded['name'] as String? ?? 'Мебель',
      position: Point(x, y),
      size: Dimensions(
        (decoded['w'] as num?)?.toDouble() ?? 1.0,
        (decoded['d'] as num?)?.toDouble() ?? 0.5,
      ),
      objectHeight: (decoded['h'] as num?)?.toDouble() ?? 0.75,
      rotation: (decoded['rotation'] as num?)?.toDouble() ?? 0,
    );
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.addFurniture(item),
        );
    // Shift+клик в 3D: остаться в режиме призрака для следующего предмета.
    if (decoded['stay'] != true) {
      ref.read(placeFurniture3DProvider.notifier).state = null;
    }
    final next = ref.read(sceneControllerProvider);
    final idx = next.furniture.indexWhere((f) => f.id == item.id);
    if (idx >= 0) {
      ref.read(selectionControllerProvider.notifier).selectOne(
          SelectedObject(
              id: item.id, type: SelectionType.furniture, index: idx));
    }
  }

  void _applyMove(String? id, double? x, double? y) {
    if (id == null || x == null || y == null) return;
    final scene = ref.read(sceneControllerProvider);
    SceneState? next;
    final fui = scene.furniture.indexWhere((f) => f.id == id);
    if (fui >= 0 &&
        !scene.furniture[fui].locked &&
        _typeAllowed(SelectionType.furniture)) {
      next = scene.updateFurnitureAt(
          fui, scene.furniture[fui].copyWith(position: Point(x, y)));
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (next == null && fi >= 0 && _typeAllowed(SelectionType.fixture)) {
      next = scene.updateFixtureAt(
          fi, scene.fixtures[fi].copyWith(position: scene.fixtures[fi].position.copyWith(x: x, y: y)));
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (next == null && ai >= 0 && _typeAllowed(SelectionType.actor)) {
      final a = scene.actors[ai];
      next = scene.updateActorAt(ai, a.copyWith(position: Point(x, y)));
      // В Мизансцене перетаскивание в 3D тоже ставит точку маршрута (Шаг 5).
      if (ref.read(appSectionProvider) == AppSection.mise) {
        final t = ref.read(misePlaybackProvider).time;
        const uuid = Uuid();
        next = next.upsertActorPath(ActorPath(
          actorId: a.id,
          points: pointsWithActorMove(
            scene.pathForActor(a.id)?.points ?? const [],
            time: t,
            x: x,
            y: y,
            startX: a.position.x,
            startY: a.position.y,
            startId: uuid.v4(),
            pointId: uuid.v4(),
          ),
        ));
      }
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (next == null && ci >= 0 && _typeAllowed(SelectionType.camera)) {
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
    if (fui >= 0 &&
        !scene.furniture[fui].locked &&
        _typeAllowed(SelectionType.furniture)) {
      next = scene.updateFurnitureAt(
          fui, scene.furniture[fui].copyWith(rotation: rotation));
    }
    final fi = scene.fixtures.indexWhere((f) => f.id == id);
    if (next == null && fi >= 0 && _typeAllowed(SelectionType.fixture)) {
      next = scene.updateFixtureAt(
          fi, scene.fixtures[fi].copyWith(rotation: rotation));
    }
    final ai = scene.actors.indexWhere((a) => a.id == id);
    if (next == null && ai >= 0 && _typeAllowed(SelectionType.actor)) {
      final a = scene.actors[ai];
      next = scene.updateActorAt(
          ai, a.copyWith(rotation: rotation));
      if (ref.read(appSectionProvider) == AppSection.mise) {
        final t = ref.read(misePlaybackProvider).time;
        const uuid = Uuid();
        next = next.upsertActorPath(ActorPath(
          actorId: a.id,
          points: pointsWithActorMove(
            scene.pathForActor(a.id)?.points ?? const [],
            time: t,
            x: a.position.x,
            y: a.position.y,
            startX: a.position.x,
            startY: a.position.y,
            startId: uuid.v4(),
            pointId: uuid.v4(),
            rotation: rotation,
          ),
        ));
      }
    }
    final ci = scene.cameras.indexWhere((c) => c.id == id);
    if (next == null && ci >= 0 && _typeAllowed(SelectionType.camera)) {
      next = scene.updateCameraAt(
          ci, scene.cameras[ci].copyWith(rotation: rotation));
    }
    if (next == null) return;
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).setState(next);
  }

  Future<void> _sendTransformMode() async {
    try {
      await _exec(
          "window.__gaffer3d && window.__gaffer3d.setTransformMode('$_gizmoMode');");
    } catch (_) {}
  }

  /// Эффективные позы и фазы ходьбы актёров на момент [t] → JS (R6).
  void _sendActorPoses(double t) {
    if (!_ready) return;
    final scene = ref.read(sceneControllerProvider);
    final poses = <String, dynamic>{};
    for (final actor in scene.actors) {
      final path = scene.pathForActor(actor.id);
      final hasBlocks =
          scene.bodyBlocks.any((b) => b.actorId == actor.id);
      final hasPointPose =
          path?.points.any((p) => p.pose != null && !p.pose!.isNeutral) ??
              false;
      if (path == null && !hasBlocks && !hasPointPose) continue;
      final pose = effectiveActorPose(scene, actor.id, t);
      final speed = actorSpeedAt(path, t);
      poses[actor.id] = {
        'pose': {
          'shL': pose.shoulderL, 'shR': pose.shoulderR,
          'elL': pose.elbowL, 'elR': pose.elbowR,
          'wrL': pose.wristL, 'wrR': pose.wristR,
          'hipL': pose.hipL, 'hipR': pose.hipR,
          'knL': pose.kneeL, 'knR': pose.kneeR,
          'headP': pose.headPitch, 'headY': pose.headYaw,
          'torso': pose.torsoPitch,
        },
        'phase': walkPhaseAt(path, t, actor.height),
        'intensity': walkIntensity(speed),
      };
    }
    if (poses.isEmpty) return;
    _exec(
            'window.__gaffer3d && window.__gaffer3d.setActorPoses(${jsonEncode(poses)});')
        .catchError((_) {});
  }

  Future<void> _sendFlySettings() async {
    if (!_ready) return;
    final payload = {
      'sens': ref.read(flySensProvider),
      'invertY': ref.read(flyInvertYProvider),
      'moveMode': ref.read(flyMoveModeProvider),
    };
    try {
      await _exec(
          'window.__gaffer3d && window.__gaffer3d.setFlySettings(${jsonEncode(payload)});');
    } catch (_) {}
  }

  int _lastFlyInfoBucket = -1;
  FlyPose? _autoBasePose;
  FlyPose? _pendingAutoPose;
  Timer? _autoTimer;
  String? _camViewShotId;

  /// Автоточка камеры (R4, правило из PROMPT_TIMELINE_REWORK §5):
  /// ключ создаётся/обновляется, когда движение завершилось (пауза позы
  /// 300 мс или выход из полёта), только вне проигрывания; одна запись undo на серию.
  void _maybeAutoCameraPoint(FlyPose pose) {
    if (!ref.read(flyAutoKeyProvider)) return;
    if (!ref.read(flyRuntimeProvider).active) return;
    if (ref.read(misePlaybackProvider).playing) {
      _autoBasePose = pose;
      return;
    }
    final base = _autoBasePose;
    if (base == null) {
      _autoBasePose = pose;
      return;
    }
    final dx = pose.x - base.x;
    final dy = pose.y - base.y;
    final dz = pose.z - base.z;
    var dyaw = (pose.yaw - base.yaw) % 360;
    if (dyaw > 180) dyaw -= 360;
    if (dyaw < -180) dyaw += 360;
    final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (!shouldAutoKey(
        enabled: true,
        playing: false,
        distMoved: dist,
        yawDeltaDeg: dyaw)) {
      return;
    }
    _pendingAutoPose = pose;
    _autoTimer?.cancel();
    _autoTimer = Timer(const Duration(milliseconds: 300), _commitAutoPoint);
  }

  void _flushAutoPoint() {
    _autoTimer?.cancel();
    _commitAutoPoint();
  }

  void _commitAutoPoint() {
    final pose = _pendingAutoPose;
    _pendingAutoPose = null;
    if (pose == null) return;
    if (ref.read(misePlaybackProvider).playing) return;
    _autoBasePose = pose;
    final shot = ref.read(shotControllerProvider).currentShot;
    if (shot == null) return;
    final t = (ref.read(misePlaybackProvider).time - shot.miseStart)
        .clamp(0.0, 3600.0);
    final point = CameraPoint(
      id: const Uuid().v4(),
      time: t,
      x: pose.x,
      y: pose.y,
      height: pose.z,
      yaw: normalizeDeg(pose.yaw),
      tilt: pose.pitch,
      focalLength: pose.focal,
    );
    ref.read(shotControllerProvider.notifier).updateShot(
          shot.id,
          (s) {
            final pts = [...s.cameraPoints];
            final existing =
                pts.indexWhere((e) => (e.time - t).abs() < 0.05);
            if (existing >= 0) {
              pts[existing] = point.copyWith(id: pts[existing].id);
            } else {
              pts.add(point);
            }
            pts.sort((a, b) => a.time.compareTo(b.time));
            return s.copyWith(
              cameraPoints: pts,
              sceneState: applyPoseToShotCamera(s.sceneState, point),
            );
          },
        );
    _sendFlyInfo();
  }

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
      'points': [
        for (final e in shot?.cameraPoints ?? const [])
          (shot?.miseStart ?? 0) + e.time,
      ],
      'autoKey': ref.read(flyAutoKeyProvider),
      'focal': pose?.focal ?? cam?.effectiveFocalLength ?? 35.0,
      'sensorH': cam?.sensorSize.heightMm ?? 24.0,
    };
    try {
      await _exec(
          'window.__gaffer3d && window.__gaffer3d.setFlyInfo(${jsonEncode(payload)});');
    } catch (_) {}
  }

  Future<void> _sendCameraView(
      {Shot? shotOverride, bool forceActive = false, double? timeOverride}) async {
    if (!_ready || !mounted) return;
    final active = forceActive || ref.read(cameraViewProvider);
    final viewTime = timeOverride ?? ref.read(misePlaybackProvider).time;
    final structure = ref.read(shotControllerProvider);
    final shot = shotOverride ??
        shotAtGlobalTime(structure.currentScene?.shots ?? const [], viewTime) ??
        structure.currentShot;
    final cam = shot?.sceneState.cameras.firstOrNull;
    Map<String, dynamic> payload;
    if (!active || cam == null) {
      _camViewShotId = null;
      payload = {'active': false};
    } else {
      _camViewShotId = shot?.id;
      final aspect = shotAspectFromFormat(shot?.format ?? '16:9');
      payload = {
        'active': true,
        'x': cam.position.x,
        'y': cam.position.y,
        'z': cam.position.z,
        'yaw': cam.rotation,
        'tilt': cam.tilt,
        'vFov': cam.verticalFieldOfView,
        'aspect': aspect,
        'sensorH': cam.sensorSize.heightMm,
        'start': shot?.miseStart ?? 0,
        'time': viewTime,
        'points': [
          for (final p in shot?.cameraPoints ?? const [])
            {
              'id': p.id,
              'time': p.time,
              'x': p.x,
              'y': p.y,
              'height': p.height,
              'yaw': p.yaw,
              'tilt': p.tilt,
              'focalLength': p.focalLength,
              'segmentMode': p.segmentMode,
            },
        ],
      };
    }
    try {
      await _exec(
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
      await _exec(
          'window.__gaffer3d && window.__gaffer3d.setOccludedWalls(${jsonEncode(ids.toList())});');
    } catch (_) {}
  }

  /// Безопасный вызов JS: зависший/упавший рендерер WebView2 (например,
  /// тяжёлая GLB-модель) не должен ронять изолят необработанной ошибкой
  /// канала — иначе приложение умирает целиком (диагностика 2026-12-15).
  Future<dynamic> _exec(String js) {
    return _controller.executeScript(js)
        .timeout(const Duration(seconds: 8))
        .catchError((_) => null);
  }

  Timer? _sendSceneTimer;
  bool _sendSceneScheduled = false;

  /// Коалесценция отправок сцены: бурст правок (драг ползунка, ввод) шлёт
  /// один setScene за 40 мс вместо десятков полных пересборок в JS.
  void _scheduleSendScene() {
    if (_sendSceneScheduled) return;
    _sendSceneScheduled = true;
    _sendSceneTimer = Timer(const Duration(milliseconds: 40), () {
      _sendSceneScheduled = false;
      _sendScene();
    });
  }

  Future<void> _sendScene() async {
    if (!_ready || _error != null) return;
    final scene = ref.read(sceneControllerProvider);
    final selected = ref.read(selectionControllerProvider).selectedIds;
    final shotPoints =
        ref.read(shotControllerProvider).currentShot?.cameraPoints ?? const [];
    final List<CatalogEntry> catalogEntries =
        ref.read(catalogEntriesProvider).valueOrNull ?? const [];
    final catalogByStem = {for (final e in catalogEntries) e.stem: e};
    final json = jsonEncode(exportSceneFor3D(scene, selected,
        cameraPoints: shotPoints, catalogByStem: catalogByStem));
    try {
      await _exec(
          'window.__gaffer3d && window.__gaffer3d.setScene($json);');
      _sendActorPoses(ref.read(misePlaybackProvider).time);
      _sendLightLevels(ref.read(misePlaybackProvider).time);
      _sendOcclusion();
      _maybeCaptureThumbnail();
    } catch (_) {}
  }

  /// Уровни света по LightKey кадра на момент [t] → JS (Фаза 4, шаг 12):
  /// мощность и CCT каждого прибора интерполируются по ключам кадра.
  void _sendLightLevels(double t) {
    if (!_ready || !mounted) return;
    final structure = ref.read(shotControllerProvider);
    final shot =
        shotAtGlobalTime(structure.currentScene?.shots ?? const [], t) ??
            structure.currentShot;
    if (shot == null) return;
    final scene = ref.read(sceneControllerProvider);
    final levels = computeEffectiveLightLevels(
        shot.lightKeys, scene.fixtures, t - shot.miseStart);
    final payload = jsonEncode([
      for (final e in levels) {'id': e.id, 'power': e.power, 'cct': e.cct},
    ]);
    _exec(
            'window.__gaffer3d && window.__gaffer3d.setLightLevels($payload);')
        .catchError((_) {});
  }

  /// Покадровый захват аниматика (Фаза A): время, камера кадра, позы и свет
  /// на момент [time], затем снимок через captureThumbnail. Один полёт —
  /// последовательно (вызывающий экспортёр не параллелит кадры).
  Future<Uint8List?> _captureAnimaticFrame({
    required double time,
    required Shot shot,
    required int width,
    required int height,
    bool fixturesVisible = true,
    String? overlayLabel,
    String? overlaySubtitle,
  }) async {
    if (!_ready || !mounted) return null;
    final aspect = shotAspectFromFormat(shot.format);
    final completer = Completer<Uint8List?>();
    _pendingAnimaticFrame = completer;
    try {
      // Досылаем сцену прямо перед захватом: гонка готовности страницы
      // (ready-post раньше setScene) давала пустые кадры с одними осями.
      await _sendScene();
      await _sendCameraView(
          shotOverride: shot, forceActive: true, timeOverride: time);
      _exec(
              'window.__gaffer3d.setFixturesVisible(${fixturesVisible ? 'true' : 'false'});')
          .catchError((_) {});
      _exec('window.__gaffer3d.setPlaybackTime($time);')
          .catchError((_) {});
      _sendActorPoses(time);
      _sendLightLevels(time);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final overlay = (overlayLabel != null || overlaySubtitle != null)
          ? ',{"label":${jsonEncode(overlayLabel)},"subtitle":${jsonEncode(overlaySubtitle)}}'
          : '';
      await _exec(
          'window.__gaffer3d.captureThumbnail($width, $height, $aspect$overlay);');
      final bytes = await completer.future
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (bytes == null && _lastThumbError != null) {
        throw StateError('capture JS: $_lastThumbError');
      }
      return bytes;
    } on StateError catch (e) {
      // Свои ошибки JS-захвата пробрасываем наверх; чужие (ref disposed при
      // перемонтировании виджета посреди захвата) — тихий null, автоматизация
      // повторит с актуальной регистрацией.
      if (e.message.startsWith('capture JS:')) rethrow;
      return null;
    } catch (_) {
      return null;
    } finally {
      if (identical(_pendingAnimaticFrame, completer)) {
        _pendingAnimaticFrame = null;
      }
    }
  }

  /// Миниатюра текущего кадра в ленту раскадровки (Шаг 6): если сигнатура
  /// кадра изменилась, с дебаунсом просим JS снять вид из его камеры.
  /// Сигнатура — от снимка кадра: правки живой сцены подхватятся после
  /// синхронизации снимка (переключение кадров).
  void _maybeCaptureThumbnail() {
    if (ref.read(appSectionProvider) != AppSection.board) return;
    final shot = ref.read(shotControllerProvider).currentShot;
    if (shot == null) return;
    final sig = shotThumbnailSignature(shot);
    if (sig == _lastThumbSig) return;
    _lastThumbSig = sig;
    _pendingThumb = (shotId: shot.id, sig: sig);
    _thumbTimer?.cancel();
    _thumbTimer = Timer(const Duration(milliseconds: 700), () async {
      await _sendCameraView(shotOverride: shot, forceActive: true);
      final aspect = shotAspectFromFormat(shot.format);
      final w = 320;
      final h = (320 / aspect).round().clamp(90, 480);
      try {
        await _exec(
            'window.__gaffer3d && window.__gaffer3d.captureThumbnail($w, $h, $aspect);');
      } catch (_) {}
    });
  }

  Future<void> _saveThumbnail(
      ({String shotId, String sig}) pending, dynamic dataUrl) async {
    final bytes = decodePngDataUrl(dataUrl as String?);
    if (bytes == null) return;
    try {
      final store = await ref.read(shotThumbnailStoreProvider.future);
      await store.save(pending.shotId, pending.sig, bytes);
      ref.read(shotThumbnailTickProvider.notifier).state++;
    } catch (_) {}
  }

  Future<void> _sendHeavy() async {
    final heavy = ref.read(heavy3DProvider);
    try {
      await _exec(
          'window.__gaffer3d && window.__gaffer3d.setHeavy($heavy);');
    } catch (_) {}
  }

  @override
  void dispose() {
    _sendSceneTimer?.cancel();
    _thumbTimer?.cancel();
    final pendingFrame = _pendingAnimaticFrame;
    if (pendingFrame != null && !pendingFrame.isCompleted) {
      pendingFrame.complete(null);
    }
    _pendingAnimaticFrame = null;
    if (ref.read(animaticCaptureFnProvider) == _captureAnimaticFrame) {
      ref.read(animaticCaptureFnProvider.notifier).state = null;
    }
    _autoTimer?.cancel();
    _msgSub?.cancel();
    _loadSub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Синхронизация Dart→JS при любом изменении сцены/выделения.
    ref.listen(sceneControllerProvider, (_, __) => _scheduleSendScene());
    ref.listen(selectionControllerProvider, (_, __) => _scheduleSendScene());
    // Призрачное размещение мебели (R7): запрос панели → JS и обратно.
    ref.listen(placeFurniture3DProvider, (_, next) {
      if (next != null) {
        _sendBeginPlace(next);
      } else {
        _sendCancelPlace();
      }
    });
    // Позы проигрывания мизансцены — каждый тик в JS.
    ref.listen(misePlaybackProvider, (prev, next) {
      if (!_ready || next.time == prev?.time) return;
      _sendActorPoses(next.time);
      _sendLightLevels(next.time);
      _exec(
              'window.__gaffer3d && window.__gaffer3d.setPlaybackTime(${next.time});')
          .catchError((_) {});
      // Монитор: вид через камеру кадра под ползунком (R4).
      if (ref.read(cameraViewProvider)) {
        final under = shotAtGlobalTime(
            ref.read(shotControllerProvider).currentScene?.shots ?? const [],
            next.time);
        if (under != null && under.id != _camViewShotId) {
          _sendCameraView(shotOverride: under);
        }
      }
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
      _sendScene();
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
      _exec('window.__gaffer3d && window.__gaffer3d.enterFly();')
          .catchError((_) {});
    });
    ref.listen(flyExitRequestProvider, (prev, next) {
      if (prev == next) return;
      _exec('window.__gaffer3d && window.__gaffer3d.exitFly("dart");')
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
        _exec(
                'window.__gaffer3d && window.__gaffer3d.exitFly("section");')
            .catchError((_) {});
      }
    });

    // Регистрация захвата аниматика: при каждой сборке — актуальный экземпляр
    // (виджет может перемонтироваться при смене сцены/режима; stale-замыкание
    // на disposed State ломало captureFrame после пересоздания).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(animaticCaptureFnProvider.notifier).state =
          _captureAnimaticFrame;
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
                    color: const Color(0xE6221F1A),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF38332A)),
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
                            await _exec(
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
                            await _exec(
                                'window.__gaffer3d && window.__gaffer3d.$fun;');
                          } catch (_) {}
                        },
                      ),
                      _floatBtn(
                        icon: Icons.auto_mode,
                        tooltip: 'Автоключ камеры в полёте',
                        active: ref.watch(flyAutoKeyProvider),
                        onTap: () {
                          ref.read(flyAutoKeyProvider.notifier).state =
                              !ref.read(flyAutoKeyProvider);
                          _sendFlyInfo();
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
                ? AppTheme.primary.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon,
              size: 18,
              color: active ? AppTheme.primaryBright : AppTheme.textSecondary),
        ),
      ),
    );
  }
}
