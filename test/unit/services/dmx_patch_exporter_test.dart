import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/dmx_patch_exporter.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _defaultPhoto = PhotometricData(
  lumens: 1000,
  beamAngle: 30,
  fieldAngle: 45,
  colorTemperature: 5600,
);

/// Build a test [Fixture] with optional DMX properties.
Fixture _fixture({
  required String id,
  String model = 'TestLight',
  String manufacturer = 'ACME',
  int? universe,
  int? address,
}) =>
    Fixture(
      id: id,
      model: model,
      manufacturer: manufacturer,
      position: const Point3D(0, 0, 0),
      photometricData: _defaultPhoto,
      dmxUniverse: universe,
      dmxAddress: address,
    );

/// Build a [SceneState] containing the given fixtures.
SceneState _scene(List<Fixture> fixtures) => SceneState(fixtures: fixtures);

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // ── CSV format (Req 53.3) ─────────────────────────────────────────────────

  group('dmxExportToCsv (Req 53.3)', () {
    test('includes correct headers', () {
      final csv = dmxExportToCsv(_scene([]));
      final firstLine = csv.split('\n').first;
      expect(firstLine,
          'Fixture ID,Fixture Type,Universe,DMX Address,Channel Count');
    });

    test('empty fixture list produces headers only', () {
      final csv = dmxExportToCsv(_scene([]));
      final lines = csv.trim().split('\n');
      expect(lines, hasLength(1)); // header only
    });

    test('fixture without DMX address is excluded (Req 53.1)', () {
      final fixtures = [
        _fixture(id: 'aaa00001', model: 'Patched', universe: 1, address: 1),
        _fixture(id: 'bbb00002', model: 'Unpatched'), // no DMX
      ];
      final csv = dmxExportToCsv(_scene(fixtures));
      expect(csv, contains('aaa00001'));
      expect(csv, isNot(contains('bbb00002')));
    });

    test('includes fixture ID, type, universe, address, channels (Req 53.2)',
        () {
      final fixtures = [
        _fixture(
            id: 'abc12345-long',
            model: 'M18',
            manufacturer: 'ARRI',
            universe: 2,
            address: 100),
      ];
      final csv = dmxExportToCsv(_scene(fixtures));
      final dataLine = csv.trim().split('\n')[1];
      expect(dataLine, contains('abc12345')); // short ID
      expect(dataLine, contains('ARRI M18')); // type
      expect(dataLine, contains('2')); // universe
      expect(dataLine, contains('100')); // address
      expect(dataLine, contains('1')); // channel count
    });

    test('CSV values with commas are properly quoted', () {
      final fixtures = [
        _fixture(
            id: 'comma001',
            model: 'Light, Pro',
            manufacturer: 'Brand',
            universe: 1,
            address: 5),
      ];
      final csv = dmxExportToCsv(_scene(fixtures));
      expect(csv, contains('"Brand Light, Pro"'));
    });

    test('sorts by universe then address', () {
      final fixtures = [
        _fixture(id: 'c3333333', universe: 2, address: 10),
        _fixture(id: 'a1111111', universe: 1, address: 200),
        _fixture(id: 'b2222222', universe: 1, address: 5),
      ];
      final csv = dmxExportToCsv(_scene(fixtures));
      final lines = csv.trim().split('\n');
      // line 0 = header, lines 1–3 = data
      expect(lines[1], startsWith('b2222222')); // uni=1, addr=5
      expect(lines[2], startsWith('a1111111')); // uni=1, addr=200
      expect(lines[3], startsWith('c3333333')); // uni=2, addr=10
    });

    test('multiple fixtures all included when patched', () {
      final fixtures = List.generate(
        5,
        (i) => _fixture(id: 'fixture0$i', universe: 1, address: i * 5 + 1),
      );
      final csv = dmxExportToCsv(_scene(fixtures));
      final lines = csv.trim().split('\n');
      expect(lines, hasLength(6)); // 1 header + 5 data rows
    });
  });

  // ── grandMA2 XML format (Req 53.4) ────────────────────────────────────────

  group('dmxExportToGrandMa2Xml (Req 53.4)', () {
    test('root element is GrandMAMA2', () {
      final xml = dmxExportToGrandMa2Xml(_scene([]));
      expect(xml, contains('<GrandMAMA2>'));
      expect(xml, contains('</GrandMAMA2>'));
    });

    test('contains Fixtures element', () {
      final xml = dmxExportToGrandMa2Xml(_scene([]));
      expect(xml, contains('<Fixtures>'));
      expect(xml, contains('</Fixtures>'));
    });

    test('empty fixture list produces no Fixture elements', () {
      final xml = dmxExportToGrandMa2Xml(_scene([]));
      expect(xml, isNot(contains('<Fixture ')));
    });

    test('fixture element contains required attributes (Req 53.2)', () {
      final f = _fixture(
          id: 'abc12345-x',
          model: 'SkyPanel S60',
          manufacturer: 'ARRI',
          universe: 3,
          address: 50);
      final xml = dmxExportToGrandMa2Xml(_scene([f]));
      expect(xml, contains('FixtureID="abc12345"'));
      expect(xml, contains('FixtureType="ARRI SkyPanel S60"'));
      expect(xml, contains('Universe="3"'));
      expect(xml, contains('DMXAddress="50"'));
      expect(xml, contains('ChannelCount="1"'));
    });

    test('unpatched fixtures are excluded', () {
      final fixtures = [
        _fixture(id: 'patched1', universe: 1, address: 1),
        _fixture(id: 'nopatch2'), // no address
      ];
      final xml = dmxExportToGrandMa2Xml(_scene(fixtures));
      expect(xml, contains('patched1'));
      expect(xml, isNot(contains('nopatch2')));
    });

    test('special XML characters in type are escaped', () {
      final f = _fixture(
          id: 'esc00001',
          model: 'Light & <Cool>',
          manufacturer: 'Brand',
          universe: 1,
          address: 1);
      final xml = dmxExportToGrandMa2Xml(_scene([f]));
      expect(xml, contains('Brand Light &amp; &lt;Cool&gt;'));
    });

    test('sorts by universe then address', () {
      final fixtures = [
        _fixture(id: 'z9999999', universe: 2, address: 1),
        _fixture(id: 'a1111111', universe: 1, address: 50),
        _fixture(id: 'b2222222', universe: 1, address: 10),
      ];
      final xml = dmxExportToGrandMa2Xml(_scene(fixtures));
      final b2Pos = xml.indexOf('b2222222');
      final a1Pos = xml.indexOf('a1111111');
      final z9Pos = xml.indexOf('z9999999');
      expect(b2Pos, lessThan(a1Pos));
      expect(a1Pos, lessThan(z9Pos));
    });
  });

  // ── grandMA3 XML format (Req 53.4) ────────────────────────────────────────

  group('dmxExportToGrandMa3Xml (Req 53.4)', () {
    test('root element is GrandMAMA3', () {
      final xml = dmxExportToGrandMa3Xml(_scene([]));
      expect(xml, contains('<GrandMAMA3>'));
      expect(xml, contains('</GrandMAMA3>'));
    });

    test('structure matches MA2 format but with MA3 version tag', () {
      final f = _fixture(id: 'ma300001', universe: 1, address: 20);
      final xml = dmxExportToGrandMa3Xml(_scene([f]));
      expect(xml, contains('<Fixtures>'));
      expect(xml, contains('FixtureID="ma300001"'));
      expect(xml, contains('Universe="1"'));
      expect(xml, contains('DMXAddress="20"'));
    });
  });

  // ── Sorting (Req 53.1) ────────────────────────────────────────────────────

  group('dmxSortedPatchedFixtures sorting (Req 53.1)', () {
    test('fixtures on same universe sorted by address ascending', () {
      final fixtures = [
        _fixture(id: 'id000100', universe: 1, address: 100),
        _fixture(id: 'id000001', universe: 1, address: 1),
        _fixture(id: 'id000050', universe: 1, address: 50),
      ];
      final sorted = dmxSortedPatchedFixtures(_scene(fixtures));
      expect(sorted.map((f) => f.dmxAddress), orderedEquals([1, 50, 100]));
    });

    test('fixtures on different universes sorted by universe ascending', () {
      final fixtures = [
        _fixture(id: 'id003001', universe: 3, address: 1),
        _fixture(id: 'id001001', universe: 1, address: 1),
        _fixture(id: 'id002001', universe: 2, address: 1),
      ];
      final sorted = dmxSortedPatchedFixtures(_scene(fixtures));
      expect(sorted.map((f) => f.dmxUniverse), orderedEquals([1, 2, 3]));
    });

    test('unpatched fixtures are not included in sorted output', () {
      final fixtures = [
        _fixture(id: 'patched1', universe: 1, address: 1),
        _fixture(id: 'nopatch2'),
      ];
      final sorted = dmxSortedPatchedFixtures(_scene(fixtures));
      expect(sorted, hasLength(1));
      expect(sorted.first.id, 'patched1');
    });
  });

  // ── Edge cases ────────────────────────────────────────────────────────────

  group('Edge cases', () {
    test('fixture with universe but no address is excluded', () {
      const f = Fixture(
        id: 'partial1',
        model: 'Light',
        position: const Point3D(0, 0, 0),
        photometricData: _defaultPhoto,
        dmxUniverse: 1,
        dmxAddress: null,
      );
      final csv = dmxExportToCsv(_scene([f]));
      expect(csv.trim().split('\n'), hasLength(1)); // header only
    });

    test('fixture with address but no universe is excluded', () {
      const f = Fixture(
        id: 'partial2',
        model: 'Light',
        position: const Point3D(0, 0, 0),
        photometricData: _defaultPhoto,
        dmxUniverse: null,
        dmxAddress: 1,
      );
      final csv = dmxExportToCsv(_scene([f]));
      expect(csv.trim().split('\n'), hasLength(1)); // header only
    });

    test('XML output starts with XML declaration', () {
      final xml = dmxExportToGrandMa2Xml(_scene([]));
      expect(xml, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    });

    test('manufacturer is empty — type contains just model', () {
      final f = _fixture(
          id: 'nomaker1',
          model: 'Generic PAR',
          manufacturer: '',
          universe: 1,
          address: 1);
      final csv = dmxExportToCsv(_scene([f]));
      expect(csv, contains('Generic PAR'));
    });

    test('CSV double-quote in value is escaped', () {
      final f = _fixture(
          id: 'dquote01',
          model: 'Light "Pro"',
          manufacturer: '',
          universe: 1,
          address: 1);
      final csv = dmxExportToCsv(_scene([f]));
      // RFC 4180: double-quotes within a quoted field are doubled
      expect(csv, contains('"Light ""Pro"""'));
    });
  });
}
