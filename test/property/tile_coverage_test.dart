/// Property-based test for tile coverage completeness.
///
/// **Feature: gaffers-pad-lighting-editor, Property 44: Tile Coverage Completeness**
///
/// **Validates: Requirements 76.3**
///
/// Requirement 76.3: For any plan exported with tiled printing, the union of
/// all tiles should cover the entire plan area with specified overlap margins.
///
/// The test exercises the tile-coordinate calculation logic that is used by
/// [PlanExporter._buildTiledDocument] without requiring a real Flutter render
/// tree (no [RenderRepaintBoundary] needed).  The helper [computeTileRects]
/// below is a pure-Dart re-implementation of the same arithmetic that lives
/// in the production code.
library;

import 'dart:collection';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'test_utils.dart';

// ---------------------------------------------------------------------------
// Pure-Dart mirror of the tile-calculation logic in PlanExporter
// ---------------------------------------------------------------------------

/// Represents an axis-aligned rectangle in pixel space.
class TileRect {
  const TileRect({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final int x;
  final int y;
  final int width;
  final int height;

  int get right => x + width;
  int get bottom => y + height;

  @override
  String toString() => 'TileRect($x, $y, ${width}x$height)';
}

/// Mirrors the tile-calculation arithmetic from [PlanExporter._buildTiledDocument].
///
/// Given an image of size [imgWidth] × [imgHeight] split into [tilesX] × [tilesY]
/// tiles with [overlapFraction] overlap, returns the source rectangle for every
/// tile in row-major order.
List<TileRect> computeTileRects({
  required int imgWidth,
  required int imgHeight,
  required int tilesX,
  required int tilesY,
  required double overlapFraction,
}) {
  assert(imgWidth > 0 && imgHeight > 0);
  assert(tilesX > 0 && tilesY > 0);
  assert(overlapFraction >= 0.0 && overlapFraction < 1.0);

  final double baseTileW = imgWidth / tilesX;
  final double baseTileH = imgHeight / tilesY;
  final int overlapX = (baseTileW * overlapFraction).round();
  final int overlapY = (baseTileH * overlapFraction).round();
  final int tileW = (baseTileW + overlapX).round().clamp(1, imgWidth);
  final int tileH = (baseTileH + overlapY).round().clamp(1, imgHeight);

  // Precompute column starts cumulatively, ensuring no gap after the previous
  // tile's actual end position (Req 76.3).
  final colStarts = <int>[0];
  for (var col = 1; col < tilesX; col++) {
    final nominal = (col * baseTileW - overlapX / 2).round();
    final prevEnd =
        colStarts[col - 1] + tileW.clamp(1, imgWidth - colStarts[col - 1]);
    final minStart = prevEnd - overlapX;
    colStarts.add(nominal.clamp(0, imgWidth - 1).clamp(0, minStart));
  }

  // Precompute row starts cumulatively, ensuring no gap after the previous
  // tile's actual end position (Req 76.3).
  final rowStarts = <int>[0];
  for (var row = 1; row < tilesY; row++) {
    final nominal = (row * baseTileH - overlapY / 2).round();
    final prevEnd =
        rowStarts[row - 1] + tileH.clamp(1, imgHeight - rowStarts[row - 1]);
    final minStart = prevEnd - overlapY;
    rowStarts.add(nominal.clamp(0, imgHeight - 1).clamp(0, minStart));
  }

  final rects = <TileRect>[];
  for (var row = 0; row < tilesY; row++) {
    for (var col = 0; col < tilesX; col++) {
      final int srcX = colStarts[col];
      final int srcY = rowStarts[row];
      // Last tile in each axis always extends to the image edge (Req 76.3).
      final int srcW = (col == tilesX - 1)
          ? imgWidth - srcX
          : tileW.clamp(1, imgWidth - srcX);
      final int srcH = (row == tilesY - 1)
          ? imgHeight - srcY
          : tileH.clamp(1, imgHeight - srcY);
      rects.add(TileRect(x: srcX, y: srcY, width: srcW, height: srcH));
    }
  }
  return rects;
}

/// Returns true iff the union of [rects] fully covers the rectangle
/// [0, 0, totalWidth, totalHeight].
///
/// Uses a sweep-line algorithm on the distinct y-boundaries of the tiles.
/// For each horizontal band between consecutive y-boundaries, it checks
/// whether the x-intervals of the tiles spanning that band cover [0, totalWidth).
/// This runs in O(n² log n) where n is the number of tiles — fast for n ≤ 64.
bool tilesFullyCover({
  required List<TileRect> rects,
  required int totalWidth,
  required int totalHeight,
}) {
  // Collect all distinct y-boundaries.
  final yBounds = SplayTreeSet<int>()
    ..add(0)
    ..add(totalHeight);
  for (final r in rects) {
    yBounds.add(r.y);
    yBounds.add(r.bottom);
  }

  final yList = yBounds.toList();
  for (var i = 0; i < yList.length - 1; i++) {
    // Pick a representative y inside this band (the band start point).
    final yMid = yList[i];
    // Collect x-intervals of tiles that span this band.
    final xIntervals = <(int, int)>[];
    for (final r in rects) {
      if (r.y <= yMid && yMid < r.bottom) {
        xIntervals.add((r.x, r.right));
      }
    }
    if (!_intervalsCoversRange(xIntervals, 0, totalWidth)) {
      return false;
    }
  }
  return true;
}

/// Returns true iff the union of half-open intervals covers [start, end).
bool _intervalsCoversRange(List<(int, int)> intervals, int start, int end) {
  if (intervals.isEmpty) return false;
  final sorted = List.of(intervals)..sort((a, b) => a.$1.compareTo(b.$1));
  int covered = start;
  for (final (l, r) in sorted) {
    if (l > covered) return false; // gap found
    if (r > covered) covered = r;
    if (covered >= end) return true;
  }
  return covered >= end;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  final random = Random(42); // fixed seed for reproducibility

  // ---------------------------------------------------------------------------
  // Property 44: Tile Coverage Completeness
  // ---------------------------------------------------------------------------

  group('Property 44: Tile Coverage Completeness', () {
    // -------------------------------------------------------------------------
    // Core coverage property (100 random configurations)
    // -------------------------------------------------------------------------
    test(
        'Union of all tile rects covers the entire plan area for random configs',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 44,
        propertyName: 'Tile Coverage Completeness',
        requirements: ['76.3'],
        iterations: 100,
        testFunction: () {
          // Generate a random image size (64–2048 px on each axis)
          final imgWidth = 64 + random.nextInt(1985); // 64..2048
          final imgHeight = 64 + random.nextInt(1985);

          // Generate a random tile grid (1×1 .. 8×8)
          final tilesX = 1 + random.nextInt(8); // 1..8
          final tilesY = 1 + random.nextInt(8);

          // Random overlap fraction in [0, 0.3)
          final overlapFraction = random.nextDouble() * 0.30;

          final rects = computeTileRects(
            imgWidth: imgWidth,
            imgHeight: imgHeight,
            tilesX: tilesX,
            tilesY: tilesY,
            overlapFraction: overlapFraction,
          );

          expect(
            rects.length,
            equals(tilesX * tilesY),
            reason: 'Expected ${tilesX * tilesY} tiles for a $tilesX×$tilesY '
                'grid, but got ${rects.length}',
          );

          for (final r in rects) {
            expect(r.width, greaterThan(0),
                reason: 'Tile must have positive width');
            expect(r.height, greaterThan(0),
                reason: 'Tile must have positive height');
            expect(r.x, greaterThanOrEqualTo(0), reason: 'Tile x must be >= 0');
            expect(r.y, greaterThanOrEqualTo(0), reason: 'Tile y must be >= 0');
            expect(r.right, lessThanOrEqualTo(imgWidth),
                reason: 'Tile right edge must not exceed image width');
            expect(r.bottom, lessThanOrEqualTo(imgHeight),
                reason: 'Tile bottom edge must not exceed image height');
          }

          expect(
            tilesFullyCover(
              rects: rects,
              totalWidth: imgWidth,
              totalHeight: imgHeight,
            ),
            isTrue,
            reason: 'Tiles do not fully cover the plan area '
                '($imgWidth×$imgHeight, grid $tilesX×$tilesY, '
                'overlap ${(overlapFraction * 100).toStringAsFixed(1)}%)',
          );
        },
      );
    });

    // -------------------------------------------------------------------------
    // Edge case: 1×1 grid (single tile = full image)
    // -------------------------------------------------------------------------
    test('Single tile (1×1 grid) always covers the full plan area', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 44,
        propertyName: 'Tile Coverage Completeness – 1×1 grid',
        requirements: ['76.3'],
        iterations: 100,
        testFunction: () {
          final imgWidth = 64 + random.nextInt(1985);
          final imgHeight = 64 + random.nextInt(1985);
          final overlapFraction = random.nextDouble() * 0.30;

          final rects = computeTileRects(
            imgWidth: imgWidth,
            imgHeight: imgHeight,
            tilesX: 1,
            tilesY: 1,
            overlapFraction: overlapFraction,
          );

          expect(rects.length, equals(1));
          final tile = rects.first;
          expect(tile.x, equals(0));
          expect(tile.y, equals(0));
          expect(tile.right, equals(imgWidth));
          expect(tile.bottom, equals(imgHeight));
        },
      );
    });

    // -------------------------------------------------------------------------
    // Edge case: zero overlap still covers the full area
    // -------------------------------------------------------------------------
    test('Tiles with zero overlap still cover the full plan area', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 44,
        propertyName: 'Tile Coverage Completeness – zero overlap',
        requirements: ['76.3'],
        iterations: 100,
        testFunction: () {
          final imgWidth = 64 + random.nextInt(1985);
          final imgHeight = 64 + random.nextInt(1985);
          final tilesX = 1 + random.nextInt(8);
          final tilesY = 1 + random.nextInt(8);

          final rects = computeTileRects(
            imgWidth: imgWidth,
            imgHeight: imgHeight,
            tilesX: tilesX,
            tilesY: tilesY,
            overlapFraction: 0.0,
          );

          expect(rects.length, equals(tilesX * tilesY));

          expect(
            tilesFullyCover(
              rects: rects,
              totalWidth: imgWidth,
              totalHeight: imgHeight,
            ),
            isTrue,
            reason: 'Zero-overlap tiles do not cover plan area '
                '($imgWidth×$imgHeight, grid $tilesX×$tilesY)',
          );
        },
      );
    });

    // -------------------------------------------------------------------------
    // Specific deterministic configuration: 2×2 grid, 1000×800 image, 5% overlap
    // -------------------------------------------------------------------------
    test('2×2 grid with 5% overlap covers a 1000×800 image', () {
      final rects = computeTileRects(
        imgWidth: 1000,
        imgHeight: 800,
        tilesX: 2,
        tilesY: 2,
        overlapFraction: 0.05,
      );

      expect(rects.length, equals(4));

      for (final r in rects) {
        expect(r.x, greaterThanOrEqualTo(0));
        expect(r.y, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(1000));
        expect(r.bottom, lessThanOrEqualTo(800));
      }

      expect(
        tilesFullyCover(rects: rects, totalWidth: 1000, totalHeight: 800),
        isTrue,
        reason: '2×2 tiles must cover the entire 1000×800 plan area',
      );
    });

    // -------------------------------------------------------------------------
    // Specific deterministic configuration: 3×4 grid, large image, 10% overlap
    // -------------------------------------------------------------------------
    test('3×4 grid with 10% overlap covers a 1200×1600 image', () {
      final rects = computeTileRects(
        imgWidth: 1200,
        imgHeight: 1600,
        tilesX: 3,
        tilesY: 4,
        overlapFraction: 0.10,
      );

      expect(rects.length, equals(12));

      for (final r in rects) {
        expect(r.x, greaterThanOrEqualTo(0));
        expect(r.y, greaterThanOrEqualTo(0));
        expect(r.right, lessThanOrEqualTo(1200));
        expect(r.bottom, lessThanOrEqualTo(1600));
        expect(r.width, greaterThan(0));
        expect(r.height, greaterThan(0));
      }

      expect(
        tilesFullyCover(rects: rects, totalWidth: 1200, totalHeight: 1600),
        isTrue,
        reason: '3×4 tiles must cover the entire 1200×1600 plan area',
      );
    });

    // -------------------------------------------------------------------------
    // Overlap invariant: every interior tile overlaps its right neighbour
    // -------------------------------------------------------------------------
    test(
        'Interior tiles overlap their right neighbours when overlapFraction > 0',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 44,
        propertyName:
            'Tile Coverage Completeness – overlap with right neighbour',
        requirements: ['76.3'],
        iterations: 100,
        testFunction: () {
          final imgWidth = 200 + random.nextInt(1800); // 200..2000
          final imgHeight = 200 + random.nextInt(1800);
          final tilesX = 2 + random.nextInt(7); // 2..8
          final tilesY = 1 + random.nextInt(8);
          const overlapFraction = 0.05;

          final rects = computeTileRects(
            imgWidth: imgWidth,
            imgHeight: imgHeight,
            tilesX: tilesX,
            tilesY: tilesY,
            overlapFraction: overlapFraction,
          );

          for (var row = 0; row < tilesY; row++) {
            for (var col = 0; col < tilesX - 1; col++) {
              final leftTile = rects[row * tilesX + col];
              final rightTile = rects[row * tilesX + col + 1];
              expect(
                leftTile.right,
                greaterThan(rightTile.x),
                reason: 'Tile at col $col must overlap tile at col ${col + 1} '
                    '(row $row): leftTile.right=${leftTile.right}, '
                    'rightTile.x=${rightTile.x}',
              );
            }
          }
        },
      );
    });

    // -------------------------------------------------------------------------
    // Overlap invariant: every interior tile overlaps its bottom neighbour
    // -------------------------------------------------------------------------
    test(
        'Interior tiles overlap their bottom neighbours when overlapFraction > 0',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 44,
        propertyName:
            'Tile Coverage Completeness – overlap with bottom neighbour',
        requirements: ['76.3'],
        iterations: 100,
        testFunction: () {
          final imgWidth = 200 + random.nextInt(1800);
          final imgHeight = 200 + random.nextInt(1800);
          final tilesX = 1 + random.nextInt(8);
          final tilesY = 2 + random.nextInt(7); // 2..8
          const overlapFraction = 0.05;

          final rects = computeTileRects(
            imgWidth: imgWidth,
            imgHeight: imgHeight,
            tilesX: tilesX,
            tilesY: tilesY,
            overlapFraction: overlapFraction,
          );

          for (var row = 0; row < tilesY - 1; row++) {
            for (var col = 0; col < tilesX; col++) {
              final topTile = rects[row * tilesX + col];
              final bottomTile = rects[(row + 1) * tilesX + col];
              expect(
                topTile.bottom,
                greaterThan(bottomTile.y),
                reason: 'Tile at row $row must overlap tile at row ${row + 1} '
                    '(col $col): topTile.bottom=${topTile.bottom}, '
                    'bottomTile.y=${bottomTile.y}',
              );
            }
          }
        },
      );
    });
  });
}
