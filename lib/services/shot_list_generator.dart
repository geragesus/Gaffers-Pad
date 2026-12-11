import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/project/shot.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_state.dart';
import '../views/canvas/canvas_painter.dart';
import '../views/canvas/canvas_state.dart';

/// Metadata for a single shot used by [ShotListGenerator].
///
/// Wraps a [Shot] with additional context (scene number, lighting setup name)
/// that is not stored directly on the [Shot] model.
class ShotEntry {
  /// The shot.
  final Shot shot;

  /// Human-readable scene number (e.g. "Scene 1" or "1").
  final String sceneNumber;

  /// Explicit lighting setup name.
  /// When null the generator derives a name from the fixtures in the scene.
  final String? lightingSetupName;

  /// Creates a [ShotEntry].
  const ShotEntry({
    required this.shot,
    required this.sceneNumber,
    this.lightingSetupName,
  });
}

/// Camera settings extracted from a scene for display in the shot list.
class ShotCameraSettings {
  /// Focal length in mm.
  final double focalLength;

  /// Aperture (f-stop number).
  final double aperture;

  /// ISO sensitivity.
  final int iso;

  /// Shutter angle in degrees.
  final double shutterAngle;

  /// Sensor size.
  final SensorSize sensorSize;

  /// Creates [ShotCameraSettings].
  const ShotCameraSettings({
    required this.focalLength,
    required this.aperture,
    required this.iso,
    required this.shutterAngle,
    required this.sensorSize,
  });

  @override
  String toString() => '${focalLength.toStringAsFixed(0)}mm  '
      'f/${aperture.toStringAsFixed(1)}  '
      'ISO $iso  '
      '${shutterAngle.toStringAsFixed(0)}deg  '
      '${sensorSize.displayName}';
}

/// A single row in the shot list document.
///
/// Satisfies Requirements 38.1 and 38.2 by carrying all required fields:
/// shot number, scene number, description, shot type, camera settings,
/// lighting setup name, and a thumbnail image of the canvas.
class ShotListRow {
  /// Shot number (e.g. "1A").
  final String shotNumber;

  /// Scene number (e.g. "1").
  final String sceneNumber;

  /// Shot description.
  final String description;

  /// Shot type (wide, medium, close-up, etc.).
  final ShotType shotType;

  /// Camera settings. Null if no camera is present in the scene.
  final ShotCameraSettings? cameraSettings;

  /// Lighting setup name (auto-derived or explicitly provided).
  final String lightingSetupName;

  /// PNG bytes of the canvas thumbnail. Null if rendering failed.
  final Uint8List? thumbnailPng;

  /// Creates a [ShotListRow].
  const ShotListRow({
    required this.shotNumber,
    required this.sceneNumber,
    required this.description,
    required this.shotType,
    this.cameraSettings,
    required this.lightingSetupName,
    this.thumbnailPng,
  });
}

/// The complete shot list document, ready to be exported to Excel or PDF
/// (see Task 32.2).
///
/// Satisfies Requirements 38.1 and 38.2.
class ShotListDocument {
  /// Shot list rows, one per shot.
  final List<ShotListRow> rows;

  /// Timestamp when the document was generated.
  final DateTime generatedAt;

  /// Creates a [ShotListDocument].
  const ShotListDocument({
    required this.rows,
    required this.generatedAt,
  });

  /// Total number of shots in the document.
  int get shotCount => rows.length;
}

/// Generates a [ShotListDocument] from a list of [ShotEntry] objects.
///
/// For each entry the generator:
/// - extracts shot metadata (number, type, description),
/// - derives camera settings from the first [Camera] in the scene state,
/// - determines the lighting setup name (explicit or auto-derived from fixtures),
/// - renders a thumbnail PNG by painting the [SceneState] using [CanvasPainter]
///   (same rendering pipeline as the interactive canvas).
///
/// Satisfies Requirements 38.1, 38.2.
class ShotListGenerator {
  /// Thumbnail render width in logical pixels.
  static const double _thumbnailWidth = 400.0;

  /// Thumbnail render height in logical pixels.
  static const double _thumbnailHeight = 300.0;

  /// Default visible world width in meters for empty scenes.
  static const double _thumbnailWorldWidth = 20.0;

  /// Base pixels-per-meter ratio at zoom = 1.0.
  /// Must match the private constant in [CanvasViewport].
  static const double _basePpm = 100.0;

  /// Generates the shot list document.
  ///
  /// Iterates over [entries], renders thumbnails and collects metadata for
  /// every shot, then returns a [ShotListDocument].
  ///
  /// Satisfies Requirements 38.1, 38.2.
  Future<ShotListDocument> generate(List<ShotEntry> entries) async {
    final rows = <ShotListRow>[];

    for (final entry in entries) {
      final shot = entry.shot;
      final scene = shot.sceneState;

      // Camera settings from first camera in the scene (Req 38.2)
      final cameraSettings = _extractCameraSettings(scene);

      // Lighting setup name (Req 38.2)
      final lightingName =
          entry.lightingSetupName ?? _deriveLightingSetupName(scene);

      // Thumbnail PNG (Req 38.2)
      final thumbnail = await _renderThumbnail(scene);

      rows.add(ShotListRow(
        shotNumber: shot.number,
        sceneNumber: entry.sceneNumber,
        description: shot.description,
        shotType: shot.type,
        cameraSettings: cameraSettings,
        lightingSetupName: lightingName,
        thumbnailPng: thumbnail,
      ));
    }

    return ShotListDocument(
      rows: rows,
      generatedAt: DateTime.now(),
    );
  }

  // ---------------------------------------------------------------------------
  // Camera settings extraction
  // ---------------------------------------------------------------------------

  /// Extracts settings from the first camera found in [scene].
  /// Returns null when no cameras are present.
  ShotCameraSettings? _extractCameraSettings(SceneState scene) {
    if (scene.cameras.isEmpty) return null;
    final cam = scene.cameras.first;
    return ShotCameraSettings(
      focalLength: cam.focalLength,
      aperture: cam.aperture,
      iso: cam.iso,
      shutterAngle: cam.shutterAngle,
      sensorSize: cam.sensorSize,
    );
  }

  // ---------------------------------------------------------------------------
  // Lighting setup name derivation
  // ---------------------------------------------------------------------------

  /// Builds a human-readable lighting setup name from the fixtures in [scene].
  ///
  /// Shows up to two unique fixture model names with counts, then a "+N more"
  /// suffix if additional models are present. Returns "—" for empty scenes.
  String _deriveLightingSetupName(SceneState scene) {
    if (scene.fixtures.isEmpty) return '—';

    final counts = <String, int>{};
    for (final f in scene.fixtures) {
      counts[f.model] = (counts[f.model] ?? 0) + 1;
    }

    final parts = <String>[];
    var shown = 0;
    for (final entry in counts.entries) {
      if (shown >= 2) break;
      parts.add(entry.value > 1 ? '${entry.key} x${entry.value}' : entry.key);
      shown++;
    }

    final remaining = counts.length - shown;
    if (remaining > 0) parts.add('+$remaining more');

    return parts.join(', ');
  }

  // ---------------------------------------------------------------------------
  // Thumbnail rendering
  // ---------------------------------------------------------------------------

  /// Renders [scene] to a PNG thumbnail using [CanvasPainter].
  ///
  /// The viewport is automatically fitted to include all scene objects.
  /// Returns null on error.
  Future<Uint8List?> _renderThumbnail(SceneState scene) async {
    try {
      const size = Size(_thumbnailWidth, _thumbnailHeight);
      final viewport = _fitViewport(scene, size);

      final painter = CanvasPainter(
        viewport: viewport,
        scene: scene,
        selectedIds: const {},
        backgroundImage: null,
        cursorWorldPosition: null,
      );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Offset.zero & size);
      painter.paint(canvas, size);
      final picture = recorder.endRecording();

      final image = await picture.toImage(
        _thumbnailWidth.round(),
        _thumbnailHeight.round(),
      );
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Builds a [CanvasViewport] that fits all objects in [scene] inside [size].
  ///
  /// For empty scenes a default viewport showing [_thumbnailWorldWidth] meters
  /// is returned.
  CanvasViewport _fitViewport(SceneState scene, Size size) {
    final xs = <double>[];
    final ys = <double>[];

    for (final w in scene.walls) {
      xs
        ..add(w.start.x)
        ..add(w.end.x);
      ys
        ..add(w.start.y)
        ..add(w.end.y);
    }
    for (final f in scene.fixtures) {
      xs.add(f.position.x);
      ys.add(f.position.y);
    }
    for (final a in scene.actors) {
      xs.add(a.position.x);
      ys.add(a.position.y);
    }
    for (final c in scene.cameras) {
      xs.add(c.position.x);
      ys.add(c.position.y);
    }

    if (xs.isEmpty) {
      final defaultZoom = size.width / (_thumbnailWorldWidth * _basePpm);
      return CanvasViewport(zoom: defaultZoom, offset: Offset.zero);
    }

    double minX = xs.reduce((a, b) => a < b ? a : b);
    double maxX = xs.reduce((a, b) => a > b ? a : b);
    double minY = ys.reduce((a, b) => a < b ? a : b);
    double maxY = ys.reduce((a, b) => a > b ? a : b);

    // 10 % padding around bounding box
    final rangeX = (maxX - minX).clamp(1.0, double.infinity);
    final rangeY = (maxY - minY).clamp(1.0, double.infinity);
    minX -= rangeX * 0.1;
    maxX += rangeX * 0.1;
    minY -= rangeY * 0.1;
    maxY += rangeY * 0.1;

    // Choose the smaller zoom so the entire scene fits
    final zoomX = size.width / ((maxX - minX) * _basePpm);
    final zoomY = size.height / ((maxY - minY) * _basePpm);
    final zoom = zoomX < zoomY ? zoomX : zoomY;

    // Translate so that the scene centre maps to the thumbnail centre.
    //
    // CanvasViewport.worldToScreen:
    //   screenX = size.width/2  + offset.dx + worldX * zoom * _basePpm
    //   screenY = size.height/2 + offset.dy - worldY * zoom * _basePpm
    //
    // We want worldCentre -> (size.width/2, size.height/2):
    //   offset.dx = -centreX * zoom * _basePpm
    //   offset.dy =  centreY * zoom * _basePpm
    final centreX = (minX + maxX) / 2;
    final centreY = (minY + maxY) / 2;
    final ppmEff = zoom * _basePpm;

    return CanvasViewport(
      zoom: zoom,
      offset: Offset(-centreX * ppmEff, centreY * ppmEff),
    );
  }
}

/// Riverpod provider for [ShotListGenerator].
final shotListGeneratorProvider = Provider<ShotListGenerator>(
  (_) => ShotListGenerator(),
);
