import '../models/project/camera_point.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_state.dart';
import 'catalog_service.dart';

/// Payload рига каталога: дефолты манифеста, перекрытые rigParams,
/// плюс кости (prop/sign/axis/parts) для JS-вращения узлов. Без каталога — null.
Map<String, dynamic>? rigPayloadCore(
  String? stem,
  Map<String, double> params,
  Map<String, CatalogEntry> catalogByStem,
) {
  final entry = catalogByStem[stem];
  if (entry == null || entry.rigBones.isEmpty) return null;
  return {
    'params': {
      for (final e in entry.rigProps.entries)
        e.key: params[e.key] ?? e.value.def,
    },
    'defaults': {
      for (final e in entry.rigProps.entries) e.key: e.value.def,
    },
    'bones': [
      for (final b in entry.rigBones)
        {
          'prop': b.prop,
          'sign': b.sign,
          'axis': b.rotLocal,
          'parts': b.parts,
        },
    ],
  };
}

Map<String, dynamic>? rigPayloadFor(
        Fixture f, Map<String, CatalogEntry> catalogByStem) =>
    rigPayloadCore(f.catalogStem, f.rigParams, catalogByStem);

/// Отбор источников теней для 3D (Фаза 2): разрешённые пользователем
/// (`enabled`), сортировка по близости к камере, затем по мощности;
/// не более [maxShadows]. Размер карты: ≤4 источников — 1024, иначе 512.
/// JS-аллокатор в `assets/web3d/index.html` повторяет это правило.
({Set<String> ids, int mapSize}) selectShadowFixtures(
  List<({String id, double x, double y, double power, bool enabled})> specs, {
  required double camX,
  required double camY,
  int maxShadows = 8,
}) {
  final enabled = specs.where((s) => s.enabled).toList()
    ..sort((a, b) {
      final da = (a.x - camX) * (a.x - camX) + (a.y - camY) * (a.y - camY);
      final db = (b.x - camX) * (b.x - camX) + (b.y - camY) * (b.y - camY);
      final byDist = da.compareTo(db);
      return byDist != 0 ? byDist : b.power.compareTo(a.power);
    });
  final ids = enabled.take(maxShadows).map((s) => s.id).toSet();
  return (ids: ids, mapSize: ids.length <= 4 ? 1024 : 512);
}

/// Экспорт сцены для three.js (Этап 3б): чистая функция, покрыта unit-тестами.
/// Координаты плана: Dart x → three x, Dart y → three z, высота — three y.
Map<String, dynamic> exportSceneFor3D(
  SceneState scene,
  Set<String> selectedIds, {
  List<CameraPoint> cameraPoints = const [],
  Map<String, CatalogEntry> catalogByStem = const {},
}) {
  String css(int argb) =>
      '#${argb.toRadixString(16).padLeft(8, '0').substring(2)}';

  return {
    'selectedIds': selectedIds.toList(),
    'walls': [
      for (final w in scene.walls)
        if (w.id != '__preview__')
          {
            'id': w.id,
            'x1': w.start.x,
            'y1': w.start.y,
            'x2': w.end.x,
            'y2': w.end.y,
            'height': w.height,
            'thickness': w.thickness,
            'color': css(w.color.toARGB32()),
          },
    ],
    'openings': [
      for (final o in scene.openings)
        {
          'id': o.id,
          'wallId': o.wallId,
          'position': o.position,
          'width': o.width,
          'height': o.height,
          'sillHeight': o.sillHeight,
          'type': o.type.name,
          'locked': o.locked,
        },
    ],
    'furniture': [
      for (final f in scene.furniture)
        {
          'id': f.id,
          'name': f.name,
          'type': f.type,
          'x': f.position.x,
          'y': f.position.y,
          'width': f.size.width,
          'depth': f.size.height,
          'height': f.objectHeight,
          'rotation': f.rotation,
          'locked': f.locked,
          if (f.catalogStem != null &&
              catalogByStem[f.catalogStem] != null)
            'model3d': catalogByStem[f.catalogStem]!.glb,
        },
    ],
    'fixtures': [
      for (final f in scene.fixtures)
        {
          'id': f.id,
          'name': f.model,
          'x': f.position.x,
          'y': f.position.y,
          'z': f.position.z,
          'rotation': f.rotation,
          'tilt': f.tilt,
          'zoomAngle': f.zoomAngle,
          'power': f.power,
          'cct': f.photometricData.colorTemperature,
          'lumens': f.photometricData.lumens,
          'castShadow': f.castShadow,
          if (f.catalogStem != null)
            'model3d': 'models/catalog/${f.catalogStem}.glb',
          if (rigPayloadFor(f, catalogByStem) case final rig?) 'rig': rig,
        },
    ],
    'stands': [
      for (final s in scene.stands)
        {
          'id': s.id,
          'x': s.position.x,
          'y': s.position.y,
          'height': s.currentHeight,
          'type': s.type,
          if (s.catalogStem != null)
            'model3d': 'models/catalog/${s.catalogStem}.glb',
          if (rigPayloadCore(s.catalogStem, s.rigParams, catalogByStem)
              case final rig?)
            'rig': rig,
        },
    ],
    'actors': [
      for (final a in scene.actors)
        {
          'id': a.id,
          'name': a.name,
          'x': a.position.x,
          'y': a.position.y,
          'rotation': a.rotation,
          'height': a.height,
          'model': a.modelVariant,
          if (a.catalogStem != null &&
              catalogByStem[a.catalogStem] != null)
            'model3d': catalogByStem[a.catalogStem]!.glb,
          if (a.wardrobeStems.isNotEmpty)
            'wardrobe': [
              for (final stem in a.wardrobeStems)
                if (catalogByStem[stem] != null) catalogByStem[stem]!.glb,
            ],
          'tint': a.characterId == null
              ? null
              : css(scene.characters
                      .where((ch) => ch.id == a.characterId)
                      .firstOrNull
                      ?.topColor ??
                  0xFF3355AA),
        },
    ],
    'cameras': [
      for (final c in scene.cameras)
        {
          'id': c.id,
          'name': c.name,
          'x': c.position.x,
          'y': c.position.y,
          'z': c.position.z,
          'rotation': c.rotation,
          'tilt': c.tilt,
          'focalLength': c.focalLength,
          'sensorW': c.sensorSize.widthMm,
          'sensorH': c.sensorSize.heightMm,
          'hFov': c.fieldOfView,
          'vFov': c.verticalFieldOfView,
        },
    ],
    'actorPaths': [
      for (final p in scene.actorPaths)        {
          'actorId': p.actorId,
          'points': [
            for (final pt in p.points)
              {
                'id': pt.id,
                'x': pt.x,
                'y': pt.y,
                'time': pt.time,
                'pause': pt.pauseAfter,
                'rotation': pt.rotation,
                'segmentMode': pt.segmentMode,
              },
          ],
        },
    ],
    'cameraPoints': [
      for (final p in cameraPoints)
        {
          'id': p.id,
          'time': p.time,
          'x': p.x,
          'y': p.y,
          'height': p.height,
          'yaw': p.yaw,
          'tilt': p.tilt,
          'focalLength': p.focalLength,
          'segmentMode': p.segmentMode,
        },
    ],
    'replicas': [
      for (final r in scene.replicas)
        {
          'id': r.id,
          'text': r.text,
          'character': r.characterName,
          'actorId': scene.actors
              .where((a) => a.name == r.characterName)
              .firstOrNull
              ?.id,
          'start': r.start,
          'duration': r.duration,
        },
    ],
    'bubblesEnabled': scene.replicaBubblesEnabled,
    'locationType': scene.locationType,
    'showGrid': scene.showGrid,
    'snapStepM': scene.snapStepM,
  };
}
