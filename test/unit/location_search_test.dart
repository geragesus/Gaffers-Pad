import 'package:flutter_test/flutter_test.dart';

import 'package:gaffers_pad/models/project/location.dart';
import 'package:gaffers_pad/services/location_service.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Build a minimal [Location] for testing — no walls/openings/furniture needed.
Location _loc({
  required String id,
  required String name,
  String description = '',
  List<String> tags = const [],
}) =>
    Location(
      id: id,
      name: name,
      description: description,
      tags: tags,
      createdAt: DateTime(2024),
    );

// ---------------------------------------------------------------------------
// Pure search/filter logic extracted from LocationService for unit testing.
// We test the algorithm directly without needing a Riverpod Ref.
// ---------------------------------------------------------------------------

/// Mirrors [LocationService.search] so we can test it without a Ref.
List<Location> _search(
  List<Location> locations,
  String query, {
  List<String> tags = const [],
  TagFilterMode tagFilterMode = TagFilterMode.and,
}) {
  var result = locations;

  if (query.isNotEmpty) {
    final q = query.toLowerCase();
    result = result
        .where((l) =>
            l.name.toLowerCase().contains(q) ||
            l.description.toLowerCase().contains(q))
        .toList();
  }

  if (tags.isNotEmpty) {
    result = switch (tagFilterMode) {
      TagFilterMode.and =>
        result.where((l) => tags.every((t) => l.tags.contains(t))).toList(),
      TagFilterMode.or =>
        result.where((l) => tags.any((t) => l.tags.contains(t))).toList(),
    };
  }

  return result;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // Sample library used across tests
  final studio = _loc(
    id: '1',
    name: 'Студия А',
    description: 'Большая студия с высокими потолками',
    tags: ['студия', 'интерьер', 'большая'],
  );
  final apartment = _loc(
    id: '2',
    name: 'Квартира',
    description: 'Жилое помещение',
    tags: ['интерьер', 'жилое'],
  );
  final exterior = _loc(
    id: '3',
    name: 'Улица',
    description: 'Экстерьер, дневной свет',
    tags: ['экстерьер', 'натура'],
  );
  final smallStudio = _loc(
    id: '4',
    name: 'Студия Б',
    description: 'Маленькая студия',
    tags: ['студия', 'маленькая'],
  );

  final all = [studio, apartment, exterior, smallStudio];

  // ── Text search ──────────────────────────────────────────────────────────

  group('Text search (Req 51.2)', () {
    test('empty query returns all locations', () {
      final result = _search(all, '');
      expect(result, hasLength(4));
    });

    test('search by name (case-insensitive)', () {
      final result = _search(all, 'студия');
      expect(result.map((l) => l.id), containsAll(['1', '4']));
      expect(result, hasLength(2));
    });

    test('search by description', () {
      final result = _search(all, 'дневной');
      expect(result.map((l) => l.id), contains('3'));
      expect(result, hasLength(1));
    });

    test('search is case-insensitive', () {
      final lower = _search(all, 'студия а');
      final upper = _search(all, 'СТУДИЯ А');
      expect(lower.map((l) => l.id), equals(upper.map((l) => l.id)));
    });

    test('no match returns empty list', () {
      final result = _search(all, 'несуществующее');
      expect(result, isEmpty);
    });

    test('partial name match works', () {
      final result = _search(all, 'квар');
      expect(result.map((l) => l.id), contains('2'));
    });
  });

  // ── Tag filter — AND mode ────────────────────────────────────────────────

  group('Tag filter AND mode (Req 51.3, 30.4)', () {
    test('single tag filter returns matching locations', () {
      final result = _search(all, '', tags: ['студия']);
      expect(result.map((l) => l.id), containsAll(['1', '4']));
      expect(result, hasLength(2));
    });

    test('AND filter requires all tags to be present', () {
      final result = _search(all, '',
          tags: ['студия', 'большая'], tagFilterMode: TagFilterMode.and);
      expect(result.map((l) => l.id), equals(['1']));
    });

    test('AND filter with no matching combination returns empty', () {
      final result = _search(all, '',
          tags: ['студия', 'жилое'], tagFilterMode: TagFilterMode.and);
      expect(result, isEmpty);
    });

    test('empty tag list returns all (no tag filter applied)', () {
      final result = _search(all, '', tags: []);
      expect(result, hasLength(4));
    });
  });

  // ── Tag filter — OR mode ─────────────────────────────────────────────────

  group('Tag filter OR mode (Req 30.4)', () {
    test('OR filter returns locations with any of the tags', () {
      final result = _search(all, '',
          tags: ['студия', 'жилое'], tagFilterMode: TagFilterMode.or);
      // studio, smallStudio have 'студия'; apartment has 'жилое'
      expect(result.map((l) => l.id), containsAll(['1', '2', '4']));
      expect(result, hasLength(3));
    });

    test('OR filter with single tag behaves like AND', () {
      final andResult = _search(all, '',
          tags: ['экстерьер'], tagFilterMode: TagFilterMode.and);
      final orResult = _search(all, '',
          tags: ['экстерьер'], tagFilterMode: TagFilterMode.or);
      expect(andResult.map((l) => l.id), equals(orResult.map((l) => l.id)));
    });

    test('OR filter with no matching tags returns empty', () {
      final result = _search(all, '',
          tags: ['несуществующий'], tagFilterMode: TagFilterMode.or);
      expect(result, isEmpty);
    });
  });

  // ── Combined text + tag filter ───────────────────────────────────────────

  group('Combined text + tag filter', () {
    test('text and tag filter are applied together', () {
      // Query matches both studios; tag 'большая' narrows to studio А only
      final result = _search(all, 'студия', tags: ['большая']);
      expect(result.map((l) => l.id), equals(['1']));
    });

    test('text filter with OR tags', () {
      final result = _search(all, 'студия',
          tags: ['большая', 'маленькая'], tagFilterMode: TagFilterMode.or);
      expect(result.map((l) => l.id), containsAll(['1', '4']));
      expect(result, hasLength(2));
    });
  });

  // ── TagFilterMode enum ───────────────────────────────────────────────────

  group('TagFilterMode', () {
    test('default mode is AND', () {
      // Calling without tagFilterMode should default to AND behaviour
      final andExplicit = _search(all, '',
          tags: ['студия', 'большая'], tagFilterMode: TagFilterMode.and);
      final andDefault = _search(all, '', tags: ['студия', 'большая']);
      expect(andExplicit.map((l) => l.id), equals(andDefault.map((l) => l.id)));
    });
  });
}
