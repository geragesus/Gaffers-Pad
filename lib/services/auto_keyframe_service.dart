import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/animation/keyframe.dart';
import '../models/scene_state.dart';
import 'animation_engine.dart';
import 'scene_controller.dart';

/// Tolerance in seconds: if playhead is within this distance of an
/// existing keyframe, the existing keyframe is updated instead of
/// creating a new one.
const double _kKeyframeTolerance = 0.05;

/// Service that provides helper methods for the auto-keyframe workflow.
///
/// Rules:
/// 1. When an object is placed and animation has NO tracks yet → create a
///    default track + keyframe at t=0.
/// 2. When a property changes → auto-insert or update keyframe at playhead.
///    If no track exists yet, one is created automatically.
class AutoKeyframeService {
  final Ref _ref;

  /// Creates the service backed by the given Riverpod [ref].
  AutoKeyframeService(this._ref);

  /// Call this after placing a new object on the scene.
  ///
  /// [objectId]   – the id of the newly created object
  /// [objectType] – 'fixture' | 'camera' | 'actor'
  void onObjectPlaced(String objectId, String objectType) {
    final animation = _ref.read(sceneAnimationProvider);
    // Only add a default track+keyframe if the animation is completely empty
    if (animation.tracks.isNotEmpty) return;

    final defaultProperty = objectType == 'fixture' ? 'power' : 'rotation';
    final defaultValue = objectType == 'fixture' ? 1.0 : 0.0;

    final kf = Keyframe(time: 0.0, value: defaultValue);
    final track = AnimationTrack(
      objectId: objectId,
      property: defaultProperty,
      keyframes: [kf],
    );

    _ref.read(sceneAnimationProvider.notifier).state =
        animation.addTrack(track);
  }

  /// Call this whenever a scene property changes (inspector, drag, scroll).
  ///
  /// If no track exists for this object+property, one is created automatically.
  /// Then a keyframe is inserted at the current playhead, or an existing
  /// nearby keyframe is updated.
  void onPropertyChanged(String objectId, String property, double newValue) {
    var animation = _ref.read(sceneAnimationProvider);
    var trackIdx = animation.tracks
        .indexWhere((t) => t.objectId == objectId && t.property == property);

    // Auto-create a track if none exists
    if (trackIdx < 0) {
      final newTrack = AnimationTrack(objectId: objectId, property: property);
      animation = animation.addTrack(newTrack);
      _ref.read(sceneAnimationProvider.notifier).state = animation;
      trackIdx = animation.tracks.length - 1;
    }

    final currentTime = _ref.read(animationEngineProvider).currentTime;
    final track = animation.tracks[trackIdx];

    // Find if there is already a keyframe close to the current time
    final existingKfIdx = track.keyframes.indexWhere(
        (kf) => (kf.time - currentTime).abs() <= _kKeyframeTolerance);

    final List<Keyframe> newKfs;
    if (existingKfIdx >= 0) {
      // Update existing keyframe value
      newKfs = List<Keyframe>.from(track.keyframes)
        ..[existingKfIdx] =
            track.keyframes[existingKfIdx].copyWith(value: newValue);
    } else {
      // Insert new keyframe at current time
      final kf = Keyframe(time: currentTime, value: newValue);
      newKfs = [...track.keyframes, kf]
        ..sort((a, b) => a.time.compareTo(b.time));
    }

    final updatedTrack = track.copyWith(keyframes: newKfs);
    final newTracks = List<AnimationTrack>.from(animation.tracks)
      ..[trackIdx] = updatedTrack;

    _ref.read(sceneAnimationProvider.notifier).state =
        animation.copyWith(tracks: newTracks);
  }

  /// Record current scene values as keyframes for all tracks of [objectId].
  void recordCurrentStateAsKeyframe(String objectId) {
    final animation = _ref.read(sceneAnimationProvider);
    final scene = _ref.read(sceneControllerProvider);

    for (final track in animation.tracks) {
      if (track.objectId != objectId) continue;
      final value = _readValue(scene, track.objectId, track.property);
      if (value == null) continue;
      onPropertyChanged(track.objectId, track.property, value);
    }
  }

  double? _readValue(SceneState scene, String objectId, String property) {
    final fi = scene.fixtures.indexWhere((f) => f.id == objectId);
    if (fi >= 0) {
      final f = scene.fixtures[fi];
      switch (property) {
        case 'power':
          return f.power;
        case 'rotation':
          return f.rotation;
        case 'tilt':
          return f.tilt;
        case 'pan':
          return f.pan;
        case 'headTilt':
          return f.headTilt;
        case 'zoomAngle':
          return f.zoomAngle;
        case 'position.x':
          return f.position.x;
        case 'position.y':
          return f.position.y;
        case 'position.z':
          return f.position.z;
      }
    }
    final ci = scene.cameras.indexWhere((c) => c.id == objectId);
    if (ci >= 0) {
      final c = scene.cameras[ci];
      switch (property) {
        case 'rotation':
          return c.rotation;
        case 'focalLength':
          return c.focalLength;
        case 'aperture':
          return c.aperture;
        case 'position.x':
          return c.position.x;
        case 'position.y':
          return c.position.y;
        case 'position.z':
          return c.position.z;
      }
    }
    final ai = scene.actors.indexWhere((a) => a.id == objectId);
    if (ai >= 0) {
      final a = scene.actors[ai];
      switch (property) {
        case 'rotation':
          return a.rotation;
        case 'height':
          return a.height;
        case 'position.x':
          return a.position.x;
        case 'position.y':
          return a.position.y;
      }
    }
    return null;
  }
}

/// Provider for [AutoKeyframeService].
final autoKeyframeServiceProvider = Provider<AutoKeyframeService>(
  (ref) => AutoKeyframeService(ref),
);
