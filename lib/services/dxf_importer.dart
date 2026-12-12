import 'package:flutter/foundation.dart';

/// Отрезок, извлечённый из DXF-файла.
///
/// Каждый сегмент описывает начальную и конечную точку в системе координат DXF.
@immutable
class DxfSegment {
  /// Начальная точка в системе координат DXF.
  final ({double x, double y}) start;

  /// Конечная точка в системе координат DXF.
  final ({double x, double y}) end;

  const DxfSegment({required this.start, required this.end});

  @override
  String toString() => 'DxfSegment(${start.x},${start.y} → ${end.x},${end.y})';
}

/// Лёгкий парсер DXF ASCII формата (Requirement 52.1, 52.2).
///
/// Поддерживает сущности:
/// - LINE   (группы 10/20 = начало X/Y, 11/21 = конец X/Y)
/// - LWPOLYLINE (пары группы 10/20 для каждой вершины)
/// - POLYLINE + VERTEX (группы 10/20 каждой вершины VERTEX)
///
/// Не требует сторонних библиотек — разбор основан на чтении
/// «group code / value» пар стандарта AutoCAD DXF R12–R2018.
class DxfImporter {
  /// Разобрать DXF-файл и вернуть список отрезков.
  ///
  /// [content] — содержимое DXF-файла в виде строки.
  /// Выбрасывает [FormatException] если файл явно не является DXF.
  List<DxfSegment> parse(String content) {
    final lines = content
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((l) => l.trim())
        .toList();

    // Минимальная валидация: должна присутствовать секция ENTITIES или SECTION
    final hasDxfMarker = lines.any(
      (l) => l.toUpperCase() == 'ENTITIES' || l.toUpperCase() == 'SECTION',
    );
    if (!hasDxfMarker) {
      throw const FormatException(
        'Файл не является DXF: отсутствуют секции SECTION/ENTITIES',
      );
    }

    // Строим список пар (groupCode, value)
    final pairs = _buildPairs(lines);

    return _extractSegments(pairs);
  }

  // ── Разбор пар group-code / value ─────────────────────────────────────

  /// Преобразовать список строк в пары (код, значение).
  List<({int code, String value})> _buildPairs(List<String> lines) {
    final pairs = <({int code, String value})>[];
    for (var i = 0; i + 1 < lines.length; i += 2) {
      final code = int.tryParse(lines[i]);
      if (code == null) {
        // Некорректная пара — пропускаем одну строку
        i -= 1;
        continue;
      }
      pairs.add((code: code, value: lines[i + 1]));
    }
    return pairs;
  }

  // ── Извлечение сегментов из пар ────────────────────────────────────────

  List<DxfSegment> _extractSegments(
    List<({int code, String value})> pairs,
  ) {
    final segments = <DxfSegment>[];

    bool inEntities = false;
    String? currentEntity; // LINE | LWPOLYLINE | POLYLINE | VERTEX | SEQEND

    // Для LINE
    double? x0, y0, x1, y1;

    // Для LWPOLYLINE / POLYLINE-VERTEX — список вершин
    final vertices = <({double x, double y})>[];
    bool lwClosed = false;

    // Для POLYLINE: ждём VERTEX-ы до SEQEND
    bool collectingPolyline = false;

    for (var i = 0; i < pairs.length; i++) {
      final p = pairs[i];

      // ── Навигация по секциям ──────────────────────────────────────────
      if (p.code == 0) {
        final entity = p.value.toUpperCase();

        void flushCurrent() {
          _flushEntity(
            currentEntity: collectingPolyline ? 'POLYLINE' : currentEntity,
            x0: x0,
            y0: y0,
            x1: x1,
            y1: y1,
            vertices: vertices,
            lwClosed: lwClosed,
            collectingPolyline: collectingPolyline,
            segments: segments,
          );
        }

        if (entity == 'SECTION') {
          flushCurrent();
          inEntities = false;
          collectingPolyline = false;
          vertices.clear();
          lwClosed = false;
          x0 = y0 = x1 = y1 = null;
          currentEntity = null;
          continue;
        }
        if (entity == 'ENDSEC') {
          flushCurrent();
          inEntities = false;
          collectingPolyline = false;
          vertices.clear();
          lwClosed = false;
          x0 = y0 = x1 = y1 = null;
          currentEntity = null;
          continue;
        }
        if (entity == 'ENTITIES') {
          inEntities = true;
          currentEntity = null;
          continue;
        }
        if (!inEntities) continue;

        if (entity == 'EOF') break;

        // VERTEX внутри POLYLINE: вершины накапливаются, сброс только
        // координат текущей вершины (исправление AUDIT C12).
        if (entity == 'VERTEX' && collectingPolyline) {
          currentEntity = 'VERTEX';
          x0 = y0 = null;
          continue;
        }

        // Любая другая сущность завершает предыдущую.
        flushCurrent();
        x0 = y0 = x1 = y1 = null;
        vertices.clear();
        lwClosed = false;
        collectingPolyline = false;

        if (entity == 'SEQEND') {
          currentEntity = null;
          continue;
        }
        if (entity == 'LINE' || entity == 'LWPOLYLINE' || entity == 'POLYLINE') {
          currentEntity = entity;
          if (entity == 'POLYLINE') collectingPolyline = true;
        } else {
          currentEntity = null;
        }
        continue;
      }

      if (!inEntities || currentEntity == null) continue;

      // ── Группы координат ─────────────────────────────────────────────
      switch (p.code) {
        case 10:
          if (currentEntity == 'LINE') {
            x0 = double.tryParse(p.value);
          } else if (currentEntity == 'LWPOLYLINE' ||
              currentEntity == 'VERTEX') {
            // Группа 10 открывает новую вершину — X
            // Будем добавлять вершину когда получим оба координата
            x0 = double.tryParse(p.value);
          }
        case 20:
          if (currentEntity == 'LINE') {
            y0 = double.tryParse(p.value);
          } else if (currentEntity == 'LWPOLYLINE' ||
              currentEntity == 'VERTEX') {
            y0 = double.tryParse(p.value);
            // Вершина готова
            if (x0 != null && y0 != null) {
              vertices.add((x: x0, y: y0));
              x0 = null;
              y0 = null;
            }
          }
        case 11:
          if (currentEntity == 'LINE') x1 = double.tryParse(p.value);
        case 21:
          if (currentEntity == 'LINE') y1 = double.tryParse(p.value);
        case 70:
          // Флаги замкнутости: бит 0 = closed (LWPOLYLINE и POLYLINE)
          if (currentEntity == 'LWPOLYLINE' || currentEntity == 'POLYLINE') {
            final flags = int.tryParse(p.value) ?? 0;
            lwClosed = (flags & 1) != 0;
          }
      }
    }

    // Сохраняем последнюю незакрытую сущность
    _flushEntity(
      currentEntity: collectingPolyline ? 'POLYLINE' : currentEntity,
      x0: x0,
      y0: y0,
      x1: x1,
      y1: y1,
      vertices: vertices,
      lwClosed: lwClosed,
      collectingPolyline: collectingPolyline,
      segments: segments,
    );

    return segments;
  }

  // ── Финализация сущности ──────────────────────────────────────────────

  void _flushEntity({
    required String? currentEntity,
    required double? x0,
    required double? y0,
    required double? x1,
    required double? y1,
    required List<({double x, double y})> vertices,
    required bool lwClosed,
    required bool collectingPolyline,
    required List<DxfSegment> segments,
  }) {
    if (currentEntity == null) return;

    switch (currentEntity.toUpperCase()) {
      case 'LINE':
        if (x0 != null && y0 != null && x1 != null && y1 != null) {
          segments.add(DxfSegment(
            start: (x: x0, y: y0),
            end: (x: x1, y: y1),
          ));
        }

      case 'LWPOLYLINE':
        _polylineToSegments(vertices, lwClosed, segments);

      case 'POLYLINE':
        // Вершины собраны через VERTEX-сущности
        _polylineToSegments(vertices, lwClosed, segments);
    }
  }

  /// Преобразовать список вершин полилинии в список отрезков.
  void _polylineToSegments(
    List<({double x, double y})> vertices,
    bool closed,
    List<DxfSegment> segments,
  ) {
    if (vertices.length < 2) return;

    for (var i = 0; i < vertices.length - 1; i++) {
      segments.add(DxfSegment(
        start: vertices[i],
        end: vertices[i + 1],
      ));
    }

    // Замкнуть полилинию
    if (closed && vertices.length >= 3) {
      segments.add(DxfSegment(
        start: vertices.last,
        end: vertices.first,
      ));
    }
  }
}
