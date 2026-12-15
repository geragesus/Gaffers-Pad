/// Состояние и операции над ключами таймлайна (AE/Premiere-семантика):
/// мультиселект ключей актёров и камеры (Shift+клик — добавить),
/// Delete — удалить выбранное, F9 — Easy Ease вкл/выкл,
/// PageUp/PageDown — переход к соседнему ключу, Home/End — начало/конец.
/// Выбор хранится здесь (общий для виджета таймлайна и глобальной клавиатуры),
/// id ключей: 'a:<pointId>' — актёр, 'c:<pointId>' — камера.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/project/camera_point.dart';
import '../models/scene_objects/actor_path.dart';
import 'mise_playback.dart';
import 'scene_controller.dart';
import 'selection_controller.dart';
import 'shot_controller.dart';
import 'undo_manager.dart';

/// Выбранные ключи таймлайна (id вида 'a:…​' / 'c:…').
final timelineKeySelectionProvider =
    StateProvider<Set<String>>((ref) => const {});

String actorKeyId(String pointId) => 'a:$pointId';
String camKeyId(String pointId) => 'c:$pointId';

bool _isActorKey(String k) => k.startsWith('a:');
bool _isCamKey(String k) => k.startsWith('c:');

/// Конец таймлайна сцены: максимум из концов кадров, маршрутов и реплик.
double timelineEndTime(dynamic ref) {
  final structure = ref.read(shotControllerProvider) as ProjectStructure;
  final scene = ref.read(sceneControllerProvider);
  var end = 0.0;
  for (final s in structure.scenes) {
    for (final sh in s.shots) {
      final e = sh.miseStart + sh.durationSeconds;
      if (e > end) end = e;
    }
  }
  for (final p in scene.actorPaths) {
    if (p.duration > end) end = p.duration;
  }
  for (final r in scene.replicas) {
    if (r.end > end) end = r.end;
  }
  return end;
}

/// Все времена ключей (для PageUp/PageDown): маршруты актёров, камера
/// и свет текущего кадра, маркеры сцены.
List<double> allKeyTimes(dynamic ref) {
  final structure = ref.read(shotControllerProvider) as ProjectStructure;
  final scene = ref.read(sceneControllerProvider);
  final times = <double>{};
  for (final p in scene.actorPaths) {
    for (final pt in p.points) {
      times.add(pt.time);
    }
  }
  final shot = structure.currentShot;
  if (shot != null) {
    for (final p in shot.cameraPoints) {
      times.add(shot.miseStart + p.time);
    }
    for (final k in shot.lightKeys) {
      times.add(shot.miseStart + k.time);
    }
  }
  for (final m in scene.timelineMarkers) {
    times.add(m.time);
  }
  return times.toList()..sort();
}

/// PageUp (−1) / PageDown (+1): прыжок к соседнему ключу от курсора.
bool jumpToNeighborKey(dynamic ref, int dir) {
  final times = allKeyTimes(ref);
  if (times.isEmpty) return false;
  final t = ref.read(misePlaybackProvider).time as double;
  double? target;
  if (dir < 0) {
    for (final time in times.reversed) {
      if (time < t - 0.001) {
        target = time;
        break;
      }
    }
  } else {
    for (final time in times) {
      if (time > t + 0.001) {
        target = time;
        break;
      }
    }
  }
  if (target == null) return false;
  ref.read(misePlaybackProvider.notifier).seek(target);
  return true;
}

/// Удалить выбранные ключи (актёров и камеры) одним шагом undo.
/// Возвращает false, если выбор пуст (клавиша уходит дальше по цепочке).
bool deleteSelectedTimelineKeys(dynamic ref) {
  final sel = ref.read(timelineKeySelectionProvider) as Set<String>;
  if (sel.isEmpty) return false;
  final scene = ref.read(sceneControllerProvider);
  final structure = ref.read(shotControllerProvider) as ProjectStructure;
  ref.read(undoManagerProvider.notifier).recordAction(scene);

  var next = scene;
  final actorPointIds = {
    for (final k in sel)
      if (_isActorKey(k)) k.substring(2),
  };
  if (actorPointIds.isNotEmpty) {
    for (final path in scene.actorPaths) {
      final kept = <PathPoint>[
        for (final p in path.points)
          if (!actorPointIds.contains(p.id)) p,
      ];
      if (kept.length != path.points.length) {
        next = next.upsertActorPath(
            ActorPath(actorId: path.actorId, points: kept));
      }
    }
  }
  final camPointIds = {
    for (final k in sel)
      if (_isCamKey(k)) k.substring(2),
  };
  ref.read(sceneControllerProvider.notifier).setState(next);

  if (camPointIds.isNotEmpty) {
    final ctrl = ref.read(shotControllerProvider.notifier) as ShotController;
    for (final sceneItem in structure.scenes) {
      for (final shot in sceneItem.shots) {
        if (shot.cameraPoints.any((p) => camPointIds.contains(p.id))) {
          ctrl.updateShot(
            shot.id,
            (s) => s.copyWith(cameraPoints: [
              for (final p in s.cameraPoints)
                if (!camPointIds.contains(p.id)) p,
            ]),
            record: false,
          );
        }
      }
    }
  }
  ref.read(selectionControllerProvider.notifier).clearSelection();
  ref.read(timelineKeySelectionProvider.notifier).state = const {};
  return true;
}

/// F9 (AE Easy Ease): если все выбранные ключи уже easeEnds — вернуть linear,
/// иначе поставить easeEnds всем выбранным. Один шаг undo.
bool toggleEaseOnSelectedKeys(dynamic ref) {
  final sel = ref.read(timelineKeySelectionProvider) as Set<String>;
  if (sel.isEmpty) return false;
  final scene = ref.read(sceneControllerProvider);
  final structure = ref.read(shotControllerProvider) as ProjectStructure;

  bool allEased = true;
  var any = false;
  for (final path in scene.actorPaths) {
    for (final p in path.points) {
      if (sel.contains(actorKeyId(p.id))) {
        any = true;
        if (p.segmentMode != actorSegmentEaseEnds) allEased = false;
      }
    }
  }
  final camSelected = <String>{
    for (final k in sel)
      if (_isCamKey(k)) k.substring(2),
  };
  for (final sceneItem in structure.scenes) {
    for (final shot in sceneItem.shots) {
      for (final p in shot.cameraPoints) {
        if (camSelected.contains(p.id)) {
          any = true;
          if (p.segmentMode != camSegmentEaseEnds) allEased = false;
        }
      }
    }
  }
  if (!any) return false;
  final newMode = allEased ? actorSegmentLinear : actorSegmentEaseEnds;

  ref.read(undoManagerProvider.notifier).recordAction(scene);
  if (sel.any(_isActorKey)) {
    var next = scene;
    for (final path in scene.actorPaths) {
      final pts = <PathPoint>[
        for (final p in path.points)
          sel.contains(actorKeyId(p.id))
              ? p.copyWith(segmentMode: newMode)
              : p,
      ];
      next = next.upsertActorPath(
          ActorPath(actorId: path.actorId, points: pts));
    }
    ref.read(sceneControllerProvider.notifier).setState(next);
  }
  if (camSelected.isNotEmpty) {
    final ctrl = ref.read(shotControllerProvider.notifier) as ShotController;
    for (final sceneItem in structure.scenes) {
      for (final shot in sceneItem.shots) {
        if (shot.cameraPoints.any((p) => camSelected.contains(p.id))) {
          ctrl.updateShot(
            shot.id,
            (s) => s.copyWith(cameraPoints: [
              for (final p in s.cameraPoints)
                camSelected.contains(p.id)
                    ? p.copyWith(segmentMode: newMode)
                    : p,
            ]),
            record: false,
          );
        }
      }
    }
  }
  return true;
}

/// Id нового ключа для вставки из буфера (копия сохраняет сегментный режим).
String newKeyId() => const Uuid().v4();
