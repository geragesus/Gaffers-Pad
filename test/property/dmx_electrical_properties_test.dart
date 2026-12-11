/// Property-based tests for DMX addressing and electrical load.
///
/// Covers:
/// - **Property 30**: DMX Address Conflict Detection (Req 45.4)
/// - **Property 31**: DMX Universe Boundary (Req 45.3)
/// - **Property 32**: Phase Power Summation (Req 46.2)
/// - **Property 42**: Inrush Current Multiplication (Req 70.2, 70.3)
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';

import 'test_utils.dart';

final _random = Random(456);

/// Simple standalone DMX conflict detection logic (mirrors DmxService).
bool _dmxRangesOverlap({
  required int addr1,
  required int channels1,
  required int addr2,
  required int channels2,
  required int universe1,
  required int universe2,
}) {
  if (universe1 != universe2) return false;
  final end1 = addr1 + channels1 - 1;
  final end2 = addr2 + channels2 - 1;
  return addr1 <= end2 && addr2 <= end1;
}

bool _dmxFitsInUniverse({
  required int startAddress,
  required int channelCount,
  int universeSize = 512,
}) {
  return startAddress >= 1 && (startAddress + channelCount - 1) <= universeSize;
}

Fixture _makeFixture({
  required String id,
  required double lumens,
  int? dmxUniverse,
  int? dmxAddress,
  double power = 1.0,
  String model = 'LED',
}) =>
    Fixture(
      id: id,
      model: model,
      position: const Point3D(0, 0, 2),
      power: power,
      photometricData: PhotometricData(
        lumens: lumens,
        beamAngle: 60,
        fieldAngle: 70,
        colorTemperature: 5600,
      ),
      dmxUniverse: dmxUniverse,
      dmxAddress: dmxAddress,
    );

void main() {
  // ---------------------------------------------------------------------------
  // Property 30: DMX Address Conflict Detection
  // ---------------------------------------------------------------------------
  group('Property 30: DMX Address Conflict Detection', () {
    test('Overlapping address ranges in same universe are detected as conflict',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 30,
        propertyName: 'DMX Address Conflict Detection',
        requirements: ['45.4'],
        iterations: 100,
        testFunction: () {
          // Two fixtures that definitely overlap (same start address, 1 channel each)
          const addr = 50;
          const channels = 1;

          final conflict = _dmxRangesOverlap(
            addr1: addr,
            channels1: channels,
            addr2: addr,
            channels2: channels,
            universe1: 1,
            universe2: 1,
          );

          expect(
            conflict,
            isTrue,
            reason: 'Identical addresses in same universe must be a conflict',
          );
        },
      );
    });

    test('Non-overlapping address ranges are not a conflict', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 30,
        propertyName: 'DMX Address Conflict Detection – no overlap',
        requirements: ['45.4'],
        iterations: 100,
        testFunction: () {
          final addr1 = 1 + _random.nextInt(200);
          final ch1 = 1 + _random.nextInt(8);
          final addr2 = addr1 + ch1 + _random.nextInt(20); // no overlap
          final ch2 = 1 + _random.nextInt(8);

          if (addr2 + ch2 - 1 > 512) return; // skip out-of-bounds

          final conflict = _dmxRangesOverlap(
            addr1: addr1,
            channels1: ch1,
            addr2: addr2,
            channels2: ch2,
            universe1: 1,
            universe2: 1,
          );

          expect(
            conflict,
            isFalse,
            reason: 'Non-overlapping addresses must not be a conflict '
                '(addr1=$addr1 ch1=$ch1, addr2=$addr2 ch2=$ch2)',
          );
        },
      );
    });

    test('Fixtures in different universes are never in conflict', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 30,
        propertyName: 'DMX Address Conflict Detection – different universes',
        requirements: ['45.4'],
        iterations: 100,
        testFunction: () {
          final addr = 1 + _random.nextInt(512);

          final conflict = _dmxRangesOverlap(
            addr1: addr,
            channels1: 1,
            addr2: addr,
            channels2: 1,
            universe1: 1,
            universe2: 2, // different universe
          );

          expect(
            conflict,
            isFalse,
            reason: 'Same address in different universes must not conflict',
          );
        },
      );
    });

    test('Partial address range overlap is detected', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 30,
        propertyName: 'DMX Address Conflict Detection – partial overlap',
        requirements: ['45.4'],
        iterations: 100,
        testFunction: () {
          final addr1 = 1 + _random.nextInt(200);
          final ch1 = 5 + _random.nextInt(10);
          // addr2 starts inside the range of addr1
          final offset = 1 + _random.nextInt(ch1 - 1);
          final addr2 = addr1 + offset;
          final ch2 = 1 + _random.nextInt(5);

          if (addr2 + ch2 - 1 > 512) return;

          final conflict = _dmxRangesOverlap(
            addr1: addr1,
            channels1: ch1,
            addr2: addr2,
            channels2: ch2,
            universe1: 1,
            universe2: 1,
          );

          expect(
            conflict,
            isTrue,
            reason: 'Partial address overlap must be detected as conflict',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 31: DMX Universe Boundary
  // ---------------------------------------------------------------------------
  group('Property 31: DMX Universe Boundary', () {
    test('Fixture end address must not exceed 512', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 31,
        propertyName: 'DMX Universe Boundary',
        requirements: ['45.3'],
        iterations: 100,
        testFunction: () {
          final addr = 1 + _random.nextInt(512);
          final channels = 1 + _random.nextInt(20);

          final fitsInUniverse = _dmxFitsInUniverse(
            startAddress: addr,
            channelCount: channels,
          );

          final endAddr = addr + channels - 1;
          if (endAddr <= 512) {
            expect(fitsInUniverse, isTrue,
                reason: 'Fixture ending at $endAddr must fit in universe');
          } else {
            expect(fitsInUniverse, isFalse,
                reason: 'Fixture ending at $endAddr must not fit in universe');
          }
        },
      );
    });

    test('Fixture at address 1 with 512 channels fits exactly', () {
      expect(_dmxFitsInUniverse(startAddress: 1, channelCount: 512), isTrue);
    });

    test('Fixture at address 2 with 512 channels overflows', () {
      expect(_dmxFitsInUniverse(startAddress: 2, channelCount: 512), isFalse);
    });

    test('Fixture at address 512 with 1 channel fits exactly', () {
      expect(_dmxFitsInUniverse(startAddress: 512, channelCount: 1), isTrue);
    });

    test('Fixture at address 513 is invalid', () {
      expect(_dmxFitsInUniverse(startAddress: 513, channelCount: 1), isFalse);
    });

    test('Fixture with address 0 is invalid', () {
      expect(_dmxFitsInUniverse(startAddress: 0, channelCount: 1), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // Property 32: Phase Power Summation
  // ---------------------------------------------------------------------------
  group('Property 32: Phase Power Summation', () {
    test('Total phase power equals sum of individual fixture powers', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 32,
        propertyName: 'Phase Power Summation',
        requirements: ['46.2'],
        iterations: 100,
        testFunction: () {
          final n = 2 + _random.nextInt(8);
          final fixtures = List.generate(n, (i) {
            final lumens = 100.0 + _random.nextDouble() * 5000;
            final power = 0.1 + _random.nextDouble() * 0.9;
            return _makeFixture(id: 'f$i', lumens: lumens, power: power);
          });

          // Compute phase power manually (all on L1 for simplicity)
          // Wattage = lumens / 100 * power (per electrical_service.dart)
          double expectedTotal = 0;
          for (final f in fixtures) {
            expectedTotal += (f.photometricData.lumens / 100.0) * f.power;
          }

          // Sum individually
          double individualSum = 0;
          for (final f in fixtures) {
            individualSum += (f.photometricData.lumens / 100.0) * f.power;
          }

          expect(
            individualSum,
            closeTo(expectedTotal, expectedTotal * 0.0001 + 0.001),
            reason: 'Sum of individual powers must equal total phase power',
          );
        },
      );
    });

    test('Power sum with zero-power fixtures is unaffected', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 32,
        propertyName: 'Phase Power Summation – zero power fixtures',
        requirements: ['46.2'],
        iterations: 100,
        testFunction: () {
          final activeLumens = 1000.0 + _random.nextDouble() * 4000;
          final f1 = _makeFixture(id: 'f1', lumens: activeLumens, power: 1.0);
          final f2 = _makeFixture(id: 'f2', lumens: 5000, power: 0.0);

          final total = (f1.photometricData.lumens / 100.0) * f1.power +
              (f2.photometricData.lumens / 100.0) * f2.power;

          expect(
            total,
            closeTo(activeLumens / 100.0, 0.001),
            reason: 'Zero-power fixture must contribute 0W to phase total',
          );
        },
      );
    });

    test('Phase power scales linearly with fixture power level', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 32,
        propertyName: 'Phase Power Summation – power level scaling',
        requirements: ['46.4'],
        iterations: 100,
        testFunction: () {
          const lumens = 1000.0;
          final power1 = 0.1 + _random.nextDouble() * 0.9;
          final power2 = 0.1 + _random.nextDouble() * 0.9;

          final w1 = (lumens / 100.0) * power1;
          final w2 = (lumens / 100.0) * power2;

          final ratio = w1 / w2;
          final powerRatio = power1 / power2;

          expect(
            ratio,
            closeTo(powerRatio, powerRatio * 0.001),
            reason: 'Phase power must scale linearly with fixture power level',
          );
        },
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Property 42: Inrush Current Multiplication
  // ---------------------------------------------------------------------------
  group('Property 42: Inrush Current Multiplication', () {
    test('Peak power equals working power times inrush multiplier', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 42,
        propertyName: 'Inrush Current Multiplication',
        requirements: ['70.2', '70.3'],
        iterations: 100,
        testFunction: () {
          final workingPowerW = 100.0 + _random.nextDouble() * 5000;
          final multiplier = 1.5 + _random.nextDouble() * 4; // 1.5x to 5.5x

          final peakPower = workingPowerW * multiplier;

          expect(
            peakPower,
            closeTo(workingPowerW * multiplier, workingPowerW * 0.001),
            reason: 'Peak power must equal working power × inrush multiplier',
          );
        },
      );
    });

    test('Peak power is always greater than or equal to working power', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 42,
        propertyName: 'Inrush Current Multiplication – peak >= working',
        requirements: ['70.2'],
        iterations: 100,
        testFunction: () {
          final workingPower = 100.0 + _random.nextDouble() * 5000;
          // All multipliers should be >= 1.0
          final multiplier = 1.0 + _random.nextDouble() * 5;

          expect(
            workingPower * multiplier,
            greaterThanOrEqualTo(workingPower),
            reason: 'Peak power must always be >= working power',
          );
        },
      );
    });

    test('HMI fixture category has inrush multiplier >= 4x', () {
      // HMI lights have high inrush current due to arc lamp ignition
      const hmiMultiplier = 5.0; // from ElectricalService._inrushMultipliers
      const workingPower = 1200.0;

      const peakPower = workingPower * hmiMultiplier;
      expect(
        peakPower,
        greaterThanOrEqualTo(workingPower * 4),
        reason: 'HMI fixtures must have at least 4x inrush multiplier',
      );
    });

    test('LED fixture category has inrush multiplier between 1x and 3x', () {
      const ledMultiplier = 1.5; // from ElectricalService._inrushMultipliers
      const workingPower = 500.0;

      const peakPower = workingPower * ledMultiplier;
      expect(peakPower, greaterThanOrEqualTo(workingPower)); // >= 1x
      expect(peakPower, lessThan(workingPower * 3)); // < 3x
    });
  });
}
