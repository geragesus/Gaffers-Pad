import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/calendar_exporter.dart';
import 'package:gaffers_pad/services/production_schedule.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Minimal [ShootingDay] with no shots.
ShootingDay _emptyDay({
  String id = 'day-1',
  required DateTime date,
  String location = '',
  String notes = '',
}) =>
    ShootingDay(
      id: id,
      date: date,
      location: location,
      notes: notes,
    );

/// Build a minimal [ProductionSchedule] for testing.
ProductionSchedule _schedule({
  String id = 'sched-1',
  String projectName = 'Test Project',
  List<ShootingDay> days = const [],
}) =>
    ProductionSchedule(
      id: id,
      projectName: projectName,
      days: days,
    );

String _dateStr(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  final exporter = CalendarExporter();

  // ── VCALENDAR structure ────────────────────────────────────────────────────

  group('VCALENDAR structure (Req 73.1, 73.3)', () {
    test('output begins with BEGIN:VCALENDAR', () {
      final ics = exporter.exportToICS(_schedule());
      expect(ics, startsWith('BEGIN:VCALENDAR'));
    });

    test('output ends with END:VCALENDAR', () {
      final ics = exporter.exportToICS(_schedule()).trimRight();
      expect(ics, endsWith('END:VCALENDAR'));
    });

    test('contains required RFC 5545 VERSION and PRODID', () {
      final ics = exporter.exportToICS(_schedule());
      expect(ics, contains('VERSION:2.0'));
      expect(ics, contains('PRODID:'));
    });

    test('contains CALSCALE:GREGORIAN', () {
      final ics = exporter.exportToICS(_schedule());
      expect(ics, contains('CALSCALE:GREGORIAN'));
    });

    test('empty schedule produces no VEVENT', () {
      final ics = exporter.exportToICS(_schedule());
      expect(ics, isNot(contains('BEGIN:VEVENT')));
    });
  });

  // ── VEVENT per shooting day ────────────────────────────────────────────────

  group('VEVENT per shooting day (Req 73.2, 73.3)', () {
    test('one shooting day produces one VEVENT block', () {
      final day = _emptyDay(date: DateTime(2025, 6, 15));
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 1);
      expect('END:VEVENT'.allMatches(ics).length, 1);
    });

    test('three shooting days produce three VEVENT blocks', () {
      final days = [
        _emptyDay(id: 'd1', date: DateTime(2025, 7, 1)),
        _emptyDay(id: 'd2', date: DateTime(2025, 7, 2)),
        _emptyDay(id: 'd3', date: DateTime(2025, 7, 3)),
      ];
      final ics = exporter.exportToICS(_schedule(days: days));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 3);
    });
  });

  // ── DTSTART / DTEND match shooting day dates ───────────────────────────────

  group('DTSTART / DTEND dates (Req 73.2, 73.3)', () {
    test('DTSTART matches the shooting day date', () {
      final date = DateTime(2025, 9, 20);
      final day = _emptyDay(date: date);
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('DTSTART;VALUE=DATE:${_dateStr(date)}'));
    });

    test('DTEND is the day after DTSTART for an all-day event', () {
      final date = DateTime(2025, 9, 20);
      final nextDay = DateTime(2025, 9, 21);
      final day = _emptyDay(date: date);
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('DTEND;VALUE=DATE:${_dateStr(nextDay)}'));
    });

    test('DTSTART works across a month boundary', () {
      final date = DateTime(2025, 1, 31);
      final nextDay = DateTime(2025, 2, 1);
      final day = _emptyDay(date: date);
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('DTSTART;VALUE=DATE:${_dateStr(date)}'));
      expect(ics, contains('DTEND;VALUE=DATE:${_dateStr(nextDay)}'));
    });

    test('DTSTART works across a year boundary', () {
      final date = DateTime(2025, 12, 31);
      final nextDay = DateTime(2026, 1, 1);
      final day = _emptyDay(date: date);
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('DTSTART;VALUE=DATE:${_dateStr(date)}'));
      expect(ics, contains('DTEND;VALUE=DATE:${_dateStr(nextDay)}'));
    });

    test('multiple days have correct individual DTSTART values', () {
      final dates = [
        DateTime(2025, 3, 10),
        DateTime(2025, 3, 12),
        DateTime(2025, 3, 15),
      ];
      final days = dates
          .asMap()
          .entries
          .map((e) => _emptyDay(id: 'd${e.key}', date: e.value))
          .toList();
      final ics = exporter.exportToICS(_schedule(days: days));

      for (final date in dates) {
        expect(ics, contains('DTSTART;VALUE=DATE:${_dateStr(date)}'));
      }
    });
  });

  // ── SUMMARY contains project name and day number ───────────────────────────

  group('SUMMARY field (Req 73.2)', () {
    test('SUMMARY contains project name', () {
      final day = _emptyDay(date: DateTime(2025, 5, 1));
      final ics = exporter.exportToICS(
        _schedule(projectName: 'My Film', days: [day]),
      );
      expect(ics, contains('My Film'));
    });

    test('SUMMARY contains day number', () {
      final days = [
        _emptyDay(id: 'd1', date: DateTime(2025, 5, 1)),
        _emptyDay(id: 'd2', date: DateTime(2025, 5, 2)),
      ];
      final ics = exporter.exportToICS(_schedule(days: days));
      expect(ics, contains('День 1'));
      expect(ics, contains('День 2'));
    });
  });

  // ── LOCATION field ─────────────────────────────────────────────────────────

  group('LOCATION field (Req 73.2)', () {
    test('LOCATION field present when location is non-empty', () {
      final day = _emptyDay(date: DateTime(2025, 4, 10), location: 'Studio 5');
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('LOCATION:Studio 5'));
    });

    test('LOCATION field absent when location is empty', () {
      final day = _emptyDay(date: DateTime(2025, 4, 10), location: '');
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, isNot(contains('LOCATION:')));
    });

    test('LOCATION with special characters is escaped', () {
      final day =
          _emptyDay(date: DateTime(2025, 4, 11), location: 'Hall, Room 3');
      final ics = exporter.exportToICS(_schedule(days: [day]));
      // Comma must be escaped per RFC 5545
      expect(ics, contains(r'Hall\, Room 3'));
    });
  });

  // ── DESCRIPTION contains notes ─────────────────────────────────────────────

  group('DESCRIPTION field (Req 73.2)', () {
    test('DESCRIPTION absent when no shots and no notes', () {
      final day = _emptyDay(date: DateTime(2025, 6, 1));
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, isNot(contains('DESCRIPTION:')));
    });

    test('DESCRIPTION contains notes when present', () {
      final day = _emptyDay(
        date: DateTime(2025, 6, 2),
        notes: 'Bring extra cables',
      );
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('DESCRIPTION:'));
      expect(ics, contains('Bring extra cables'));
    });
  });

  // ── UID uniqueness ─────────────────────────────────────────────────────────

  group('UID (Req 73.3)', () {
    test('each VEVENT contains a UID field', () {
      final days = [
        _emptyDay(id: 'uid-a', date: DateTime(2025, 8, 1)),
        _emptyDay(id: 'uid-b', date: DateTime(2025, 8, 2)),
      ];
      final ics = exporter.exportToICS(_schedule(days: days));
      expect('UID:'.allMatches(ics).length, 2);
    });

    test('UIDs are based on the day ID', () {
      final day = _emptyDay(id: 'my-day-id', date: DateTime(2025, 8, 3));
      final ics = exporter.exportToICS(_schedule(days: [day]));
      expect(ics, contains('UID:my-day-id@gaffers-pad'));
    });
  });

  // ── CALSCALE and X-WR-CALNAME ──────────────────────────────────────────────

  group('Calendar metadata (Req 73.1, 73.3)', () {
    test('X-WR-CALNAME contains project name', () {
      final ics = exporter.exportToICS(
        _schedule(projectName: 'Epic Movie'),
      );
      expect(ics, contains('X-WR-CALNAME:Epic Movie'));
    });
  });
}
