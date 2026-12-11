import '../models/scene_state.dart';

/// Экспорт сцены для three.js (Этап 3б): чистая функция, покрыта unit-тестами.
/// Координаты плана: Dart x → three x, Dart y → three z, высота — three y.
Map<String, dynamic> exportSceneFor3D(
    SceneState scene, Set<String> selectedIds) {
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
          'x': f.position.x,
          'y': f.position.y,
          'width': f.size.width,
          'depth': f.size.height,
          'height': f.objectHeight,
          'rotation': f.rotation,
          'locked': f.locked,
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
          'castShadow': f.castShadow,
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
          'focalLength': c.focalLength,
        },
    ],
  };
}
