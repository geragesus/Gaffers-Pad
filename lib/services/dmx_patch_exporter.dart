import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/fixture.dart';
import '../models/scene_state.dart';
import 'scene_controller.dart';

/// Export format for DMX patch data (Requirements 45.5, 45.6, 53.1–53.4).
enum DmxExportFormat {
  /// Comma-separated values compatible with grandMA2/MA3 import.
  csv,

  /// XML structured for grandMA2 import.
  grandMa2Xml,

  /// XML structured for grandMA3 import.
  grandMa3Xml,

  /// Microsoft Excel spreadsheet.
  excel,
}

// ---------------------------------------------------------------------------
// Pure helpers — no Riverpod dependency, fully testable in isolation.
// ---------------------------------------------------------------------------

/// Returns fixtures that have both a universe and an address assigned,
/// sorted by universe then DMX start address (Requirements 53.1).
List<Fixture> dmxSortedPatchedFixtures(SceneState scene) {
  final patched = scene.fixtures
      .where((f) => f.dmxUniverse != null && f.dmxAddress != null)
      .toList();
  patched.sort((a, b) {
    final uniCmp = a.dmxUniverse!.compareTo(b.dmxUniverse!);
    if (uniCmp != 0) return uniCmp;
    return a.dmxAddress!.compareTo(b.dmxAddress!);
  });
  return patched;
}

/// Generate a grandMA2/MA3-compatible CSV string from [scene].
///
/// Only fixtures with a DMX address assigned are included.
/// Implements Requirement 53.3.
String dmxExportToCsv(SceneState scene) {
  final fixtures = dmxSortedPatchedFixtures(scene);
  final buffer = StringBuffer();

  // Headers matching grandMA2/MA3 import format (Req 53.3)
  buffer.writeln('Fixture ID,Fixture Type,Universe,DMX Address,Channel Count');

  for (final f in fixtures) {
    final id = _shortId(f.id);
    final type = _csvEscape(_fixtureType(f));
    final universe = f.dmxUniverse!;
    final address = f.dmxAddress!;
    final channels = _channelCount(f);
    buffer.writeln('$id,$type,$universe,$address,$channels');
  }

  return buffer.toString();
}

/// Generate a grandMA2-compatible XML string from [scene].
///
/// Implements Requirement 53.4.
String dmxExportToGrandMa2Xml(SceneState scene) {
  return _buildXml(dmxSortedPatchedFixtures(scene), version: 'MA2');
}

/// Generate a grandMA3-compatible XML string from [scene].
///
/// Implements Requirement 53.4.
String dmxExportToGrandMa3Xml(SceneState scene) {
  return _buildXml(dmxSortedPatchedFixtures(scene), version: 'MA3');
}

// ── Private helpers ───────────────────────────────────────────────────────

String _fixtureType(Fixture f) => '${f.manufacturer} ${f.model}'.trim();

/// Channel count is not stored on the Fixture model; default to 1.
/// Consistent with the existing Excel exporter (Req 53.2).
int _channelCount(Fixture _) => 1;

/// Truncate UUID to 8 characters for readability in exported files.
String _shortId(String id) => id.length > 8 ? id.substring(0, 8) : id;

/// Wrap in quotes if the value contains a comma, double-quote, or newline.
String _csvEscape(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// Build a grandMA2 or MA3 XML document.
String _buildXml(List<Fixture> fixtures, {required String version}) {
  final buffer = StringBuffer();
  buffer.writeln('<?xml version="1.0" encoding="UTF-8"?>');
  buffer.writeln('<GrandMA$version>');
  buffer.writeln('  <Fixtures>');

  for (final f in fixtures) {
    final type = _xmlEscape(_fixtureType(f));
    buffer.writeln('    <Fixture');
    buffer.writeln('      FixtureID="${_xmlEscape(_shortId(f.id))}"');
    buffer.writeln('      FixtureType="$type"');
    buffer.writeln('      Universe="${f.dmxUniverse}"');
    buffer.writeln('      DMXAddress="${f.dmxAddress}"');
    buffer.writeln('      ChannelCount="${_channelCount(f)}"');
    buffer.writeln('    />');
  }

  buffer.writeln('  </Fixtures>');
  buffer.writeln('</GrandMA$version>');
  return buffer.toString();
}

/// Escape special XML characters in an attribute value.
String _xmlEscape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll("'", '&apos;');

// ---------------------------------------------------------------------------
// DmxPatchExporter — thin service wrapper that reads SceneState from Riverpod
// and delegates to pure functions above.
// ---------------------------------------------------------------------------

/// Exports DMX patch data to CSV, XML (grandMA2/MA3), or Excel formats.
///
/// Implements Requirements 45.5, 45.6, 53.1, 53.2, 53.3, 53.4.
class DmxPatchExporter {
  final Ref _ref;

  DmxPatchExporter(this._ref);

  /// Export the DMX patch to [filePath] in the given [format].
  Future<void> export(String filePath, DmxExportFormat format) async {
    final scene = _ref.read(sceneControllerProvider);
    switch (format) {
      case DmxExportFormat.csv:
        await File(filePath).writeAsString(dmxExportToCsv(scene));
      case DmxExportFormat.grandMa2Xml:
        await File(filePath).writeAsString(dmxExportToGrandMa2Xml(scene));
      case DmxExportFormat.grandMa3Xml:
        await File(filePath).writeAsString(dmxExportToGrandMa3Xml(scene));
      case DmxExportFormat.excel:
        await _exportToExcel(scene, filePath);
    }
  }

  Future<void> _exportToExcel(SceneState scene, String filePath) async {
    final fixtures = dmxSortedPatchedFixtures(scene);
    final excelDoc = Excel.createExcel();
    final sheet = excelDoc['DMX Patch'];

    const headers = [
      'Fixture ID',
      'Fixture Type',
      'Universe',
      'DMX Address',
      'Channel Count',
    ];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    for (var i = 0; i < fixtures.length; i++) {
      final f = fixtures[i];
      final values = <CellValue>[
        TextCellValue(_shortId(f.id)),
        TextCellValue(_fixtureType(f)),
        IntCellValue(f.dmxUniverse!),
        IntCellValue(f.dmxAddress!),
        IntCellValue(_channelCount(f)),
      ];
      for (var j = 0; j < values.length; j++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: j, rowIndex: i + 1))
            .value = values[j];
      }
    }

    final bytes = excelDoc.save();
    if (bytes != null) {
      await File(filePath).writeAsBytes(bytes);
    }
  }
}

/// Riverpod provider for [DmxPatchExporter].
final dmxPatchExporterProvider = Provider<DmxPatchExporter>(
  (ref) => DmxPatchExporter(ref),
);
