import 'dart:math' as math;

/// Магнит таймлайна (Шаг 5, замечание пользователя): притягивание времён
/// к сетке и к границам (начало/конец кадров, точки камеры).
///
/// - [enabled] выключен — время как есть (только кламп ≥ 0);
/// - цель из [targets] ближе 0.15 с —snap к ней;
/// - иначе округление к ближайшему multiples сетки [grid].
double snapTimelineTime(
  double t, {
  required bool enabled,
  double grid = 0.5,
  List<double> targets = const [],
}) {
  if (!enabled || grid <= 0) return math.max(0, t);
  double? bestTarget;
  var bestDist = 1e18;
  for (final target in targets) {
    final d = (target - t).abs();
    if (d < bestDist) {
      bestDist = d;
      bestTarget = target;
    }
  }
  if (bestTarget != null && bestDist <= 0.15) {
    return math.max(0, bestTarget);
  }
  return math.max(0, (t / grid).round() * grid);
}

/// Максимальная длительность кадра, начинающегося в [start], чтобы он не
/// залезал на следующий кадр: следующий старт − текущий (или большой запас).
double maxShotDuration(double start, Iterable<double> otherStarts) {
  double? next;
  for (final s in otherStarts) {
    if (s > start + 1e-9 && (next == null || s < next)) next = s;
  }
  if (next == null) return 600;
  return math.max(0.5, next - start);
}

/// Длительность кадра после обрезки: минимум 0.5 с, максимум — до следующего кадра.
double clampShotDuration(
  double start,
  double requested,
  Iterable<double> otherStarts,
) {
  final maxDur = maxShotDuration(start, otherStarts);
  return requested.clamp(0.5, maxDur).toDouble();
}
