/// Сборка сцены из сценария (Фаза 2, шаг 2.6): чистая функция-планировщик.
///
/// По сценам сценария и текущей сцене проекта строит план: персонажи
/// реплик → записи персонажей и актёры; реплики → Replica на таймлайне
/// (длительности по скорости речи сцены); ремарки → маркеры таймлайна;
/// действия → новые кадры (linkedBlockIds), длительность кадра растёт
/// от реплик до следующего действия. Повторный запуск не дублирует:
/// собранные блоки помечены sourceBlockId/linkedBlockIds и пропускаются.
/// Применение плана — ShotController.applyScriptAssembly (один undo).
library;

import 'package:uuid/uuid.dart';

import '../models/geometry/point.dart';
import '../models/project/script_scene.dart';
import '../models/project/shot.dart';
import '../models/scene_objects/actor.dart';
import '../models/scene_objects/character_record.dart';
import '../models/scene_objects/replica.dart';
import '../models/scene_objects/timeline_marker.dart';
import '../models/scene_state.dart';

String _uuidV4() => const Uuid().v4();

String _normalizeName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

/// План сборки: что будет добавлено/обновлено в сцене и структуре.
class ScriptAssemblyPlan {
  final List<CharacterRecord> newCharacters;
  final List<CharacterRecord> updatedCharacters;
  final List<Actor> newActors;
  final List<Actor> updatedActors;
  final List<Replica> newReplicas;
  final List<TimelineMarker> newMarkers;
  final List<Shot> newShots;

  /// Сцена после применения (персонажи/актёры/реплики/маркеры) —
  /// она же снимок sceneState новых кадров.
  final SceneState assembledScene;

  /// Блоков пропущено как уже собранные ранее.
  final int skippedDuplicates;

  const ScriptAssemblyPlan({
    required this.newCharacters,
    required this.updatedCharacters,
    required this.newActors,
    required this.updatedActors,
    required this.newReplicas,
    required this.newMarkers,
    required this.newShots,
    required this.assembledScene,
    required this.skippedDuplicates,
  });

  bool get isEmpty =>
      newCharacters.isEmpty &&
      updatedCharacters.isEmpty &&
      newActors.isEmpty &&
      updatedActors.isEmpty &&
      newReplicas.isEmpty &&
      newMarkers.isEmpty &&
      newShots.isEmpty;
}

class _ShotAcc {
  final String? actionBlockId;
  final String description;
  final double start;
  double duration = 0;

  _ShotAcc({this.actionBlockId, required this.description, required this.start});
}

/// Построить план сборки одной сцены сценария в живую сцену проекта.
ScriptAssemblyPlan planScriptAssembly({
  required ScriptScene script,
  required SceneState scene,
  required SceneItem pairedScene,
  String Function()? newId,
}) {
  final id = newId ?? _uuidV4;
  final wps = scene.replicaWordsPerSecond;

  final newCharacters = <CharacterRecord>[];
  final updatedCharacters = <CharacterRecord>[];
  final newActors = <Actor>[];
  final updatedActors = <Actor>[];

  final charactersByName = <String, CharacterRecord>{
    for (final c in scene.characters) _normalizeName(c.name): c,
  };

  // 1) Персонажи и актёры — по репликам в порядке появления.
  final seenCharacters = <String>{};
  for (final block in script.sortedBlocks) {
    if (block.kind != kScriptBlockDialogue) continue;
    final displayName = block.character.trim();
    if (displayName.isEmpty) continue;
    final normalized = _normalizeName(displayName);
    if (!seenCharacters.add(normalized)) continue;

    var record = charactersByName[normalized];
    if (record == null) {
      record = CharacterRecord(id: id(), name: displayName);
      newCharacters.add(record);
      charactersByName[normalized] = record;
    }

    Actor? actor = scene.actors
        .where((a) => a.characterId == record!.id)
        .firstOrNull;
    actor ??= scene.actors
        .where((a) =>
            a.characterId == null && _normalizeName(a.name) == normalized)
        .firstOrNull;

    if (actor == null) {
      final slot = scene.actors.length + newActors.length;
      final created = Actor(
        id: id(),
        name: displayName,
        position: Point(-1.6 + (slot % 5) * 0.8, -1.2 + (slot ~/ 5) * 0.8),
        characterId: record.id,
      );
      newActors.add(created);
      if (record.actorId != created.id) {
        final linked = record.copyWith(actorId: created.id);
        if (newCharacters.contains(record)) {
          newCharacters[newCharacters.indexOf(record)] = linked;
        } else {
          updatedCharacters.add(linked);
        }
        charactersByName[normalized] = linked;
      }
    } else if (actor.characterId == null) {
      updatedActors.add(actor.copyWith(characterId: record.id));
      if (record.actorId != actor.id) {
        final linked = record.copyWith(actorId: actor.id);
        if (newCharacters.contains(record)) {
          newCharacters[newCharacters.indexOf(record)] = linked;
        } else {
          updatedCharacters.add(linked);
        }
        charactersByName[normalized] = linked;
      }
    }
  }

  // 2) Временные блоки: реплики, маркеры, кадры-аккумуляторы.
  final usedReplicaSources = <String>{
    for (final r in scene.replicas)
      if (r.sourceBlockId.isNotEmpty) r.sourceBlockId,
  };
  final usedMarkerSources = <String>{
    for (final m in scene.timelineMarkers)
      if (m.sourceBlockId.isNotEmpty) m.sourceBlockId,
  };
  final usedShotLinks = <String>{
    for (final shot in pairedScene.shots) ...shot.linkedBlockIds,
  };

  var cursor = scene.replicas.fold(0.0, (m, r) => r.end > m ? r.end : m);
  var skipped = 0;
  final newReplicas = <Replica>[];
  final newMarkers = <TimelineMarker>[];
  final accumulators = <_ShotAcc>[];
  _ShotAcc? open;

  for (final block in script.sortedBlocks) {
    switch (block.kind) {
      case kScriptBlockAction:
        if (usedShotLinks.contains(block.id)) {
          skipped++;
          open = null;
          continue;
        }
        final est = estimateReplicaDuration(block.text, wordsPerSecond: wps);
        final duration = est < 1.5 ? 1.5 : est;
        open = _ShotAcc(
            actionBlockId: block.id,
            description: block.text,
            start: cursor)
          ..duration = duration;
        accumulators.add(open);
        cursor += duration;
      case kScriptBlockDialogue:
        if (usedReplicaSources.contains(block.id)) {
          skipped++;
          continue;
        }
        final est = estimateReplicaDuration(block.text, wordsPerSecond: wps);
        open ??= _ShotAcc(description: '', start: cursor);
        if (!accumulators.contains(open)) accumulators.add(open);
        newReplicas.add(Replica(
          id: id(),
          text: block.text,
          characterName: block.character.trim(),
          start: cursor,
          duration: est,
          sourceBlockId: block.id,
        ));
        usedReplicaSources.add(block.id);
        open.duration += est;
        cursor += est;
      case kScriptBlockRemark:
        if (usedMarkerSources.contains(block.id)) {
          skipped++;
          continue;
        }
        newMarkers.add(TimelineMarker(
          id: id(),
          time: cursor,
          text: block.text,
          sourceBlockId: block.id,
        ));
        usedMarkerSources.add(block.id);
      default:
        break;
    }
  }

  // 3) Собранная сцена и кадры со снимком этой сцены.
  final charactersById = <String, CharacterRecord>{
    for (final c in scene.characters) c.id: c,
    for (final c in updatedCharacters) c.id: c,
    for (final c in newCharacters) c.id: c,
  };
  final actorsById = <String, Actor>{
    for (final a in scene.actors) a.id: a,
    for (final a in updatedActors) a.id: a,
    for (final a in newActors) a.id: a,
  };
  final assembledScene = scene.copyWith(
    characters: charactersById.values.toList(),
    actors: actorsById.values.toList(),
    replicas: [...scene.replicas, ...newReplicas],
    timelineMarkers: [...scene.timelineMarkers, ...newMarkers],
  );

  var nextNumber = 1;
  for (final shot in pairedScene.shots) {
    final parsed = int.tryParse(shot.number.trim());
    if (parsed != null && parsed >= nextNumber) nextNumber = parsed + 1;
  }
  final newShots = <Shot>[
    for (final acc in accumulators)
      Shot(
        id: id(),
        number: '${nextNumber++}',
        description: acc.description,
        durationSeconds: acc.duration.clamp(0.5, 3600).toDouble(),
        miseStart: acc.start,
        format: pairedScene.defaultFormat,
        sceneState: assembledScene,
        linkedBlockIds: acc.actionBlockId == null ? const [] : [acc.actionBlockId!],
      ),
  ];

  return ScriptAssemblyPlan(
    newCharacters: newCharacters,
    updatedCharacters: updatedCharacters,
    newActors: newActors,
    updatedActors: updatedActors,
    newReplicas: newReplicas,
    newMarkers: newMarkers,
    newShots: newShots,
    assembledScene: assembledScene,
    skippedDuplicates: skipped,
  );
}
