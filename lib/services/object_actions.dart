import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../models/geometry/point.dart';
import '../models/scene_objects/actor_path.dart';
import '../models/scene_state.dart';
import 'selection_controller.dart';

/// Действия над выделенным объектом: дублирование и выравнивание (Этап 2).
/// Чистые функции над сценой; вызывающий код сам записывает undo.

const _uuid = Uuid();

/// Сдвиг копии относительно оригинала, м.
const double duplicateOffset = 0.3;

/// Дублирует каждый выделенный объект со сдвигом [duplicateOffset] по обеим осям.
/// Возвращает новую сцену и выделение копий (индексы актуальны для новой сцены).
(SceneState, List<SelectedObject>) duplicateSelectedObjects(
  SceneState scene,
  List<SelectedObject> selected,
) {
  var result = scene;
  final copies = <SelectedObject>[];

  for (final sel in selected) {
    final idx = resolveSelectionIndex(result, sel);
    if (idx == null) continue;
    switch (sel.type) {
      case SelectionType.wall:
        final w = result.walls[idx];
        final copy = w.copyWith(
          id: _uuid.v4(),
          start: w.start.copyWith(x: w.start.x + duplicateOffset, y: w.start.y + duplicateOffset),
          end: w.end.copyWith(x: w.end.x + duplicateOffset, y: w.end.y + duplicateOffset),
          locked: false,
        );
        result = result.addWall(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.walls.length - 1));
      case SelectionType.opening:
        final o = result.openings[idx];
        final wallIdx = result.walls.indexWhere((w) => w.id == o.wallId);
        final wallLen = wallIdx >= 0 ? result.walls[wallIdx].length : 0.0;
        final half = math.min(o.width / 2, wallLen / 2);
        final newPos = wallLen > 0
            ? (o.position + duplicateOffset).clamp(half, wallLen - half)
            : o.position;
        final copy = o.copyWith(id: _uuid.v4(), position: newPos, locked: false);
        result = result.addOpening(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.openings.length - 1));
      case SelectionType.fixture:
        final f = result.fixtures[idx];
        final copy = f.copyWith(
          id: _uuid.v4(),
          position: f.position.copyWith(
              x: f.position.x + duplicateOffset, y: f.position.y + duplicateOffset),
        );
        result = result.addFixture(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.fixtures.length - 1));
      case SelectionType.actor:
        final a = result.actors[idx];
        final copy = a.copyWith(
          id: _uuid.v4(),
          position: Point(a.position.x + duplicateOffset, a.position.y + duplicateOffset),
        );
        result = result.addActor(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.actors.length - 1));
      case SelectionType.camera:
        final c = result.cameras[idx];
        final copy = c.copyWith(
          id: _uuid.v4(),
          position: c.position.copyWith(
              x: c.position.x + duplicateOffset, y: c.position.y + duplicateOffset),
        );
        result = result.addCamera(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.cameras.length - 1));
      case SelectionType.stand:
        final s = result.stands[idx];
        final copy = s.copyWith(
          id: _uuid.v4(),
          position: Point(s.position.x + duplicateOffset, s.position.y + duplicateOffset),
        );
        result = result.addStand(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.stands.length - 1));
      case SelectionType.furniture:
        final item = result.furniture[idx];
        final copy = item.copyWith(
          id: _uuid.v4(),
          position: Point(
              item.position.x + duplicateOffset, item.position.y + duplicateOffset),
          locked: false,
        );
        result = result.addFurniture(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.furniture.length - 1));
      case SelectionType.note:
        final n = result.notes[idx];
        final copy = n.copyWith(
          id: _uuid.v4(),
          position: Point(n.position.x + duplicateOffset, n.position.y + duplicateOffset),
        );
        result = result.addNote(copy);
        copies.add(SelectedObject(
            id: copy.id, type: sel.type, index: result.notes.length - 1));
      case SelectionType.pathPoint:
        // Дублирование точки маршрута: копия со сдвигом после оригинала.
        final path = result.actorPaths
            .where((p) => p.points.any((pt) => pt.id == sel.id))
            .firstOrNull;
        if (path != null) {
          final at = path.points.indexWhere((p) => p.id == sel.id);
          if (at >= 0) {
            final src = path.points[at];
            final copy = src.copyWith(
                id: _uuid.v4(), x: src.x + duplicateOffset, y: src.y);
            final pts = [...path.points]..insert(at + 1, copy);
            result = result.upsertActorPath(ActorPath(
                actorId: path.actorId, points: retimePoints(pts)));
            copies.add(SelectedObject(
                id: copy.id,
                type: sel.type,
                index: at + 1));
          }
        }
    }
  }
  return (result, copies);
}

/// Выравнивает позиционные объекты выделения по первому из них:
/// [alignX] — общая координата X (левые края по одной вертикали),
/// иначе общая Y. Стены и проёмы не участвуют (у них нет своей точки).
SceneState alignSelectedObjects(
  SceneState scene,
  List<SelectedObject> selected, {
  required bool alignX,
}) {
  (double, double)? positionOf(SceneState s, SelectedObject sel) {
    final idx = resolveSelectionIndex(s, sel);
    if (idx == null) return null;
    return switch (sel.type) {
      SelectionType.fixture => (s.fixtures[idx].position.x, s.fixtures[idx].position.y),
      SelectionType.camera => (s.cameras[idx].position.x, s.cameras[idx].position.y),
      SelectionType.actor => (s.actors[idx].position.x, s.actors[idx].position.y),
      SelectionType.stand => (s.stands[idx].position.x, s.stands[idx].position.y),
      SelectionType.furniture => (s.furniture[idx].position.x, s.furniture[idx].position.y),
      SelectionType.note => (s.notes[idx].position.x, s.notes[idx].position.y),
      _ => null,
    };
  }

  final first = selected.isEmpty ? null : positionOf(scene, selected.first);
  if (first == null) return scene;
  final target = alignX ? first.$1 : first.$2;

  var result = scene;
  for (final sel in selected) {
    final idx = resolveSelectionIndex(result, sel);
    if (idx == null) continue;
    switch (sel.type) {
      case SelectionType.fixture:
        final f = result.fixtures[idx];
        result = result.updateFixtureAt(
            idx,
            f.copyWith(
                position: alignX
                    ? f.position.copyWith(x: target)
                    : f.position.copyWith(y: target)));
      case SelectionType.camera:
        final c = result.cameras[idx];
        result = result.updateCameraAt(
            idx,
            c.copyWith(
                position: alignX
                    ? c.position.copyWith(x: target)
                    : c.position.copyWith(y: target)));
      case SelectionType.actor:
        final a = result.actors[idx];
        result = result.updateActorAt(
            idx,
            a.copyWith(
                position: Point(alignX ? target : a.position.x,
                    alignX ? a.position.y : target)));
      case SelectionType.stand:
        final s = result.stands[idx];
        result = result.updateStandAt(
            idx,
            s.copyWith(
                position: Point(alignX ? target : s.position.x,
                    alignX ? s.position.y : target)));
      case SelectionType.furniture:
        final item = result.furniture[idx];
        result = result.updateFurnitureAt(
            idx,
            item.copyWith(
                position: Point(alignX ? target : item.position.x,
                    alignX ? item.position.y : target)));
      case SelectionType.note:
        final n = result.notes[idx];
        result = result.updateNoteAt(
            idx,
            n.copyWith(
                position: Point(alignX ? target : n.position.x,
                    alignX ? n.position.y : target)));
      default:
        break;
    }
  }
  return result;
}

/// Признак «объект заблокирован» для типов с флагом locked (стена/проём/мебель).
bool isLockedObject(SceneState scene, SelectedObject sel) {
  final idx = resolveSelectionIndex(scene, sel);
  if (idx == null) return false;
  return switch (sel.type) {
    SelectionType.wall => scene.walls[idx].locked,
    SelectionType.opening => scene.openings[idx].locked,
    SelectionType.furniture => scene.furniture[idx].locked,
    _ => false,
  };
}

/// Переключает блокировку у стены/проёма/мебели по выделению. Возвращает
/// новую сцену; для остальных типов сцена не меняется.
SceneState toggleLockSelected(SceneState scene, List<SelectedObject> selected) {
  var result = scene;
  for (final sel in selected) {
    final idx = resolveSelectionIndex(result, sel);
    if (idx == null) continue;
    switch (sel.type) {
      case SelectionType.wall:
        final w = result.walls[idx];
        result = result.updateWallAt(idx, w.copyWith(locked: !w.locked));
      case SelectionType.opening:
        final o = result.openings[idx];
        result = result.updateOpeningAt(idx, o.copyWith(locked: !o.locked));
      case SelectionType.furniture:
        final item = result.furniture[idx];
        result =
            result.updateFurnitureAt(idx, item.copyWith(locked: !item.locked));
      default:
        break;
    }
  }
  return result;
}
