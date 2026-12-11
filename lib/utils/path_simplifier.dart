import 'package:flutter/material.dart';

/// Утилиты для упрощения пути и привязки к сетке.
///
/// Реализует требования 74.2 (упрощение Ramer-Douglas-Peucker) и
/// 74.3 (привязка к сетке 10 см).
class PathSimplifier {
  const PathSimplifier._();

  // ── Ramer-Douglas-Peucker ─────────────────────────────────────────────────

  /// Упрощает список точек алгоритмом Ramer-Douglas-Peucker.
  ///
  /// [points] — входной путь (мировые координаты, метры).
  /// [epsilon] — порог отклонения в метрах (рекомендуется 0.05–0.15 м).
  ///
  /// Возвращает упрощённый список точек сохраняя первую и последнюю.
  /// Если входной список содержит менее 3 точек — возвращает его без изменений.
  static List<Offset> simplifyPath(List<Offset> points, double epsilon) {
    if (points.length < 3) return List.of(points);

    // Найти точку с максимальным перпендикулярным отклонением
    double maxDist = 0;
    int maxIndex = 0;

    final start = points.first;
    final end = points.last;

    for (int i = 1; i < points.length - 1; i++) {
      final dist = _perpendicularDistance(points[i], start, end);
      if (dist > maxDist) {
        maxDist = dist;
        maxIndex = i;
      }
    }

    // Если максимальное отклонение превышает порог — рекурсивно упрощаем обе части
    if (maxDist > epsilon) {
      final left = simplifyPath(points.sublist(0, maxIndex + 1), epsilon);
      final right = simplifyPath(points.sublist(maxIndex), epsilon);
      // Объединяем: убираем дублирующийся стык
      return [...left.sublist(0, left.length - 1), ...right];
    }

    // Иначе весь отрезок заменяется прямой линией start→end
    return [start, end];
  }

  /// Перпендикулярное расстояние от точки [p] до прямой через [a] и [b].
  static double _perpendicularDistance(Offset p, Offset a, Offset b) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq < 1e-12) return (p - a).distance;
    // Площадь параллелограмма / длина основания
    final cross = (b.dx - a.dx) * (a.dy - p.dy) - (a.dx - p.dx) * (b.dy - a.dy);
    return cross.abs() /
        lenSq.abs().clamp(1e-12, double.infinity) *
        lenSq.abs();
  }

  // ── Grid snapping ─────────────────────────────────────────────────────────

  /// Привязывает точку к сетке.
  ///
  /// [point] — точка в мировых координатах (метры).
  /// [gridSize] — шаг сетки (метры). По умолчанию 0.1 м (10 см).
  static Offset snapToGrid(Offset point, [double gridSize = 0.1]) {
    return Offset(
      (point.dx / gridSize).round() * gridSize,
      (point.dy / gridSize).round() * gridSize,
    );
  }

  /// Привязывает все точки списка к сетке.
  static List<Offset> snapAllToGrid(List<Offset> points,
      [double gridSize = 0.1]) {
    return points.map((p) => snapToGrid(p, gridSize)).toList();
  }
}
