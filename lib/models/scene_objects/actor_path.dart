import 'dart:math' as math;

/// Маршрут актёра (Этап 4): точки на плане с временем прибытия, паузами
/// и необязательным явным направлением взгляда в точке.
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

  const PathPoint({
    required this.id,
    required this.x,
    required this.y,
    required this.time,
    this.pauseAfter = 0,
    this.rotation,
  });

  PathPoint copyWith({
    String? id,
    double? x,
    double? y,
    double? time,
    double? pauseAfter,
    double? rotation,
    bool clearRotation = false,
  }) =>
      PathPoint(
        id: id ?? this.id,
        x: x ?? this.x,
        y: y ?? this.y,
        time: time ?? this.time,
        pauseAfter: pauseAfter ?? this.pauseAfter,
        rotation: clearRotation ? null : rotation ?? this.rotation,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'time': time,
        if (pauseAfter != 0) 'pause': pauseAfter,
        if (rotation != null) 'rotation': rotation,
      };

  factory PathPoint.fromJson(Map<String, dynamic> json) => PathPoint(
        id: json['id'] as String,
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        time: (json['time'] as num? ?? 0).toDouble(),
        pauseAfter: (json['pause'] as num? ?? 0).toDouble(),
        rotation: (json['rotation'] as num?)?.toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is PathPoint &&
      id == other.id &&
      x == other.x &&
      y == other.y &&
      time == other.time &&
      pauseAfter == other.pauseAfter &&
      rotation == other.rotation;

  @override
  int get hashCode => Object.hash(id, x, y, time, pauseAfter, rotation);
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
      final k = span <= 0 ? 1.0 : ((t - depart) / span).clamp(0.0, 1.0);
      final segDir =
          segmentDirectionDeg(pts[i].x, pts[i].y, pts[i + 1].x, pts[i + 1].y);
      final startRot = pts[i].rotation != null
          ? normalizeDeg(pts[i].rotation!)
          : segDir;
      final endRot = pts[i + 1].rotation != null
          ? normalizeDeg(pts[i + 1].rotation!)
          : segDir;
      final rot = normalizeDeg(
          startRot + shortestAngleDelta(startRot, endRot) * k);
      return (
        x: pts[i].x + (pts[i + 1].x - pts[i].x) * k,
        y: pts[i].y + (pts[i + 1].y - pts[i].y) * k,
        rotation: rot,
        moving: true,
      );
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
