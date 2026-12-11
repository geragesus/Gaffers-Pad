import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/animation/keyframe.dart';
import '../models/scene_state.dart';
import 'scene_controller.dart';
import 'undo_manager.dart';

/// Состояние воспроизведения анимации.
class PlaybackState {
  final double currentTime;
  final bool isPlaying;
  final double playbackSpeed;
  final bool loop;

  const PlaybackState({
    this.currentTime = 0.0,
    this.isPlaying = false,
    this.playbackSpeed = 1.0,
    this.loop = false,
  });

  PlaybackState copyWith({
    double? currentTime,
    bool? isPlaying,
    double? playbackSpeed,
    bool? loop,
  }) =>
      PlaybackState(
        currentTime: currentTime ?? this.currentTime,
        isPlaying: isPlaying ?? this.isPlaying,
        playbackSpeed: playbackSpeed ?? this.playbackSpeed,
        loop: loop ?? this.loop,
      );
}

/// Движок анимации.
///
/// Реализует требования:
/// - 22.5: Интерполяция между ключевыми кадрами
/// - 23.6: Расчёт состояния сцены в заданный момент времени
class AnimationEngine extends StateNotifier<PlaybackState> {
  final Ref _ref;
  SceneAnimation? _animation;

  AnimationEngine(this._ref) : super(const PlaybackState());

  /// Установить анимацию для воспроизведения.
  void setAnimation(SceneAnimation animation) {
    _animation = animation;
    state = state.copyWith(currentTime: 0.0, isPlaying: false);
  }

  /// Перейти к заданному времени (scrubbing).
  void seekTo(double time) {
    // Validate input
    if (!time.isFinite || time < 0) return;
    
    // Always sync animation from provider before seeking
    _animation = _ref.read(sceneAnimationProvider);
    final anim = _animation;
    if (anim == null) return;
    final clamped = time.clamp(0.0, anim.duration);
    state = state.copyWith(currentTime: clamped);
    _applyAnimationAtTime(clamped);
  }

  /// Начать воспроизведение.
  void play() {
    // Sync animation on play
    _animation = _ref.read(sceneAnimationProvider);
    state = state.copyWith(isPlaying: true);
  }

  /// Пауза.
  void pause() => state = state.copyWith(isPlaying: false);

  /// Стоп (возврат в начало).
  void stop() {
    state = state.copyWith(isPlaying: false, currentTime: 0.0);
    _applyAnimationAtTime(0.0);
  }

  /// Установить скорость воспроизведения.
  void setSpeed(double speed) {
    if (!speed.isFinite || speed <= 0) return;
    state = state.copyWith(playbackSpeed: speed.clamp(0.1, 4.0));
  }

  /// Установить режим зацикливания.
  void setLoop(bool loop) => state = state.copyWith(loop: loop);

  /// Обновить время (вызывается из ticker).
  void tick(double deltaSeconds) {
    // Validate delta
    if (!deltaSeconds.isFinite || deltaSeconds < 0 || deltaSeconds > 1.0) return;
    
    // Always sync animation from provider
    _animation = _ref.read(sceneAnimationProvider);
    if (!state.isPlaying || _animation == null) return;

    var newTime = state.currentTime + deltaSeconds * state.playbackSpeed;

    if (newTime >= _animation!.duration) {
      if (state.loop) {
        newTime = newTime % _animation!.duration;
      } else {
        newTime = _animation!.duration;
        state = state.copyWith(currentTime: newTime, isPlaying: false);
        _applyAnimationAtTime(newTime);
        return;
      }
    }

    state = state.copyWith(currentTime: newTime);
    _applyAnimationAtTime(newTime);
  }

  /// Применить состояние анимации к сцене в момент [time].
  void _applyAnimationAtTime(double time) {
    final anim = _animation;
    if (anim == null) return;

    final scene = _ref.read(sceneControllerProvider);
    var updatedScene = scene;

    for (final track in anim.tracks) {
      final value = _interpolate(track, time);
      if (value == null) continue;
      updatedScene = _applyTrackValue(updatedScene, track, value);
    }

    // Preview не должен попадать в историю undo: запоминаем сцену до
    // применения позы как baseline, пока она ещё не применена.
    _ref.read(undoManagerProvider.notifier).notePreviewScene(scene);
    _ref.read(sceneControllerProvider.notifier).setState(updatedScene);
  }

  /// Интерполировать значение трека в момент [time].
  ///
  /// Реализует требование 22.5 (интерполяция).
  double? _interpolate(AnimationTrack track, double time) {
    if (track.keyframes.isEmpty) return null;
    if (track.keyframes.length == 1) return track.keyframes.first.value;

    // Найти соседние ключевые кадры
    Keyframe? prev;
    Keyframe? next;

    for (final kf in track.keyframes) {
      if (kf.time <= time) prev = kf;
      if (kf.time > time && next == null) next = kf;
    }

    if (prev == null) return track.keyframes.first.value;
    if (next == null) return track.keyframes.last.value;

    // Нормализованный параметр t ∈ [0, 1]
    final span = next.time - prev.time;
    if (span < 1e-9) return prev.value;
    final t = (time - prev.time) / span;

    // Применяем кривую интерполяции (Req 22.5)
    final easedT = _applyEasing(t, prev.interpolation);

    return prev.value + (next.value - prev.value) * easedT;
  }

  double _applyEasing(double t, InterpolationType type) {
    switch (type) {
      case InterpolationType.linear:
        return t;
      case InterpolationType.easeIn:
        return t * t;
      case InterpolationType.easeOut:
        return 1 - (1 - t) * (1 - t);
      case InterpolationType.easeInOut:
        return t < 0.5 ? 2 * t * t : 1 - math.pow(-2 * t + 2, 2) / 2;
      case InterpolationType.step:
        return t < 1.0 ? 0.0 : 1.0;
    }
  }

  /// Применить значение трека к сцене.
  SceneState _applyTrackValue(
      SceneState scene, AnimationTrack track, double value) {
    // ── Осветительные приборы ─────────────────────────────────────────────
    final fixtureIdx = scene.fixtures.indexWhere((f) => f.id == track.objectId);
    if (fixtureIdx >= 0) {
      final fixture = scene.fixtures[fixtureIdx];
      switch (track.property) {
        case 'power':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(power: value.clamp(0.0, 1.0)));
        case 'rotation':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(rotation: value));
        case 'tilt':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(tilt: value));
        case 'pan':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(pan: value.clamp(0.0, 540.0)));
        case 'headTilt':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(headTilt: value));
        case 'zoomAngle':
          return scene.updateFixtureAt(
              fixtureIdx, fixture.copyWith(zoomAngle: value.clamp(5.0, 90.0)));
        case 'position.x':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(x: value)));
        case 'position.y':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(y: value)));
        case 'position.z':
          return scene.updateFixtureAt(fixtureIdx,
              fixture.copyWith(position: fixture.position.copyWith(z: value)));
      }
    }

    // ── Камеры ────────────────────────────────────────────────────────────
    final cameraIdx = scene.cameras.indexWhere((c) => c.id == track.objectId);
    if (cameraIdx >= 0) {
      final camera = scene.cameras[cameraIdx];
      switch (track.property) {
        case 'rotation':
          return scene.updateCameraAt(
              cameraIdx, camera.copyWith(rotation: value));
        case 'focalLength':
          return scene.updateCameraAt(
              cameraIdx, camera.copyWith(focalLength: value.clamp(8.0, 600.0)));
        case 'aperture':
          return scene.updateCameraAt(
              cameraIdx, camera.copyWith(aperture: value.clamp(0.95, 22.0)));
        case 'position.x':
          return scene.updateCameraAt(cameraIdx,
              camera.copyWith(position: camera.position.copyWith(x: value)));
        case 'position.y':
          return scene.updateCameraAt(cameraIdx,
              camera.copyWith(position: camera.position.copyWith(y: value)));
        case 'position.z':
          return scene.updateCameraAt(cameraIdx,
              camera.copyWith(position: camera.position.copyWith(z: value)));
      }
    }

    // ── Актёры ────────────────────────────────────────────────────────────
    final actorIdx = scene.actors.indexWhere((a) => a.id == track.objectId);
    if (actorIdx >= 0) {
      final actor = scene.actors[actorIdx];
      switch (track.property) {
        case 'rotation':
          return scene.updateActorAt(actorIdx, actor.copyWith(rotation: value));
        case 'height':
          return scene.updateActorAt(
              actorIdx, actor.copyWith(height: value.clamp(0.5, 2.5)));
        case 'position.x':
          return scene.updateActorAt(actorIdx,
              actor.copyWith(position: actor.position.copyWith(x: value)));
        case 'position.y':
          return scene.updateActorAt(actorIdx,
              actor.copyWith(position: actor.position.copyWith(y: value)));
      }
    }

    return scene;
  }

  /// Sync the internal animation from the provider.
  ///
  /// Call this whenever [sceneAnimationProvider] changes so that
  /// [tick] and [seekTo] always operate on the current animation.
  void syncAnimation(SceneAnimation animation) {
    _animation = animation;
  }
}

/// Провайдер движка анимации.
final animationEngineProvider =
    StateNotifierProvider<AnimationEngine, PlaybackState>(
  (ref) {
    final engine = AnimationEngine(ref);
    // Sync animation whenever sceneAnimationProvider changes
    ref.listen<SceneAnimation>(sceneAnimationProvider, (_, animation) {
      engine.syncAnimation(animation);
    });
    return engine;
  },
);

/// Провайдер текущей анимации сцены.
final sceneAnimationProvider =
    StateProvider<SceneAnimation>((ref) => const SceneAnimation());
