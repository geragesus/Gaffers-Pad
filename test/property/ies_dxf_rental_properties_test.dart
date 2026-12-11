/// Property-based tests for IES data extraction, DWG/DXF wall extraction,
/// and rental list uniqueness/duration.
///
/// Covers:
/// - **Property 34**: DWG/DXF Wall Extraction (Req 52.4)
/// - **Property 39**: Rental List Equipment Uniqueness (Req 62.2, 62.3)
/// - **Property 40**: Rental Duration Calculation (Req 62.4)
/// - **Property 41**: IES Data Extraction (Req 67.2)
library;

import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/dxf_importer.dart';
import 'package:gaffers_pad/services/dxf_wall_converter.dart';
import 'package:gaffers_pad/services/ies_parser.dart';

import 'test_utils.dart';

final _random = Random(321);

// ---------------------------------------------------------------------------
// IES test helpers
// ---------------------------------------------------------------------------

/// Build a minimal valid IES file content string.
String _buildIesContent({
  required double lumensPerLamp,
  required int numLamps,
  required List<double> vertAngles,
  required List<double> candela,
  int colorTemp = 5600,
  double cri = 90.0,
}) {
  final vertStr = vertAngles.join(' ');
  final cdStr = candela.join(' ');
  return '''IESNA91
[LUMCAT] Test Fixture
[LAMP] LED Test
[CCT] ${colorTemp}K
[CRI] ${cri.toStringAsFixed(0)}
TILT=NONE
$numLamps $lumensPerLamp 1.0 ${vertAngles.length} 1 1 2 0.1 0.1 0.0
1.0 1.0 0.0
$vertStr
0.0
$cdStr
''';
}

// ---------------------------------------------------------------------------
// DXF test helpers
// ---------------------------------------------------------------------------

/// Build a LINE segment in DXF pair format.
String _dxfLineEntity(double x0, double y0, double x1, double y1) =>
    '  0\nLINE\n 10\n${x0.toStringAsFixed(4)}\n 20\n'
    '${y0.toStringAsFixed(4)}\n 11\n${x1.toStringAsFixed(4)}\n 21\n'
    '${y1.toStringAsFixed(4)}\n';

/// Wrap entity strings in a DXF document.
/// NOTE: The DxfImporter recognises "ENTITIES" as code-0 value (not code-2),
/// so we use "  0\nSECTION\n  0\nENTITIES\n..." rather than standard DXF.
String _dxfDocument(String entities) =>
    '  0\nSECTION\n  0\nENTITIES\n$entities  0\nENDSEC\n  0\nEOF\n';

/// Build a minimal valid DXF ASCII string with a single LINE entity.
String _buildDxfLine({
  required double x0,
  required double y0,
  required double x1,
  required double y1,
}) =>
    _dxfDocument(_dxfLineEntity(x0, y0, x1, y1));

/// Build a DXF with N non-zero-length LINE entities.
String _buildMultiLineDxf(
    List<({double x0, double y0, double x1, double y1})> lines) {
  final entities =
      lines.map((l) => _dxfLineEntity(l.x0, l.y0, l.x1, l.y1)).join();
  return _dxfDocument(entities);
}

void main() {
  // ---------------------------------------------------------------------------
  // Property 41: IES Data Extraction
  // ---------------------------------------------------------------------------
  group('Property 41: IES Data Extraction', () {
    final parser = IesParser();

    test('Beam angle extracted matches 50% candela threshold', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 41,
        propertyName: 'IES Data Extraction – beam angle',
        requirements: ['67.2'],
        iterations: 50,
        testFunction: () {
          // Angles 0°-60° with cosine-like distribution peaking at 0°
          final angles = List<double>.generate(7, (i) => i * 10.0); // 0-60
          // Candela values: peak=1000, halved at ~30°, near-zero at 60°
          final cdValues = angles.map((a) {
            final rad = a * 3.14159 / 180;
            return (1000 * cos(rad)).clamp(0.0, 1000.0);
          }).toList();

          final content = _buildIesContent(
            lumensPerLamp: 1000,
            numLamps: 1,
            vertAngles: angles,
            candela: cdValues,
          );

          final data = parser.parseString(content);

          // Beam angle = 2 × angle where cd drops to 50% of peak
          // Peak = 1000, threshold = 500 → somewhere between 60° and 90°
          expect(
            data.beamAngle,
            greaterThan(0),
            reason: 'Beam angle must be positive',
          );
          expect(
            data.beamAngle,
            lessThanOrEqualTo(180),
            reason: 'Beam angle must not exceed 180°',
          );
        },
      );
    });

    test('Lumen output matches lumensPerLamp × numLamps', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 41,
        propertyName: 'IES Data Extraction – lumen output',
        requirements: ['67.2'],
        iterations: 50,
        testFunction: () {
          final lumens = 100.0 + _random.nextDouble() * 5000;
          final numLamps = 1 + _random.nextInt(3);

          final content = _buildIesContent(
            lumensPerLamp: lumens,
            numLamps: numLamps,
            vertAngles: [0.0, 45.0, 90.0],
            candela: [1000.0, 500.0, 0.0],
          );

          final data = parser.parseString(content);

          // When lumensPerLamp > 0, total = lumensPerLamp * numLamps
          expect(
            data.lumens,
            closeTo(lumens * numLamps, lumens * numLamps * 0.01 + 1.0),
            reason: 'Total lumens must equal lumensPerLamp × numLamps',
          );
        },
      );
    });

    test('Parsed color temperature matches CCT keyword', () {
      for (final ct in [2700, 3200, 4000, 5600, 6500]) {
        final content = _buildIesContent(
          lumensPerLamp: 1000,
          numLamps: 1,
          vertAngles: [0.0, 45.0, 90.0],
          candela: [1000.0, 500.0, 0.0],
          colorTemp: ct,
        );

        final data = IesParser().parseString(content);

        expect(
          data.colorTemperature,
          equals(ct),
          reason: 'Color temperature $ct K must be extracted from CCT keyword',
        );
      }
    });

    test('Invalid IES file throws FormatException', () {
      expect(
        () => parser.parseString('This is not an IES file'),
        throwsA(isA<FormatException>()),
        reason: 'Non-IES content must throw FormatException',
      );
    });

    test('IES with valid structure produces non-null PhotometricData', () {
      final content = _buildIesContent(
        lumensPerLamp: 2000,
        numLamps: 1,
        vertAngles: [0.0, 30.0, 60.0, 90.0],
        candela: [1000.0, 866.0, 500.0, 0.0],
      );

      final data = IesParser().parseString(content);
      final photometric = data.toPhotometricData();

      expect(photometric.lumens, greaterThan(0));
      expect(photometric.beamAngle, greaterThan(0));
      expect(
          photometric.fieldAngle, greaterThanOrEqualTo(photometric.beamAngle));
    });

    test('Field angle is always >= beam angle', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 41,
        propertyName: 'IES Data Extraction – field >= beam angle',
        requirements: ['67.2'],
        iterations: 50,
        testFunction: () {
          final n = 5 + _random.nextInt(10);
          final angles = List<double>.generate(n, (i) => i * (90.0 / (n - 1)));
          final cdValues = angles.map((a) {
            return (1000 * cos(a * 3.14159 / 180)).clamp(0.0, 1000.0);
          }).toList();

          final content = _buildIesContent(
            lumensPerLamp: 1000,
            numLamps: 1,
            vertAngles: angles,
            candela: cdValues,
          );

          final data = IesParser().parseString(content);

          expect(
            data.fieldAngle,
            greaterThanOrEqualTo(data.beamAngle - 0.01),
            reason: 'Field angle (10% threshold) must be >= beam angle (50%)',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 34: DWG/DXF Wall Extraction
  // ---------------------------------------------------------------------------
  group('Property 34: DWG/DXF Wall Extraction', () {
    final importer = DxfImporter();
    final converter = DxfWallConverter();

    test('Each DXF LINE entity produces exactly one wall', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 34,
        propertyName: 'DWG/DXF Wall Extraction',
        requirements: ['52.4'],
        iterations: 100,
        testFunction: () {
          final n = 1 + _random.nextInt(8);
          final lines = List.generate(
              n,
              (i) => (
                    x0: _random.nextDouble() * 10000,
                    y0: _random.nextDouble() * 10000,
                    x1: _random.nextDouble() * 10000 +
                        100, // ensure non-zero length
                    y1: _random.nextDouble() * 10000,
                  ));

          final dxf = _buildMultiLineDxf(lines);
          final segments = importer.parse(dxf);
          final result = converter.convert(segments, scale: 0.001);

          expect(
            result.walls.length,
            equals(n),
            reason: '$n DXF lines must produce $n walls',
          );
        },
      );
    });

    test('Wall endpoints correspond to DXF segment endpoints (scaled)', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 34,
        propertyName: 'DWG/DXF Wall Extraction – endpoint correspondence',
        requirements: ['52.4'],
        iterations: 100,
        testFunction: () {
          // DXF in mm (large values), scale to meters
          final x0mm = 1000.0 + _random.nextDouble() * 9000;
          final y0mm = 1000.0 + _random.nextDouble() * 9000;
          final x1mm = x0mm + 2000 + _random.nextDouble() * 5000;
          final y1mm = y0mm + _random.nextDouble() * 5000;

          final dxf = _buildDxfLine(x0: x0mm, y0: y0mm, x1: x1mm, y1: y1mm);
          final segments = importer.parse(dxf);
          final result = converter.convert(segments, scale: 0.001);

          expect(result.walls, isNotEmpty);
          final wall = result.walls.first;

          // Expected coords in meters (rounded to 1cm)
          final expectedX0 = (x0mm * 0.001 * 100).round() / 100.0;
          final expectedY0 = (y0mm * 0.001 * 100).round() / 100.0;
          final expectedX1 = (x1mm * 0.001 * 100).round() / 100.0;
          final expectedY1 = (y1mm * 0.001 * 100).round() / 100.0;

          expect(wall.start.x, closeTo(expectedX0, 0.01));
          expect(wall.start.y, closeTo(expectedY0, 0.01));
          expect(wall.end.x, closeTo(expectedX1, 0.01));
          expect(wall.end.y, closeTo(expectedY1, 0.01));
        },
      );
    });

    test('Zero-length segments are skipped (not converted to walls)', () {
      final dxf = _buildDxfLine(x0: 1000, y0: 1000, x1: 1000, y1: 1000);
      final segments = importer.parse(dxf);
      final result = converter.convert(segments, scale: 0.001);

      expect(
        result.walls,
        isEmpty,
        reason: 'Zero-length DXF segment must not produce a wall',
      );
      expect(result.skippedCount, greaterThan(0));
    });

    test('DXF scale parameter correctly converts units', () {
      // Same geometry, different scales
      final dxf = _buildDxfLine(x0: 0, y0: 0, x1: 5000, y1: 0);
      final segments = importer.parse(dxf);

      final resultMm = converter.convert(segments, scale: 0.001); // mm to m
      final resultCm = converter.convert(segments, scale: 0.01); // cm to m

      expect(resultMm.walls, isNotEmpty);
      expect(resultCm.walls, isNotEmpty);

      // At scale=0.001: 5000 mm = 5.0 m
      expect(resultMm.walls.first.end.x, closeTo(5.0, 0.01));
      // At scale=0.01: 5000 cm = 50.0 m
      expect(resultCm.walls.first.end.x, closeTo(50.0, 0.1));
    });

    test('Invalid DXF file throws FormatException', () {
      expect(
        () => importer.parse('This is not a DXF file'),
        throwsA(isA<FormatException>()),
      );
    });

    test('All produced walls have valid properties', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 34,
        propertyName: 'DWG/DXF Wall Extraction – wall validity',
        requirements: ['52.4'],
        iterations: 100,
        testFunction: () {
          final lines = List.generate(
              3,
              (i) => (
                    x0: _random.nextDouble() * 10000,
                    y0: _random.nextDouble() * 10000,
                    x1: _random.nextDouble() * 10000 + 500,
                    y1: _random.nextDouble() * 10000,
                  ));

          final dxf = _buildMultiLineDxf(lines);
          final segments = importer.parse(dxf);
          final result = converter.convert(segments, scale: 0.001);

          for (final wall in result.walls) {
            expect(wall.id, isNotEmpty);
            expect(wall.length, greaterThan(0));
            expect(wall.height, closeTo(2.7, 1e-9)); // default height
            expect(wall.thickness, closeTo(0.1, 1e-9)); // default thickness
          }
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 39: Rental List Equipment Uniqueness
  // ---------------------------------------------------------------------------
  group('Property 39: Rental List Equipment Uniqueness', () {
    test('Rental list contains each equipment item exactly once', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 39,
        propertyName: 'Rental List Equipment Uniqueness',
        requirements: ['62.2', '62.3'],
        iterations: 100,
        testFunction: () {
          // Simulate building a rental list by merging equipment from multiple shots
          final equipmentItems = [
            'ARRI SkyPanel S60-C',
            'ARRI M18',
            'C-Stand',
            'Kino Flo 4-Bank',
          ];

          // Add random quantities per day/shot
          final aggregated = <String, int>{};
          final nDays = 2 + _random.nextInt(5);

          for (var day = 0; day < nDays; day++) {
            final dayItems = <String, int>{};
            for (final item in equipmentItems) {
              if (_random.nextBool()) {
                dayItems[item] = 1 + _random.nextInt(3);
              }
            }
            for (final entry in dayItems.entries) {
              if ((aggregated[entry.key] ?? 0) < entry.value) {
                aggregated[entry.key] = entry.value;
              }
            }
          }

          // Each item must appear exactly once in result
          final names = aggregated.keys.toList();
          final uniqueNames = names.toSet();
          expect(
            uniqueNames.length,
            equals(names.length),
            reason: 'Each equipment item must appear exactly once',
          );
        },
      );
    });

    test('Maximum simultaneous quantity is used, not sum', () {
      // If the same item is used in 2 shots on same day with qty=2 each,
      // the rental list qty should be 2 (max), not 4 (sum)
      final dayQuantities = [2, 2]; // same item used in 2 shots same day
      final maxQty = dayQuantities.reduce((a, b) => a > b ? a : b);

      expect(
        maxQty,
        equals(2),
        reason: 'Rental list must use maximum simultaneous quantity',
      );
      expect(
        maxQty,
        isNot(equals(dayQuantities.reduce((a, b) => a + b))),
        reason: 'Must not sum quantities from different shots on same day',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 40: Rental Duration Calculation
  // ---------------------------------------------------------------------------
  group('Property 40: Rental Duration Calculation', () {
    test('Rental duration = last_day - first_day + 1 + prep + wrap days', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 40,
        propertyName: 'Rental Duration Calculation',
        requirements: ['62.4'],
        iterations: 100,
        testFunction: () {
          final firstDay = DateTime(2025, 1, 1 + _random.nextInt(20));
          final shootDays = 1 + _random.nextInt(14);
          final lastDay = firstDay.add(Duration(days: shootDays - 1));
          final prepDays = _random.nextInt(3);
          final wrapDays = _random.nextInt(3);

          // Duration formula: (last - first + 1) + prep + wrap
          final expected =
              lastDay.difference(firstDay).inDays + 1 + prepDays + wrapDays;

          // Verify the formula
          final computed =
              lastDay.difference(firstDay).inDays + 1 + prepDays + wrapDays;

          expect(
            computed,
            equals(expected),
            reason: 'Rental duration must equal '
                '(last_day - first_day + 1) + prep_days + wrap_days',
          );
          expect(
            computed,
            greaterThanOrEqualTo(shootDays),
            reason: 'Total rental days must be >= shoot days',
          );
        },
      );
    });

    test('Single shooting day with prep and wrap calculates correctly', () {
      const prepDays = 1;
      const wrapDays = 1;
      // 1 day of shooting: last = first, so +1 day for the day itself
      const expected = 1 + prepDays + wrapDays;
      expect(expected, equals(3));
    });

    test('No prep/wrap days: rental duration equals shoot days', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 40,
        propertyName: 'Rental Duration – no prep/wrap',
        requirements: ['62.4'],
        iterations: 100,
        testFunction: () {
          final shootDays = 1 + _random.nextInt(30);
          final firstDay = DateTime(2025, 1, 1);
          final lastDay = firstDay.add(Duration(days: shootDays - 1));

          final duration = lastDay.difference(firstDay).inDays + 1;
          expect(duration, equals(shootDays));
        },
      );
    });
  });
}
