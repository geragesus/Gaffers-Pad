import 'dart:math' as math;

import '../models/scene_objects/actor_path.dart';
import '../models/scene_objects/actor_pose.dart';
import '../models/scene_state.dart';

/// Пороги ходьбы/бега по скорости, м/с (R6, настраиваются Провайдером в UI позже).
const double walkStandMaxSpeed = 0.1;
const double walkRunMinSpeed = 2.5;

enum WalkMode { stand, walk, run }

WalkMode walkModeForSpeed(double speed) {
  if (speed < walkStandMaxSpeed) return WalkMode.stand;
  if (speed <= walkRunMinSpeed) return WalkMode.walk;
  return WalkMode.run;
}

/// Нормированная интенсивность ходьбы для JS: 0 — стоит, ~1 — обычная ходьба,
/// до 1.8 — бег.
double walkIntensity(double speed) {
  if (speed < walkStandMaxSpeed) return 0;
  if (speed <= walkRunMinSpeed) {
    return 0.35 + 0.65 * ((speed - walkStandMaxSpeed) /
        (walkRunMinSpeed - walkStandMaxSpeed));
  }
  return (1.0 + (speed - walkRunMinSpeed) * 0.25).clamp(1.0, 1.8).toDouble();
}

/// Поза по точкам маршрута: интерполяция поз концов отрезка (пауза держит позу точки).
ActorPose poseFromPath(ActorPath? path, double t) {
  if (path == null || path.points.isEmpty) return ActorPose.neutral;
  final pts = path.points;
  ActorPose poseOf(int i) => pts[i].pose ?? ActorPose.neutral;
  if (pts.length == 1 || t <= pts.first.time) return poseOf(0);
  for (var i = 0; i < pts.length - 1; i++) {
    final depart = pts[i].time + pts[i].pauseAfter;
    final arrive = pts[i + 1].time;
    if (t < depart) return poseOf(i);
    if (t <= arrive) {
      final span = arrive - depart;
      final k = span <= 0 ? 1.0 : ((t - depart) / span).clamp(0.0, 1.0);
      return poseOf(i).lerpTo(poseOf(i + 1), k);
    }
  }
  return poseOf(pts.length - 1);
}

/// Эффективная поза актёра: базовая с маршрута поверх — блоки частей тела с блендингом.
ActorPose effectiveActorPose(SceneState scene, String actorId, double t) {
  var pose = poseFromPath(scene.pathForActor(actorId), t);
  for (final block in scene.bodyBlocks) {
    if (block.actorId != actorId) continue;
    final w = block.weightAt(t);
    if (w <= 0) continue;
    pose = pose.blendGroup(block.group, block.poseAt(t - block.start), w);
  }
  return pose.clamped();
}

/// Мгновенная скорость актёра по маршруту (конечная разность сэмплов), м/с.
double actorSpeedAt(ActorPath? path, double t) {
  if (path == null || path.points.length < 2) return 0;
  const dt = 0.05;
  final a = sampleActorPath(path, t);
  final b = sampleActorPath(path, t + dt);
  if (a == null || b == null) return 0;
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  return math.sqrt(dx * dx + dy * dy) / dt;
}

/// Пройденная дистанция по маршруту к моменту [t], метры (шаг интегрирования 0.05 с).
double actorDistanceAt(ActorPath? path, double t) {
  if (path == null || path.points.length < 2) return 0;
  final start = path.points.first.time;
  final end = math.min(t, path.points.last.time);
  if (end <= start) return 0;
  var dist = 0.0;
  var prev = sampleActorPath(path, start);
  var cur = start;
  while (cur < end) {
    cur = math.min(end, cur + 0.05);
    final next = sampleActorPath(path, cur);
    if (prev != null && next != null) {
      final dx = next.x - prev.x;
      final dy = next.y - prev.y;
      dist += math.sqrt(dx * dx + dy * dy);
    }
    prev = next;
  }
  return dist;
}

/// Фаза цикла ходьбы, радианы: шаг ≈ 0.42·роста, полный цикл — два шага.
double walkPhaseAt(ActorPath? path, double t, double height) {
  final stride = (height * 0.42).clamp(0.2, 1.2).toDouble();
  final dist = actorDistanceAt(path, t);
  return dist / stride * math.pi;
}
