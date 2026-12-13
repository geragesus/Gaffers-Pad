import 'dart:math' as math;

import '../models/project/camera_point.dart';
import '../models/scene_objects/actor_path.dart' show shortestAngleDelta, normalizeDeg;

/// Поза камеры в момент времени по точкам кадра (Шаг 4–5).
typedef CameraPoseSample = ({
  double x,
  double y,
  double height,
  double yaw,
  double tilt,
  double focalLength,
});

/// Подготовленные точки: отсортированы, дубли времени свёрнуты (остаётся
/// последняя в момент времени), yaw развёрнут кратчайшей дугой в непрерывную шкалу.
({List<CameraPoint> pts, List<double> yawU}) _prepare(List<CameraPoint> points) {
  final sorted = [...points]..sort((a, b) => a.time.compareTo(b.time));
  final pts = <CameraPoint>[];
  for (final p in sorted) {
    if (pts.isNotEmpty && (p.time - pts.last.time).abs() < 1e-9) {
      pts[pts.length - 1] = p;
    } else {
      pts.add(p);
    }
  }
  final yawU = <double>[];
  for (var i = 0; i < pts.length; i++) {
    if (i == 0) {
      yawU.add(pts[i].yaw);
    } else {
      yawU.add(yawU[i - 1] + shortestAngleDelta(pts[i - 1].yaw, pts[i].yaw));
    }
  }
  return (pts: pts, yawU: yawU);
}

CameraPoseSample _poseAt(List<CameraPoint> pts, List<double> yawU, int i) {
  final p = pts[i];
  return (
    x: p.x,
    y: p.y,
    height: p.height,
    yaw: normalizeDeg(yawU[i]),
    tilt: p.tilt,
    focalLength: p.focalLength,
  );
}

/// Касательные Catmull-Rom по времени (секунды): внутренняя точка —
/// (p[i+1]−p[i−1])/(t[i+1]−t[i−1]), концы — секущие соседнего отрезка.
/// Эрмитов сплайн с такими касательными C1-непрерывен в точках стыка.
List<double> _tangents(List<double> v, List<double> t) {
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

double _hermite(double p0, double p1, double m0, double m1, double dt, double u) {
  final u2 = u * u;
  final u3 = u2 * u;
  final h00 = 2 * u3 - 3 * u2 + 1;
  final h10 = u3 - 2 * u2 + u;
  final h01 = -2 * u3 + 3 * u2;
  final h11 = u3 - u2;
  return h00 * p0 + h10 * dt * m0 + h01 * p1 + h11 * dt * m1;
}

/// Сэмплирование траектории камеры (Шаг 5):
/// - `smooth` — Catmull-Rom (Эрмит с касательными по времени): проходит через
///   все точки, скорость непрерывна в стыках;
/// - `linear` — отрезки прямой;
/// - `easeEnds` — smoothstep на каждом отрезке (скорость 0 на концах).
/// Поворот — кратчайшей дугой (через развёрнутый yaw), фокусное плавно.
/// Режим отрезка берётся из стартовой точки отрезка.
CameraPoseSample? sampleCameraPath(List<CameraPoint> points, double t) {
  if (points.isEmpty) return null;
  final prepared = _prepare(points);
  final pts = prepared.pts;
  final yawU = prepared.yawU;
  if (pts.length == 1 || t <= pts.first.time) return _poseAt(pts, yawU, 0);
  if (t >= pts.last.time) return _poseAt(pts, yawU, pts.length - 1);

  var i = 0;
  while (i < pts.length - 2 && t > pts[i + 1].time) {
    i++;
  }
  final a = pts[i];
  final b = pts[i + 1];
  final dt = b.time - a.time;
  final u = dt <= 0 ? 1.0 : ((t - a.time) / dt).clamp(0.0, 1.0);
  final mode = a.segmentMode;

  double interp(double va, double vb, double ma, double mb) {
    if (mode == camSegmentLinear) return va + (vb - va) * u;
    if (mode == camSegmentEaseEnds) {
      final k = u * u * (3 - 2 * u);
      return va + (vb - va) * k;
    }
    return _hermite(va, vb, ma, mb, dt, u);
  }

  final times = pts.map((e) => e.time).toList();
  List<double> tangentsFor(List<double> v) => _tangents(v, times);
  final tx = tangentsFor(pts.map((e) => e.x).toList());
  final ty = tangentsFor(pts.map((e) => e.y).toList());
  final th = tangentsFor(pts.map((e) => e.height).toList());
  final tt = tangentsFor(pts.map((e) => e.tilt).toList());
  final tf = tangentsFor(pts.map((e) => e.focalLength).toList());
  final tyaw = tangentsFor(yawU);

  return (
    x: interp(a.x, b.x, tx[i], tx[i + 1]),
    y: interp(a.y, b.y, ty[i], ty[i + 1]),
    height: interp(a.height, b.height, th[i], th[i + 1]),
    yaw: normalizeDeg(interp(yawU[i], yawU[i + 1], tyaw[i], tyaw[i + 1])),
    tilt: interp(a.tilt, b.tilt, tt[i], tt[i + 1]),
    focalLength: interp(a.focalLength, b.focalLength, tf[i], tf[i + 1]),
  );
}

/// Длительность траектории камеры кадра (момент последней точки).
double cameraPathDuration(List<CameraPoint> points) =>
    points.isEmpty ? 0 : points.map((p) => p.time).reduce(math.max);

/// Длина пути по точкам (3D, метры).
double cameraPathLength(List<CameraPoint> points) {
  final pts = _prepare(points).pts;
  var sum = 0.0;
  for (var i = 0; i < pts.length - 1; i++) {
    final dx = pts[i + 1].x - pts[i].x;
    final dy = pts[i + 1].y - pts[i].y;
    final dz = pts[i + 1].height - pts[i].height;
    sum += math.sqrt(dx * dx + dy * dy + dz * dz);
  }
  return sum;
}

/// Предупреждения способа съёмки (Шаг 5). Пустой список — нарушений нет.
/// Сообщения по-русски, показываются в панели кадра, ничего не блокируют.
List<String> validateCameraSupport(
  List<CameraPoint> points,
  String support, {
  double sliderLength = 3,
  double craneMaxHeight = 8,
}) {
  final prepared = _prepare(points).pts;
  if (prepared.length < 2) return const [];
  final warnings = <String>[];

  bool differs(double a, double b) => (a - b).abs() > 0.01;

  switch (support) {
    case 'tripod':
      final first = prepared.first;
      final moved = prepared.any((p) =>
          differs(p.x, first.x) ||
          differs(p.y, first.y) ||
          differs(p.height, first.height));
      if (moved) {
        warnings.add('Штатив не двигается по позиции: движение камеры лишнее');
      }
    case 'slider':
      final total = cameraPathLength(prepared);
      if (total > sliderLength + 1e-6) {
        warnings.add(
            'Длина движения слайдера ${total.toStringAsFixed(2)} м больше заданной ${sliderLength.toStringAsFixed(2)} м');
      }
      final first = prepared.first;
      final last = prepared.last;
      final dx = last.x - first.x;
      final dy = last.y - first.y;
      final dz = last.height - first.height;
      final lineLen = math.sqrt(dx * dx + dy * dy + dz * dz);
      var maxDev = 0.0;
      for (final p in prepared) {
        final px = p.x - first.x;
        final py = p.y - first.y;
        final pz = p.height - first.height;
        double dev;
        if (lineLen < 1e-9) {
          dev = math.sqrt(px * px + py * py + pz * pz);
        } else {
          final ux = dx / lineLen;
          final uy = dy / lineLen;
          final uz = dz / lineLen;
          final along = px * ux + py * uy + pz * uz;
          final ex = px - along * ux;
          final ey = py - along * uy;
          final ez = pz - along * uz;
          dev = math.sqrt(ex * ex + ey * ey + ez * ez);
        }
        if (dev > maxDev) maxDev = dev;
      }
      if (maxDev > 0.05) {
        warnings.add('Движение слайдера не по прямой');
      }
    case 'dolly':
      final heights = prepared.map((e) => e.height);
      if (heights.reduce(math.max) - heights.reduce(math.min) > 0.01) {
        warnings.add('Тележка движется по плоскости: высота камеры меняется');
      }
    case 'crane':
      final maxH = prepared.map((e) => e.height).reduce(math.max);
      if (maxH > craneMaxHeight + 1e-6) {
        warnings.add(
            'Высота крана ${maxH.toStringAsFixed(2)} м выше ограничения ${craneMaxHeight.toStringAsFixed(2)} м');
      }
    default:
      break;
  }
  return warnings;
}
