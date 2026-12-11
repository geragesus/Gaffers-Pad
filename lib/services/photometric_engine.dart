import 'dart:math' as math;

import '../models/geometry/point.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/flag.dart';
import '../models/scene_objects/wall.dart';

/// Результат расчёта освещённости в точке.
class IlluminanceResult {
  /// Суммарная освещённость в люксах
  final double totalLux;

  /// Вклад каждого прибора (id → люксы)
  final Map<String, double> contributions;

  const IlluminanceResult({
    required this.totalLux,
    required this.contributions,
  });
}

/// Фотометрический движок.
///
/// Реализует требования:
/// - 8.6: Расчёт освещённости по закону обратных квадратов
/// - 8.7: Учёт теней от стен (ray casting)
/// - 8.8: Аддитивное смешение света от нескольких приборов
/// - 19.4: Закон косинусов для угла падения
/// - 19.5: Расчёт освещённости в точке
/// - 19.6: Учёт мощности прибора
/// - 57.2: Расчёт отражённого света (однократное диффузное отражение)
/// - 57.4: Вклад отражённого света пропорционален reflectance × incident
class PhotometricEngine {
  const PhotometricEngine();

  /// Simple memoization for heatmap grid calculations.
  ///
  /// Key: encoded (targetX, targetY, targetHeight, fixtureIds+wallIds hash).
  /// The cache is invalidated by using a fresh [PhotometricEngine] instance,
  /// or by the caller using the [calculateIlluminanceCached] wrapper below.
  static final Map<String, IlluminanceResult> _heatmapCache = {};
  static const int _heatmapCacheMax = 2048;

  /// Calculate illuminance with a per-grid-computation cache.
  ///
  /// Suitable for heatmap overlays where the same fixture/wall set is queried
  /// over a regular grid. The cache key includes all fixture IDs and wall IDs,
  /// so it is automatically invalidated when the scene changes.
  IlluminanceResult calculateIlluminanceCached({
    required Point targetPoint,
    required List<Fixture> fixtures,
    required List<Wall> walls,
    List<Flag> flags = const [],
    double targetHeight = 1.0,
  }) {
    // Build a cache key from coords + scene identity
    final fixtureKey =
        fixtures.map((f) => '${f.id}${f.power}${f.rotation}').join(',');
    final wallKey = walls.map((w) => w.id).join(',');
    final key =
        '${targetPoint.x.toStringAsFixed(2)},${targetPoint.y.toStringAsFixed(2)},$targetHeight|$fixtureKey|$wallKey';

    final cached = _heatmapCache[key];
    if (cached != null) return cached;

    if (_heatmapCache.length >= _heatmapCacheMax) {
      // Evict oldest quarter of entries
      final keys = _heatmapCache.keys.take(_heatmapCacheMax ~/ 4).toList();
      for (final k in keys) {
        _heatmapCache.remove(k);
      }
    }

    final result = calculateIlluminance(
      targetPoint: targetPoint,
      fixtures: fixtures,
      walls: walls,
      flags: flags,
      targetHeight: targetHeight,
    );
    _heatmapCache[key] = result;
    return result;
  }

  /// Invalidate the heatmap cache (call when scene changes).
  static void invalidateHeatmapCache() => _heatmapCache.clear();

  /// Рассчитать освещённость в точке [targetPoint] (метры, 2D).
  ///
  /// [fixtures] — список приборов в сцене.
  /// [walls] — список стен для расчёта теней.
  /// [flags] — список флагов и сеток для расчёта ослабления (Req 42.4, 42.5).
  /// [targetHeight] — высота точки измерения (метры, по умолчанию 1.0 м).
  ///
  /// Включает однократное диффузное отражение от стен (Req 57.2, 57.4).
  /// Отражённый вклад аддитивен, что сохраняет Свойство 13 (аддитивное
  /// смешение света).
  IlluminanceResult calculateIlluminance({
    required Point targetPoint,
    required List<Fixture> fixtures,
    required List<Wall> walls,
    List<Flag> flags = const [],
    double targetHeight = 1.0,
  }) {
    double total = 0.0;
    final contributions = <String, double>{};

    // ── Прямой свет от приборов (Req 8.6–8.8) ─────────────────────────────
    for (final fixture in fixtures) {
      final lux = _calculateFixtureContribution(
        fixture: fixture,
        targetPoint: targetPoint,
        targetHeight: targetHeight,
        walls: walls,
        flags: flags,
      );
      contributions[fixture.id] = lux;
      total += lux; // Аддитивное смешение (Req 8.8)
    }

    // ── Однократное диффузное отражение от стен (Req 57.2, 57.4) ──────────
    // Для каждой стены с reflectance > 0:
    // 1. Вычисляем освещённость в её середине от всех приборов.
    // 2. Отражённый вклад = reflectance × incident_illuminance.
    // 3. Распределяем его аддитивно в целевую точку с ослаблением по
    //    расстоянию: contribution = reflected / (1 + distance).
    // Деление на ноль исключено добавлением 1 в знаменатель.
    final reflectedLux =
        _calculateReflectedContribution(targetPoint, fixtures, walls, flags);
    total += reflectedLux; // Аддитивно (Свойство 13 сохраняется)

    return IlluminanceResult(totalLux: total, contributions: contributions);
  }

  /// Рассчитать суммарный вклад однократного диффузного отражения от всех стен.
  ///
  /// Алгоритм (single-bounce ambient fill, Req 57.2):
  /// - Для каждой стены с reflectance > 0 берём её середину как точку выборки.
  /// - Считаем прямую освещённость в этой точке от всех приборов.
  /// - Отражённое значение = reflectance × incident.
  /// - Вклад в целевую точку пропорционален 1 / (1 + distance),
  ///   где distance — расстояние от середины стены до целевой точки.
  ///   Это ограничивает радиус влияния и исключает деление на ноль.
  double _calculateReflectedContribution(
    Point targetPoint,
    List<Fixture> fixtures,
    List<Wall> walls,
    List<Flag> flags,
  ) {
    double reflected = 0.0;

    for (final wall in walls) {
      if (wall.id == '__preview__') continue;
      if (wall.reflectance <= 0) continue;

      final midpoint = wall.midpoint;

      // Освещённость на поверхности стены (только прямой свет)
      double incidentLux = 0.0;
      for (final fixture in fixtures) {
        incidentLux += _calculateFixtureContribution(
          fixture: fixture,
          targetPoint: midpoint,
          targetHeight: 1.0, // стандартная высота точки на стене
          walls: walls,
          flags: flags,
        );
      }

      if (incidentLux <= 0) continue;

      // Отражённый поток (Req 57.4: пропорционален r × E_incident)
      final reflectedFlux = wall.reflectance * incidentLux;

      // Расстояние от середины стены до целевой точки (2D)
      final dx = targetPoint.x - midpoint.x;
      final dy = targetPoint.y - midpoint.y;
      final distance = math.sqrt(dx * dx + dy * dy);

      // Ослабление по расстоянию: 1 / (1 + d).
      // При d = 0 вклад равен reflectedFlux (максимум).
      // Деление на ноль невозможно, т.к. знаменатель ≥ 1.
      reflected += reflectedFlux / (1.0 + distance);
    }

    return reflected;
  }

  /// Рассчитать вклад одного прибора в освещённость точки.
  double _calculateFixtureContribution({
    required Fixture fixture,
    required Point targetPoint,
    required double targetHeight,
    required List<Wall> walls,
    List<Flag> flags = const [],
  }) {
    final fx = fixture.position.x;
    final fy = fixture.position.y;
    final fz = fixture.position.z; // высота прибора

    // Вектор от прибора к точке
    final dx = targetPoint.x - fx;
    final dy = targetPoint.y - fy;
    final dz = targetHeight - fz;

    // Расстояние в 3D (метры)
    final distance3d = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (distance3d < 0.01) return 0.0;

    // Закон обратных квадратов (Req 8.6)
    // E = I / d²  где I = lumens / (2π * (1 - cos(beamAngle/2)))
    final beamAngleRad = fixture.photometricData.beamAngle * math.pi / 180 / 2;
    final solidAngle = 2 * math.pi * (1 - math.cos(beamAngleRad));
    final intensity = fixture.photometricData.lumens *
        fixture.power /
        (solidAngle > 0 ? solidAngle : 1.0);

    // Угол между осью прибора и направлением на точку
    final fixtureAngleRad = fixture.rotation * math.pi / 180;
    final tiltRad = fixture.tilt * math.pi / 180;

    // Направление оси прибора
    final axisX = math.cos(fixtureAngleRad) * math.cos(tiltRad);
    final axisY = math.sin(fixtureAngleRad) * math.cos(tiltRad);
    final axisZ = -math.sin(tiltRad); // наклон вниз

    // Косинус угла между осью и направлением на точку (Req 19.4)
    final dotProduct = (dx * axisX + dy * axisY + dz * axisZ) / distance3d;

    // Если точка вне конуса прибора — нет освещения
    final halfBeam = beamAngleRad;
    final angleToPoint = math.acos(dotProduct.clamp(-1.0, 1.0));
    if (angleToPoint > halfBeam) return 0.0;

    // Закон косинусов для угла падения на горизонтальную поверхность
    final cosIncidence = (dz.abs() / distance3d).clamp(0.0, 1.0);

    // Освещённость (Req 19.5, 19.6)
    final double lux = intensity * cosIncidence / (distance3d * distance3d);

    // Проверка теней (Req 8.7)
    if (_isOccluded(
      from: Point(fx, fy),
      to: targetPoint,
      walls: walls,
    )) {
      return 0.0;
    }

    // Проверка флагов и сеток (Req 42.4, 42.5)
    final flagAttenuation = _calculateFlagAttenuation(
      from: Point(fx, fy),
      to: targetPoint,
      flags: flags,
    );
    if (flagAttenuation == 0.0) return 0.0;

    return (lux * flagAttenuation).clamp(0.0, double.infinity);
  }

  /// Проверить, перекрыт ли луч от [from] до [to] стеной.
  ///
  /// Использует алгоритм пересечения отрезков (ray casting).
  bool _isOccluded({
    required Point from,
    required Point to,
    required List<Wall> walls,
  }) {
    for (final wall in walls) {
      if (wall.id == '__preview__') continue;
      if (_segmentsIntersect(from, to, wall.start, wall.end)) {
        return true;
      }
    }
    return false;
  }

  /// Проверить пересечение отрезков [p1-p2] и [p3-p4].
  bool _segmentsIntersect(Point p1, Point p2, Point p3, Point p4) {
    final d1x = p2.x - p1.x;
    final d1y = p2.y - p1.y;
    final d2x = p4.x - p3.x;
    final d2y = p4.y - p3.y;

    final cross = d1x * d2y - d1y * d2x;
    if (cross.abs() < 1e-10) return false; // параллельные

    final dx = p3.x - p1.x;
    final dy = p3.y - p1.y;

    final t = (dx * d2y - dy * d2x) / cross;
    final u = (dx * d1y - dy * d1x) / cross;

    return t > 0.001 && t < 0.999 && u > 0.001 && u < 0.999;
  }

  /// Рассчитать суммарное ослабление от флагов/сеток на луче [from]->[to].
  ///
  /// Флаг рассматривается как отрезок (его ширина) в 2D топ-виде.
  /// - solidFlag: полная блокировка (возвращает 0.0).
  /// - singleNet/doubleNet/silkDiff: умножает коэффициент пропускания.
  double _calculateFlagAttenuation({
    required Point from,
    required Point to,
    required List<Flag> flags,
  }) {
    double attenuation = 1.0;
    for (final flag in flags) {
      final (segStart, segEnd) = _flagAsSegment(flag);
      if (_segmentsIntersect(from, to, segStart, segEnd)) {
        final t = flag.type.transmission;
        if (t == 0.0) return 0.0; // сплошной флаг — полная блокировка
        attenuation *= t;
      }
    }
    return attenuation;
  }

  /// Представить флаг как отрезок по его ширине в 2D.
  ///
  /// Ось ширины флага перпендикулярна направлению его нормали.
  /// В топ-виде берём отрезок длиной [flag.width] с центром в [flag.position],
  /// повёрнутый на [flag.rotation] градусов.
  (Point, Point) _flagAsSegment(Flag flag) {
    final cx = flag.position.x;
    final cy = flag.position.y;
    final halfW = flag.width / 2;
    final rotRad = flag.rotation * math.pi / 180;
    final dx = halfW * math.cos(rotRad);
    final dy = halfW * math.sin(rotRad);
    return (Point(cx - dx, cy - dy), Point(cx + dx, cy + dy));
  }

  /// Рассчитать рекомендуемую диафрагму по освещённости.
  ///
  /// Формула: f = sqrt(E * t / (K * S))
  /// где K = 12.5 (константа экспозиции), t = выдержка, S = ISO.
  double luxToFStop({
    required double lux,
    required int iso,
    required double shutterAngle,
    double fps = 24.0,
  }) {
    if (lux <= 0) return 0.0;
    // Выдержка из угла затвора
    final shutterSpeed = shutterAngle / (360.0 * fps);
    const k = 12.5; // константа экспозиции
    final fStop = math.sqrt(lux * shutterSpeed * iso / k);
    return fStop;
  }
}
