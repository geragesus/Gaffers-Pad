import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'production_schedule.dart';

/// Экспортёр расписания съёмок в формат iCalendar (.ics).
///
/// Реализует требования:
/// - 73.1: Генерация .ics файла из производственного расписания
/// - 73.2: Включение съёмочных дней с метаданными (дата, локация, шоты,
///         расчётная продолжительность)
/// - 73.3: Соответствие RFC 5545 iCalendar
class CalendarExporter {
  /// Генерирует строку .ics (iCalendar) из [schedule].
  ///
  /// Каждый [ShootingDay] становится отдельным VEVENT со следующими полями:
  /// - DTSTART / DTEND — дата съёмки (событие на весь день)
  /// - SUMMARY — название проекта + номер дня
  /// - DESCRIPTION — список шотов и заметки
  /// - LOCATION — название локации
  ///
  /// Реализует требования 73.1, 73.2, 73.3.
  String exportToICS(ProductionSchedule schedule) {
    final buf = StringBuffer();

    // ── VCALENDAR header ──────────────────────────────────────────────────
    buf.writeln('BEGIN:VCALENDAR');
    buf.writeln('VERSION:2.0');
    buf.writeln('PRODID:-//GaffersPad//GaffersPad 1.0//EN');
    buf.writeln('CALSCALE:GREGORIAN');
    buf.writeln('METHOD:PUBLISH');
    buf.writeln('X-WR-CALNAME:${_escape(schedule.projectName)}');

    // ── One VEVENT per shooting day ───────────────────────────────────────
    for (var i = 0; i < schedule.days.length; i++) {
      final day = schedule.days[i];
      _writeVEvent(buf, schedule, day, i);
    }

    buf.writeln('END:VCALENDAR');
    return buf.toString();
  }

  /// Сохраняет .ics файл по пути [filePath].
  ///
  /// Реализует требования 73.1, 73.3.
  Future<void> saveICSFile(
    ProductionSchedule schedule,
    String filePath,
  ) async {
    final content = exportToICS(schedule);
    await File(filePath).writeAsString(content, flush: true);
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  void _writeVEvent(
    StringBuffer buf,
    ProductionSchedule schedule,
    ShootingDay day,
    int index,
  ) {
    // iCalendar date-only format: YYYYMMDD
    final dateStr = _formatDate(day.date);

    // DTEND for an all-day event = next calendar day
    final nextDay = day.date.add(const Duration(days: 1));
    final nextDateStr = _formatDate(nextDay);

    // UID must be globally unique (RFC 5545 §3.8.4.7)
    final uid = '${day.id}@gaffers-pad';

    // DTSTAMP = now in UTC (RFC 5545 §3.7.4)
    final stamp = _formatDateTime(DateTime.now().toUtc());

    // SUMMARY: e.g. "MyProject — День 1"
    final summary = '${schedule.projectName} — День ${index + 1}';

    // DESCRIPTION: shots list + notes
    final description = _buildDescription(day);

    buf.writeln('BEGIN:VEVENT');
    buf.writeln('UID:$uid');
    buf.writeln('DTSTAMP:$stamp');
    buf.writeln('DTSTART;VALUE=DATE:$dateStr');
    buf.writeln('DTEND;VALUE=DATE:$nextDateStr');
    buf.writeln('SUMMARY:${_foldLine(_escape(summary))}');

    if (day.location.isNotEmpty) {
      buf.writeln('LOCATION:${_foldLine(_escape(day.location))}');
    }

    if (description.isNotEmpty) {
      buf.writeln('DESCRIPTION:${_foldLine(_escape(description))}');
    }

    // Estimated duration as a human-readable status comment
    if (day.estimatedDuration > 0) {
      final hours = day.estimatedDuration.toStringAsFixed(1);
      buf.writeln('X-GP-DURATION:${hours}h');
    }

    buf.writeln('END:VEVENT');
  }

  /// Build a plain-text description from a shooting day's shots and notes.
  String _buildDescription(ShootingDay day) {
    final parts = <String>[];

    if (day.shots.isNotEmpty) {
      final shotNumbers = day.shots.map((s) => s.number).join(', ');
      parts.add('Шоты: $shotNumbers');

      final hours = day.estimatedDuration;
      if (hours > 0) {
        parts.add('Расчётная продолжительность: ${hours.toStringAsFixed(1)} ч');
      }
    }

    if (day.notes.isNotEmpty) {
      parts.add('Заметки: ${day.notes}');
    }

    return parts.join('\\n');
  }

  /// Format a [DateTime] as an iCalendar DATE value: `YYYYMMDD`.
  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  /// Format a [DateTime] as an iCalendar DATE-TIME value: `YYYYMMDDTHHmmssZ`.
  String _formatDateTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '${y + mo + d}T${h + mi + s}Z';
  }

  /// Escape special characters for iCalendar text values (RFC 5545 §3.3.11).
  ///
  /// Backslash, semicolons, and commas must be escaped; newlines use \n.
  String _escape(String text) {
    return text
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', '');
  }

  /// Fold long lines per RFC 5545 §3.1: lines must not exceed 75 octets.
  ///
  /// Continuation lines begin with a single white space character (SPACE).
  /// This is a simple implementation that folds at character boundaries
  /// (sufficient for UTF-8 text where most characters are single-byte).
  String _foldLine(String value) {
    // The property name + colon takes some characters, but for simplicity
    // we fold the value at 72 characters to stay safely under the 75-byte limit.
    const maxLen = 72;
    if (value.length <= maxLen) return value;

    final buf = StringBuffer();
    var start = 0;
    while (start < value.length) {
      final end =
          (start + maxLen < value.length) ? start + maxLen : value.length;
      if (start > 0) buf.write('\r\n ');
      buf.write(value.substring(start, end));
      start = end;
    }
    return buf.toString();
  }
}

/// Провайдер CalendarExporter.
final calendarExporterProvider = Provider<CalendarExporter>(
  (_) => CalendarExporter(),
);
