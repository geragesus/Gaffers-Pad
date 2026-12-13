import 'dart:math' as math;

import 'actor_pose.dart';

/// Маршрут актёра (Этап 4, R3): точки на плане с временем прибытия, паузами
/// и необязательным явным направлением взгляда в точке.
const String actorSegmentSmooth = 'smooth';
const String actorSegmentLinear = 'linear';
const String actorSegmentEaseEnds = 'easeEnds';

String actorSegmentLabel(String mode) => switch (mode) {
      actorSegmentLinear => 'Линейно',
      actorSegmentEaseEnds => 'С замедлением на концах',
      _ => 'Плавно сквозь точки',
    };
class PathPoint {
  final String id;
  final double x;
  final double y;

  /// Момент прибытия в точку, секунды от начала маршрута.
  final double time;

  /// Пауза после прибытия, секунды (перед следующим сегментом).
  final double pauseAfter;

  /// Явное направление взгляда в точке, градусы; null — смотреть по ходу движения.
  final double? rotation;

  /// Режим кривой отрезка от этой точки к следующей (R3).
  final String segmentMode;

  /// Поза в этой точке (R6); null — нейтральная.
  final ActorPose? pose;

  const PathPoint({
    required this.id,
    required this.x,
    required this.y,
    required this.time,
    this.pauseAfter = 0,
    this.rotation,
    this.segmentMode = actorSegmentSmooth,
    this.pose,
  });

  PathPoint copyWith({
    String? id,
    double? x,
    double? y,
    double? time,
    double? pauseAfter,
    double? rotation,
    bool clearRotation = false,
    String? segmentMode,
    ActorPose? pose,
    bool clearPose = false,
  }) =>
      PathPoint(
        id: id ?? this.id,
        x: x ?? this.x,
        y: y ?? this.y,
        time: time ?? this.time,
        pauseAfter: pauseAfter ?? this.pauseAfter,
        rotation: clearRotation ? null : rotation ?? this.rotation,
        segmentMode: segmentMode ?? this.segmentMode,
        pose: clearPose ? null : pose ?? this.pose,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'time': time,
        if (pauseAfter != 0) 'pause': pauseAfter,
        if (rotation != null) 'rotation': rotation,
        if (segmentMode != actorSegmentSmooth) 'segmentMode': segmentMode,
        if (pose != null && !pose!.isNeutral) 'pose': pose!.toJson(),
      };

  factory PathPoint.fromJson(Map<String, dynamic> json) => PathPoint(
        id: json['id'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        time: (json['time'] as num? ?? 0).toDouble(),
        pauseAfter: (json['pause'] as num? ?? 0).toDouble(),
        rotation: (json['rotation'] as num?)?.toDouble(),
        segmentMode: switch (json['segmentMode'] as String?) {
          actorSegmentLinear => actorSegmentLinear,
          actorSegmentEaseEnds => actorSegmentEaseEnds,
          _ => actorSegmentSmooth,
        },
        pose: json['pose'] == null
            ? null
            : ActorPose.fromJson(json['pose'] as Map<String, dynamic>),
      );

  @override
  bool operator ==(Object other) =>
      other is PathPoint &&
      id == other.id &&
      x == other.x &&
      y == other.y &&
      time == other.time &&
      pauseAfter == other.pauseAfter &&
      rotation == other.rotation &&
      segmentMode == other.segmentMode &&
      pose == other.pose;

  @override
  int get hashCode =>
      Object.hash(id, x, y, time, pauseAfter, rotation, segmentMode, pose);
}

/// Путь одного актёра: упорядоченные точки маршрута.
class ActorPath {
  final String actorId;
  final List<PathPoint> points;

  const ActorPath({required this.actorId, this.points = const []});

  bool get isEmpty => points.isEmpty;

  /// Длительность: момент прибытия в последнюю точку.
  double get duration => points.isEmpty ? 0 : points.last.time;

  Map<String, dynamic> toJson() => {
        'actorId': actorId,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory ActorPath.fromJson(Map<String, dynamic> json) => ActorPath(
        actorId: json['actorId'] as String,
        points: ((json['points'] as List?) ?? [])
            .map((e) => PathPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  @override
  bool operator ==(Object other) =>
      other is ActorPath &&
      actorId == other.actorId &&
      points.length == other.points.length &&
      List.generate(points.length, (i) => points[i] == other.points[i])
          .every((e) => e);

  @override
  int get hashCode => Object.hash(actorId, Object.hashAll(points));
}

/// Скорость ходьбы по умолчанию, м/с (пересчёт времён при правке точек).
const double defaultWalkSpeed = 1.2;

/// Пересчитать времена прибытия по длинам сегментов и паузам:
/// первая точка — в момент 0, далее `t[i] = t[i-1] + pause[i-1] + dist/speed`.
List<PathPoint> retimePoints(List<PathPoint> points,
    {double speed = defaultWalkSpeed}) {
  if (points.isEmpty) return points;
  final result = <PathPoint>[points.first.copyWith(time: 0)];
  for (var i = 1; i < points.length; i++) {
    final prev = result[i - 1];
    final cur = points[i];
    final dist = math.sqrt(math.pow(cur.x - prev.x, 2) + math.pow(cur.y - prev.y, 2));
    result.add(cur.copyWith(time: prev.time + prev.pauseAfter + dist / speed));
  }
  return result;
}

double normalizeDeg(double deg) => ((deg % 360) + 360) % 360;

/// Длина отрезка i→i+1 в метрах.
double segmentDistance(PathPoint a, PathPoint b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  return math.sqrt(dx * dx + dy * dy);
}

/// Скорость отрезка i→i+1, м/с (расстояние / время движения без паузы).
double segmentSpeed(List<PathPoint> pts, int i) {
  if (i < 0 || i + 1 >= pts.length) return 0;
  final depart = pts[i].time + pts[i].pauseAfter;
  final span = pts[i + 1].time - depart;
  if (span <= 0) return 0;
  return segmentDistance(pts[i], pts[i + 1]) / span;
}

/// Задать скорость отрезка i→i+1: время прибытия пересчитывается,
/// последующие точки сдвигаются на ту же дельту (паузы сохраняются).
List<PathPoint> setSegmentSpeed(List<PathPoint> pts, int i, double speed) {
  if (i < 0 || i + 1 >= pts.length || speed <= 0) return pts;
  final depart = pts[i].time + pts[i].pauseAfter;
  final dist = segmentDistance(pts[i], pts[i + 1]);
  final newArrive = math.max(depart + 0.01, depart + dist / speed);
  final delta = newArrive - pts[i + 1].time;
  return [
    for (var j = 0; j < pts.length; j++)
      j <= i ? pts[j] : pts[j].copyWith(time: pts[j].time + delta),
  ];
}

List<double> _actorTangents(List<double> v, List<double> t) {
  final n = v.length;
  if (n < 2) return List.filled(n, 0);
  final m = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    if (i == 0) {
      m[i] = (v[1] - v[0]) / (t[1] - t[0]);
    } else if (i == n - 1) {
      m[i] = (v[n - 1] - v[n - 2]) / (t[n - 1] - t[n - 2]);
    } else {
      m[i] = (v[i + 1] - v[i - 1]) / (t[i + 1] - t[i - 1]);
    }
  }
  return m;
}

double _actorHermite(
    double p0, double p1, double m0, double m1, double dt, double u) {
  final u2 = u * u;
  final u3 = u2 * u;
  final h00 = 2 * u3 - 3 * u2 + 1;
  final h10 = u3 - 2 * u2 + u;
  final h01 = -2 * u3 + 3 * u2;
  final h11 = u3 - u2;
  return h00 * p0 + h10 * dt * m0 + h01 * p1 + h11 * dt * m1;
}

/// Точка маршрута после перетаскивания актёра в момент [time] (Шаг 5):
/// пустой маршрут получает стартовую точку (старая позиция, t=0), затем точка
/// на [time] с новой позицией (замена при совпадении времени <0.05 с).
List<PathPoint> pointsWithActorMove(
  List<PathPoint> points, {
  required double time,
  required double x,
  required double y,
  required double startX,
  required double startY,
  required String startId,
  required String pointId,
  double? rotation,
}) {
  final list = [...points];
  if (list.isEmpty) {
    list.add(PathPoint(id: startId, x: startX, y: startY, time: 0));
  }
  final idx = list.indexWhere((e) => (e.time - time).abs() < 0.05);
  if (idx >= 0) {
    list[idx] = list[idx].copyWith(
        x: x, y: y, rotation: rotation ?? list[idx].rotation);
  } else {
    list.add(PathPoint(id: pointId, x: x, y: y, time: time, rotation: rotation));
  }
  list.sort((a, b) => a.time.compareTo(b.time));
  return list;
}

/// Кратчайшая угловая дельта от [from] к [to] в градусах, (−180, 180].
double shortestAngleDelta(double from, double to) {
  var d = normalizeDeg(to - from);
  if (d > 180) d -= 360;
  return d;
}

/// Направление сегмента в градусах (0 = +X, против часовой как на плане: +Y вниз экрана).
double segmentDirectionDeg(double x1, double y1, double x2, double y2) =>
    normalizeDeg(math.atan2(y2 - y1, x2 - x1) * 180 / math.pi);

/// Поза актёра в момент [t]: позиция, направление взгляда, признак движения.
typedef PathSample = ({double x, double y, double rotation, bool moving});

/// Интерполяция по пути. Null, если путь пуст.
PathSample? sampleActorPath(ActorPath path, double t) {
  final pts = path.points;
  if (pts.isEmpty) return null;
  if (pts.length == 1) {
    return (
      x: pts.first.x,
      y: pts.first.y,
      rotation: pts.first.rotation ?? 0,
      moving: false
    );
  }

  double facingAt(int i) {
    final p = pts[i];
    if (p.rotation != null) return normalizeDeg(p.rotation!);
    if (i + 1 < pts.length) {
      return segmentDirectionDeg(p.x, p.y, pts[i + 1].x, pts[i + 1].y);
    }
    return segmentDirectionDeg(pts[i - 1].x, pts[i - 1].y, p.x, p.y);
  }

  if (t <= pts.first.time) {
    return (
      x: pts.first.x,
      y: pts.first.y,
      rotation: facingAt(0),
      moving: false
    );
  }

  for (var i = 0; i < pts.length - 1; i++) {
    final depart = pts[i].time + pts[i].pauseAfter;
    final arrive = pts[i + 1].time;
    if (t < depart) {
      // Пауза в точке i.
      final rot = pts[i].rotation != null
          ? normalizeDeg(pts[i].rotation!)
          : facingAt(i);
      return (x: pts[i].x, y: pts[i].y, rotation: rot, moving: false);
    }
    if (t <= arrive) {
      final span = arrive - depart;
      final u = span <= 0 ? 1.0 : ((t - depart) / span).clamp(0.0, 1.0);
      final segDir =
          segmentDirectionDeg(pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y);
      final startRot = pts[i].rotation != null
          ? normalizeDeg(pts[i].rotation!)
          : segDir;
      final endRot = pts[i + 1].rotation != null
          ? normalizeDeg(pts[i + 1].rotation!)
          : segDir;
      final rotK =
          pts[i].segmentMode == actorSegmentEaseEnds ? u * u * (3 - 2 * u) : u;
      final rot = normalizeDeg(
          startRot + shortestAngleDelta(startRot, endRot) * rotK);
      // Положение по режиму отрезка (R3): smooth — Catmull-Rom по времени,
      // linear — прямая, easeEnds — smoothstep.
      double px;
      double py;
      if (pts[i].segmentMode == actorSegmentLinear) {
        px = pts[i].x + (pts[i + 1].x - pts[i].x) * u;
        py = pts[i].y + (pts[i + 1].y - pts[i].y) * u;
      } else if (pts[i].segmentMode == actorSegmentEaseEnds) {
        final k = u * u * (3 - 2 * u);
        px = pts[i].x + (pts[i + 1].x - pts[i].x) * k;
        py = pts[i].y + (pts[i + 1].y - pts[i].y) * k;
      } else {
        final times = pts.map((e) => e.time).toList();
        final tx = _actorTangents(pts.map((e) => e.x).toList(), times);
        final ty = _actorTangents(pts.map((e) => e.y).toList(), times);
        px = _actorHermite(
            pts[i].x, pts[i + 1].x, tx[i], tx[i + 1], span, u);
        py = _actorHermite(
            pts[i].y, pts[i + 1].y, ty[i], ty[i + 1], span, u);
      }
      return (x: px, y: py, rotation: rot, moving: true);
    }
  }

  final last = pts.last;
  return (
    x: last.x,
    y: last.y,
    rotation: facingAt(pts.length - 1),
    moving: false
  );
}
