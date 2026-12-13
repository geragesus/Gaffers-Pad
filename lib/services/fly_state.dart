import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/camera_point.dart';
import '../models/scene_objects/actor_path.dart' show normalizeDeg;
import '../models/scene_objects/camera.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_state.dart';
import 'mise_playback.dart';
import 'scene_controller.dart';
import 'shot_controller.dart';

/// Поза свободной камеры из JS-полёта в плановой конвенции:
/// yaw — градусы по часовой на плане (0 = +X), pitch — вниз положительный.
typedef FlyPose = ({
  double x,
  double y,
  double z,
  double yaw,
  double pitch,
  double focal,
});

/// Рантайм полёта: источник правды — JS (pointer lock), Dart зеркалит для UI.
class FlyRuntimeState {
  final bool active;
  final bool fallback;
  final FlyPose? pose;

  const FlyRuntimeState({this.active = false, this.fallback = false, this.pose});

  FlyRuntimeState copyWith({bool? active, bool? fallback, FlyPose? pose}) =>
      FlyRuntimeState(
        active: active ?? this.active,
        fallback: fallback ?? this.fallback,
        pose: pose ?? this.pose,
      );
}

class FlyRuntimeNotifier extends StateNotifier<FlyRuntimeState> {
  FlyRuntimeNotifier() : super(const FlyRuntimeState());

  void enter({required bool fallback}) =>
      state = FlyRuntimeState(active: true, fallback: fallback, pose: state.pose);
  void exit() => state = const FlyRuntimeState();
  void poseUpdated(FlyPose pose) => state = state.copyWith(pose: pose);
}

final flyRuntimeProvider =
    StateNotifierProvider<FlyRuntimeNotifier, FlyRuntimeState>(
        (ref) => FlyRuntimeNotifier());

/// Настройки полёта (Шаг 4): режим WASD, чувствительность, инверсия Y.
final flyMoveModeProvider = StateProvider<String>((ref) => 'horizon');
final flySensProvider = StateProvider<double>((ref) => 1.0);
final flyInvertYProvider = StateProvider<bool>((ref) => false);

/// Автоключ камеры в полёте (R4): включён по умолчанию, выключается в 3D-панели.
final flyAutoKeyProvider = StateProvider<bool>((ref) => true);

/// Внутри кадра (R4): таймлайн показывает локальный отрезок выбранного кадра.
final storyboardInsideShotProvider = StateProvider<bool>((ref) => false);

/// Выбранный блок анимации части тела (R6) для редактора в панели актёра.
final selectedBodyBlockProvider = StateProvider<String?>((ref) => null);

/// Правило автопOINT (R4): только вне проигрывания, только при заметном
/// смещении позы (коммит — после паузы движения 300 мс, см. View3DWidget).
bool shouldAutoKey({
  required bool enabled,
  required bool playing,
  required double distMoved,
  required double yawDeltaDeg,
}) =>
    enabled && !playing && (distMoved > 0.15 || yawDeltaDeg.abs() > 3);

/// Запросы из Dart-клавиатуры в JS (когда фокус не в WebView).
final flyExitRequestProvider = StateProvider<int>((ref) => 0);
final flyEnterRequestProvider = StateProvider<int>((ref) => 0);
final flyKeyRequestProvider =
    StateProvider<({String code, bool shift, int n})?>((ref) => null);

/// Действие полёта по клавише (чистая классификация, покрыта тестами).
enum FlyEffect {
  none,
  seekDelta,
  prevPoint,
  nextPoint,
  prevShot,
  nextShot,
  togglePlay,
  playReverse,
  createPoint,
  createNextShot,
  deleteNearestPoint,
  seekHome,
  seekEnd,
  seekPrevEdge,
  seekNextEdge,
}

FlyEffect decideFlyKey(String code) {
  return switch (code) {
    'KeyK' => FlyEffect.createPoint,
    'Enter' || 'NumpadEnter' => FlyEffect.createNextShot,
    'ArrowLeft' || 'ArrowRight' => FlyEffect.seekDelta,
    'ArrowUp' => FlyEffect.prevPoint,
    'ArrowDown' => FlyEffect.nextPoint,
    'PageUp' => FlyEffect.prevShot,
    'PageDown' => FlyEffect.nextShot,
    'Space' || 'KeyP' => FlyEffect.togglePlay,
    'KeyO' => FlyEffect.playReverse,
    'Delete' => FlyEffect.deleteNearestPoint,
    'Home' => FlyEffect.seekHome,
    'End' => FlyEffect.seekEnd,
    'CtrlLeft' => FlyEffect.seekPrevEdge,
    'CtrlRight' => FlyEffect.seekNextEdge,
    _ => FlyEffect.none,
  };
}

/// Время предыдущей/следующей точки относительно [t] (строго по направлению).
double? neighborPointTime(List<double> times, double t, {required bool next}) {
  final sorted = [...times]..sort();
  if (next) {
    for (final time in sorted) {
      if (time > t + 1e-9) return time;
    }
  } else {
    for (final time in sorted.reversed) {
      if (time < t - 1e-9) return time;
    }
  }
  return null;
}

/// Индекс ближайшей к [t] точки для удаления (null — точек нет).
int? nearestPointIndex(List<double> times, double t) {
  if (times.isEmpty) return null;
  var best = 0;
  var bestDist = (times[0] - t).abs();
  for (var i = 1; i < times.length; i++) {
    final d = (times[i] - t).abs();
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return best;
}

typedef FlyReader = R Function<R>(ProviderListenable<R> provider);

double globalMiseDuration(FlyReader read) {
  var duration = 5.0;
  final scene = read(sceneControllerProvider);
  for (final p in scene.actorPaths) {
    if (p.duration > duration) duration = p.duration;
  }
  for (final sc in read(shotControllerProvider).scenes) {
    for (final s in sc.shots) {
      final end = s.miseStart + s.durationSeconds;
      if (end > duration) duration = end;
    }
  }
  return duration;
}

/// Объект камеры кадра следует за точкой полёта (Шаг 5, замечание пользователя):
/// первая камера снапшота (или новая, если камеры ещё нет) принимает позу точки.
SceneState applyPoseToShotCamera(SceneState scene, CameraPoint point) {
  final poseCam = Camera(
    id: scene.cameras.firstOrNull?.id ?? 'shot-cam',
    name: scene.cameras.firstOrNull?.name ?? 'Камера кадра',
    position: Point3D(point.x, point.y, point.height),
    rotation: point.yaw,
    tilt: point.tilt,
    focalLength: point.focalLength,
    aperture: scene.cameras.firstOrNull?.aperture ?? 2.8,
    iso: scene.cameras.firstOrNull?.iso ?? 800,
    shutterAngle: scene.cameras.firstOrNull?.shutterAngle ?? 180,
    sensorSize: scene.cameras.firstOrNull?.sensorSize ?? SensorSize.fullFrame,
  );
  if (scene.cameras.isEmpty) {
    return scene.copyWith(cameras: [poseCam]);
  }
  return scene.copyWith(cameras: [
    for (var i = 0; i < scene.cameras.length; i++)
      i == 0 ? poseCam : scene.cameras[i],
  ]);
}

/// Исполнить действие полёта в Dart-состоянии (кадры, точки, время).
/// Вызывается из моста WebView (flyKey) и из Dart-клавиатуры при фокусе в приложении.
void executeFlyKey(FlyReader read, String code,
    {bool shift = false, FlyPose? pose}) {
  final effect = decideFlyKey(code);
  if (effect == FlyEffect.none) return;
  final playback = read(misePlaybackProvider);
  final duration = globalMiseDuration(read);
  final shotsCtrl = read(shotControllerProvider.notifier);
  final structure = read(shotControllerProvider);
  final shot = structure.currentShot;

  switch (effect) {
    case FlyEffect.seekDelta:
      final sign = code == 'ArrowRight' ? 1 : -1;
      final step = shift ? 1.0 : 1.0 / 24.0;
      read(misePlaybackProvider.notifier)
          .seek(playback.time + sign * step);
    case FlyEffect.prevPoint:
    case FlyEffect.nextPoint:
      if (shot == null) return;
      // Точки камеры — локальные времена кадра (R1).
      final localT = playback.time - shot.miseStart;
      final target = neighborPointTime(
        shot.cameraPoints.map((p) => p.time).toList(),
        localT,
        next: effect == FlyEffect.nextPoint,
      );
      if (target != null) {
        read(misePlaybackProvider.notifier).seek(shot.miseStart + target);
      }
    case FlyEffect.prevShot:
    case FlyEffect.nextShot:
      final scene = structure.currentScene;
      if (scene == null || shot == null) return;
      final idx = scene.shots.indexWhere((s) => s.id == shot.id);
      final target = idx + (effect == FlyEffect.nextShot ? 1 : -1);
      if (target < 0 || target >= scene.shots.length) return;
      final next = scene.shots[target];
      shotsCtrl.switchToShot(next.id);
      read(misePlaybackProvider.notifier).seek(next.miseStart);
    case FlyEffect.togglePlay:
      read(misePlaybackProvider.notifier).toggle();
    case FlyEffect.playReverse:
      read(misePlaybackProvider.notifier).playReverse();
    case FlyEffect.createPoint:
      if (shot == null) return;
      final p = pose ?? read(flyRuntimeProvider).pose;
      if (p == null) return;
      final point = CameraPoint(
        id: const Uuid().v4(),
        time: (playback.time - shot.miseStart).clamp(0.0, 3600.0),
        x: p.x,
        y: p.y,
        height: p.z,
        yaw: normalizeDeg(p.yaw),
        tilt: p.pitch,
        focalLength: p.focal,
      );
      shotsCtrl.updateShot(shot.id, (s) {
        final pts = [...s.cameraPoints];
        final existing = pts.indexWhere((e) => (e.time - point.time).abs() < 0.05);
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
      });
    case FlyEffect.createNextShot:
      if (shot == null) return;
      final p = pose ?? read(flyRuntimeProvider).pose;
      if (p == null) return;
      final existingCam = shot.sceneState.cameras.firstOrNull;
      final cam = Camera(
        id: existingCam?.id ?? 'shot-cam-${shot.id}',
        name: existingCam?.name ?? 'Камера кадра',
        position: Point3D(p.x, p.y, p.z),
        rotation: normalizeDeg(p.yaw),
        tilt: p.pitch,
        focalLength: p.focal,
        aperture: existingCam?.aperture ?? 2.8,
        iso: existingCam?.iso ?? 800,
        shutterAngle: existingCam?.shutterAngle ?? 180,
        sensorSize: existingCam?.sensorSize ?? SensorSize.fullFrame,
      );
      final newId = shotsCtrl.createNextShot(shot.id, cam);
      if (newId != null) {
        final created = read(shotControllerProvider)
            .currentScene
            ?.shots
            .firstWhere((s) => s.id == newId);
        read(misePlaybackProvider.notifier)
            .seek(created?.miseStart ?? duration);
      }
    case FlyEffect.seekHome:
      read(misePlaybackProvider.notifier).seek(0);
    case FlyEffect.seekEnd:
      read(misePlaybackProvider.notifier).seek(duration);
    case FlyEffect.seekPrevEdge:
    case FlyEffect.seekNextEdge:
      final edges = <double>[];
      for (final sc in structure.scenes) {
        for (final s in sc.shots) {
          edges
            ..add(s.miseStart)
            ..add(s.miseStart + s.durationSeconds);
        }
      }
      if (shot != null) {
        for (final p in shot.cameraPoints) {
          edges.add(shot.miseStart + p.time);
        }
      }
      final target = neighborPointTime(edges, playback.time,
          next: effect == FlyEffect.seekNextEdge);
      if (target != null) read(misePlaybackProvider.notifier).seek(target);
    case FlyEffect.deleteNearestPoint:
      if (shot == null || shot.cameraPoints.isEmpty) return;
      final sorted = [...shot.cameraPoints]
        ..sort((a, b) => a.time.compareTo(b.time));
      final idx = nearestPointIndex(
          sorted.map((e) => e.time).toList(),
          playback.time - shot.miseStart);
      if (idx == null) return;
      final removeId = sorted[idx].id;
      shotsCtrl.updateShot(
          shot.id,
          (s) => s.copyWith(
              cameraPoints:
                  s.cameraPoints.where((e) => e.id != removeId).toList()));
    case FlyEffect.none:
      break;
  }
}
