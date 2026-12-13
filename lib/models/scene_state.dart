import 'package:flutter/foundation.dart';

import 'project/floor.dart';
import 'scene_objects/actor.dart';
import 'scene_objects/actor_path.dart';
import 'scene_objects/body_block.dart';
import 'scene_objects/character_record.dart';
import 'scene_objects/replica.dart';
import 'scene_objects/timeline_marker.dart';
import 'scene_objects/camera.dart';
import 'scene_objects/fixture.dart';
import 'scene_objects/flag.dart';
import 'scene_objects/furniture.dart';
import 'scene_objects/measurement_annotation.dart';
import 'scene_objects/note.dart';
import 'scene_objects/opening.dart';
import 'scene_objects/stand.dart';
import 'scene_objects/wall.dart';

/// Состояние сцены, содержащее все объекты.
///
/// Immutable — все изменения возвращают новый экземпляр через [copyWith].
@immutable
class SceneState {
  /// Список стен
  final List<Wall> walls;

  /// Список проёмов (двери, окна)
  final List<Opening> openings;

  /// Список актёров
  final List<Actor> actors;

  /// Список камер
  final List<Camera> cameras;

  /// Список осветительных приборов
  final List<Fixture> fixtures;

  /// Список стоек
  final List<Stand> stands;

  /// Список мебели
  final List<Furniture> furniture;

  /// Список флагов и сеток
  final List<Flag> flags;

  /// Список аннотаций измерений (Requirement 58.4)
  final List<MeasurementAnnotation> measurementAnnotations;

  /// Список заметок (Requirement 34.1–34.5, 50.1–50.4)
  final List<Note> notes;

  /// Фоновое изображение (путь к файлу)
  final String? backgroundImagePath;

  /// Масштаб фонового изображения (ширина в метрах)
  final double backgroundImageScale;

  /// Позиция фонового изображения (смещение X в метрах)
  final double backgroundImageOffsetX;

  /// Позиция фонового изображения (смещение Y в метрах)
  final double backgroundImageOffsetY;

  /// Прозрачность фонового изображения (0.0–1.0)
  final double backgroundImageOpacity;

  /// Список этажей (Requirement 55.1, 55.2)
  final List<Floor> floors;

  /// ID активного этажа; null = показывать все этажи (Requirement 55.3)
  final String? activeFloorId;

  /// Маршруты актёров (Этап 4). Старые файлы без поля — пустой список.
  final List<ActorPath> actorPaths;

  /// Маркеры общего таймлайна сцены (R3). Старые файлы — пустой список.
  final List<TimelineMarker> timelineMarkers;

  /// Реплики сцены (R5). Старые файлы — пустой список.
  final List<Replica> replicas;

  /// Скорость речи для оценки длительности реплик, слов/с (R5).
  final double replicaWordsPerSecond;

  /// Показывать облачка реплик в 3D (R5).
  final bool replicaBubblesEnabled;

  /// Персонажи-шаблоны (R5, C1). Старые файлы — пустой список.
  final List<CharacterRecord> characters;

  /// Блоки анимации частей тела (R6). Старые файлы — пустой список.
  final List<BodyBlock> bodyBlocks;

  /// Тип локации (R7): 'interior' | 'exterior' | 'studio'. Старые файлы — interior.
  final String locationType;

  /// Показывать сетку на плане и в 3D (R7).
  final bool showGrid;

  /// Шаг привязки конструктора локации, м (R7): 0.1 / 0.25 / 0.5 / 1.
  final double snapStepM;

  const SceneState({
    this.walls = const [],
    this.openings = const [],
    this.actors = const [],
    this.cameras = const [],
    this.fixtures = const [],
    this.stands = const [],
    this.furniture = const [],
    this.flags = const [],
    this.measurementAnnotations = const [],
    this.notes = const [],
    this.backgroundImagePath,
    this.backgroundImageScale = 1.0,
    this.backgroundImageOffsetX = 0.0,
    this.backgroundImageOffsetY = 0.0,
    this.backgroundImageOpacity = 1.0,
    this.floors = const [],
    this.activeFloorId,
    this.actorPaths = const [],
    this.timelineMarkers = const [],
    this.replicas = const [],
    this.replicaWordsPerSecond = 2.5,
    this.replicaBubblesEnabled = true,
    this.characters = const [],
    this.bodyBlocks = const [],
    this.locationType = 'interior',
    this.showGrid = true,
    this.snapStepM = 0.1,
  });

  /// Создать пустую сцену
  factory SceneState.empty() => const SceneState();

  /// Создать из JSON
  factory SceneState.fromJson(Map<String, dynamic> json) => SceneState(
        walls: (json['walls'] as List<dynamic>? ?? [])
            .map((e) => Wall.fromJson(e as Map<String, dynamic>))
            .toList(),
        openings: (json['openings'] as List<dynamic>? ?? [])
            .map((e) => Opening.fromJson(e as Map<String, dynamic>))
            .toList(),
        actors: (json['actors'] as List<dynamic>? ?? [])
            .map((e) => Actor.fromJson(e as Map<String, dynamic>))
            .toList(),
        cameras: (json['cameras'] as List<dynamic>? ?? [])
            .map((e) => Camera.fromJson(e as Map<String, dynamic>))
            .toList(),
        fixtures: (json['fixtures'] as List<dynamic>? ?? [])
            .map((e) => Fixture.fromJson(e as Map<String, dynamic>))
            .toList(),
        stands: (json['stands'] as List<dynamic>? ?? [])
            .map((e) => Stand.fromJson(e as Map<String, dynamic>))
            .toList(),
        furniture: (json['furniture'] as List<dynamic>? ?? [])
            .map((e) => Furniture.fromJson(e as Map<String, dynamic>))
            .toList(),
        flags: (json['flags'] as List<dynamic>? ?? [])
            .map((e) => Flag.fromJson(e as Map<String, dynamic>))
            .toList(),
        measurementAnnotations:
            (json['measurementAnnotations'] as List<dynamic>? ?? [])
                .map((e) =>
                    MeasurementAnnotation.fromJson(e as Map<String, dynamic>))
                .toList(),
        notes: (json['notes'] as List<dynamic>? ?? [])
            .map((e) => Note.fromJson(e as Map<String, dynamic>))
            .toList(),
        backgroundImagePath: json['backgroundImagePath'] as String?,
        backgroundImageScale:
            (json['backgroundImageScale'] as num? ?? 1.0).toDouble(),
        backgroundImageOffsetX:
            (json['backgroundImageOffsetX'] as num? ?? 0.0).toDouble(),
        backgroundImageOffsetY:
            (json['backgroundImageOffsetY'] as num? ?? 0.0).toDouble(),
        backgroundImageOpacity:
            (json['backgroundImageOpacity'] as num? ?? 1.0).toDouble(),
        floors: (json['floors'] as List<dynamic>? ?? [])
            .map((e) => Floor.fromJson(e as Map<String, dynamic>))
            .toList(),
        activeFloorId: json['activeFloorId'] as String?,
        actorPaths: (json['actorPaths'] as List<dynamic>? ?? [])
            .map((e) => ActorPath.fromJson(e as Map<String, dynamic>))
            .toList(),
        timelineMarkers: (json['timelineMarkers'] as List<dynamic>? ?? [])
            .map((e) => TimelineMarker.fromJson(e as Map<String, dynamic>))
            .toList(),
        replicas: (json['replicas'] as List<dynamic>? ?? [])
            .map((e) => Replica.fromJson(e as Map<String, dynamic>))
            .toList(),
        replicaWordsPerSecond:
            (json['replicaWordsPerSecond'] as num? ?? 2.5).toDouble(),
        replicaBubblesEnabled: json['replicaBubblesEnabled'] as bool? ?? true,
        characters: (json['characters'] as List<dynamic>? ?? [])
            .map((e) => CharacterRecord.fromJson(e as Map<String, dynamic>))
            .toList(),
        bodyBlocks: (json['bodyBlocks'] as List<dynamic>? ?? [])
            .map((e) => BodyBlock.fromJson(e as Map<String, dynamic>))
            .toList(),
        locationType: switch (json['locationType'] as String?) {
          'exterior' || 'studio' => json['locationType'] as String,
          _ => 'interior',
        },
        showGrid: json['showGrid'] as bool? ?? true,
        snapStepM: const [0.1, 0.25, 0.5, 1.0].contains(
                (json['snapStepM'] as num? ?? 0.1).toDouble())
            ? (json['snapStepM'] as num? ?? 0.1).toDouble()
            : 0.1,
      );

  /// Сериализовать в JSON
  Map<String, dynamic> toJson() => {
        'walls': walls.map((e) => e.toJson()).toList(),
        'openings': openings.map((e) => e.toJson()).toList(),
        'actors': actors.map((e) => e.toJson()).toList(),
        'cameras': cameras.map((e) => e.toJson()).toList(),
        'fixtures': fixtures.map((e) => e.toJson()).toList(),
        'stands': stands.map((e) => e.toJson()).toList(),
        'furniture': furniture.map((e) => e.toJson()).toList(),
        'flags': flags.map((e) => e.toJson()).toList(),
        'measurementAnnotations':
            measurementAnnotations.map((e) => e.toJson()).toList(),
        'notes': notes.map((e) => e.toJson()).toList(),
        'backgroundImagePath': backgroundImagePath,
        'backgroundImageScale': backgroundImageScale,
        'backgroundImageOffsetX': backgroundImageOffsetX,
        'backgroundImageOffsetY': backgroundImageOffsetY,
        'backgroundImageOpacity': backgroundImageOpacity,
        'floors': floors.map((f) => f.toJson()).toList(),
        if (activeFloorId != null) 'activeFloorId': activeFloorId,
        if (actorPaths.isNotEmpty)
          'actorPaths': actorPaths.map((e) => e.toJson()).toList(),
        if (timelineMarkers.isNotEmpty)
          'timelineMarkers': timelineMarkers.map((e) => e.toJson()).toList(),
        if (replicas.isNotEmpty)
          'replicas': replicas.map((e) => e.toJson()).toList(),
        if (replicaWordsPerSecond != 2.5)
          'replicaWordsPerSecond': replicaWordsPerSecond,
        if (!replicaBubblesEnabled) 'replicaBubblesEnabled': false,
        if (characters.isNotEmpty)
          'characters': characters.map((e) => e.toJson()).toList(),
        if (bodyBlocks.isNotEmpty)
          'bodyBlocks': bodyBlocks.map((e) => e.toJson()).toList(),
        if (locationType != 'interior') 'locationType': locationType,
        if (!showGrid) 'showGrid': false,
        if (snapStepM != 0.1) 'snapStepM': snapStepM,
      };

  /// Вернуть копию с изменёнными полями
  SceneState copyWith({
    List<Wall>? walls,
    List<Opening>? openings,
    List<Actor>? actors,
    List<Camera>? cameras,
    List<Fixture>? fixtures,
    List<Stand>? stands,
    List<Furniture>? furniture,
    List<Flag>? flags,
    List<MeasurementAnnotation>? measurementAnnotations,
    List<Note>? notes,
    String? backgroundImagePath,
    double? backgroundImageScale,
    double? backgroundImageOffsetX,
    double? backgroundImageOffsetY,
    double? backgroundImageOpacity,
    bool clearBackgroundImage = false,
    List<Floor>? floors,
    String? activeFloorId,
    bool clearActiveFloorId = false,
    List<ActorPath>? actorPaths,
    List<TimelineMarker>? timelineMarkers,
    List<Replica>? replicas,
    double? replicaWordsPerSecond,
    bool? replicaBubblesEnabled,
    List<CharacterRecord>? characters,
    List<BodyBlock>? bodyBlocks,
    String? locationType,
    bool? showGrid,
    double? snapStepM,
  }) =>
      SceneState(
        walls: walls ?? this.walls,
        openings: openings ?? this.openings,
        actors: actors ?? this.actors,
        cameras: cameras ?? this.cameras,
        fixtures: fixtures ?? this.fixtures,
        stands: stands ?? this.stands,
        furniture: furniture ?? this.furniture,
        flags: flags ?? this.flags,
        measurementAnnotations:
            measurementAnnotations ?? this.measurementAnnotations,
        notes: notes ?? this.notes,
        backgroundImagePath: clearBackgroundImage
            ? null
            : backgroundImagePath ?? this.backgroundImagePath,
        backgroundImageScale: backgroundImageScale ?? this.backgroundImageScale,
        backgroundImageOffsetX:
            backgroundImageOffsetX ?? this.backgroundImageOffsetX,
        backgroundImageOffsetY:
            backgroundImageOffsetY ?? this.backgroundImageOffsetY,
        backgroundImageOpacity:
            backgroundImageOpacity ?? this.backgroundImageOpacity,
        floors: floors ?? this.floors,
        activeFloorId:
            clearActiveFloorId ? null : activeFloorId ?? this.activeFloorId,
        actorPaths: actorPaths ?? this.actorPaths,
        timelineMarkers: timelineMarkers ?? this.timelineMarkers,
        replicas: replicas ?? this.replicas,
        replicaWordsPerSecond:
            replicaWordsPerSecond ?? this.replicaWordsPerSecond,
        replicaBubblesEnabled:
            replicaBubblesEnabled ?? this.replicaBubblesEnabled,
        characters: characters ?? this.characters,
        bodyBlocks: bodyBlocks ?? this.bodyBlocks,
        locationType: locationType ?? this.locationType,
        showGrid: showGrid ?? this.showGrid,
        snapStepM: snapStepM ?? this.snapStepM,
      );

  // ── Удобные методы для работы с объектами ─────────────────────────────────

  /// Добавить стену
  SceneState addWall(Wall wall) => copyWith(walls: [...walls, wall]);

  /// Удалить стену по индексу
  SceneState removeWallAt(int index) {
    if (index < 0 || index >= walls.length) return this;
    return copyWith(walls: [...walls]..removeAt(index));
  }

  /// Обновить стену по индексу
  SceneState updateWallAt(int index, Wall wall) {
    if (index < 0 || index >= walls.length) return this;
    return copyWith(walls: [...walls]..[index] = wall);
  }

  /// Добавить проём
  SceneState addOpening(Opening opening) =>
      copyWith(openings: [...openings, opening]);

  /// Удалить проём по индексу
  SceneState removeOpeningAt(int index) {
    if (index < 0 || index >= openings.length) return this;
    return copyWith(openings: [...openings]..removeAt(index));
  }

  /// Обновить проём по индексу
  SceneState updateOpeningAt(int index, Opening opening) {
    if (index < 0 || index >= openings.length) return this;
    return copyWith(openings: [...openings]..[index] = opening);
  }

  /// Добавить актёра
  SceneState addActor(Actor actor) => copyWith(actors: [...actors, actor]);

  /// Удалить актёра по индексу (маршрут актёра удаляется вместе с ним)
  SceneState removeActorAt(int index) {
    if (index < 0 || index >= actors.length) return this;
    final removedId = actors[index].id;
    return copyWith(
      actors: [...actors]..removeAt(index),
      actorPaths: actorPaths.where((p) => p.actorId != removedId).toList(),
    );
  }

  /// Маршрут актёра по его id (null — маршрута нет).
  ActorPath? pathForActor(String actorId) {
    for (final p in actorPaths) {
      if (p.actorId == actorId) return p;
    }
    return null;
  }

  /// Создать или заменить маршрут актёра.
  SceneState upsertActorPath(ActorPath path) {
    final idx = actorPaths.indexWhere((p) => p.actorId == path.actorId);
    if (idx < 0) return copyWith(actorPaths: [...actorPaths, path]);
    return copyWith(actorPaths: [...actorPaths]..[idx] = path);
  }

  /// Убрать маршрут актёра.
  SceneState removeActorPath(String actorId) => copyWith(
      actorPaths: actorPaths.where((p) => p.actorId != actorId).toList());

  /// Добавить или заменить маркер таймлайна (R3).
  SceneState upsertTimelineMarker(TimelineMarker marker) {
    final idx = timelineMarkers.indexWhere((m) => m.id == marker.id);
    if (idx < 0) {
      final list = [...timelineMarkers, marker]
        ..sort((a, b) => a.time.compareTo(b.time));
      return copyWith(timelineMarkers: list);
    }
    return copyWith(
        timelineMarkers: [...timelineMarkers]..[idx] = marker);
  }

  /// Добавить или заменить реплику (R5).
  SceneState upsertReplica(Replica replica) {
    final idx = replicas.indexWhere((r) => r.id == replica.id);
    if (idx < 0) {
      final list = [...replicas, replica]
        ..sort((a, b) => a.start.compareTo(b.start));
      return copyWith(replicas: list);
    }
    return copyWith(replicas: [...replicas]..[idx] = replica);
  }

  /// Убрать реплику.
  SceneState removeReplica(String replicaId) => copyWith(
      replicas: replicas.where((r) => r.id != replicaId).toList());

  /// Добавить или заменить персонажа (R5, C1).
  SceneState upsertCharacter(CharacterRecord character) {
    final idx = characters.indexWhere((c) => c.id == character.id);
    if (idx < 0) return copyWith(characters: [...characters, character]);
    return copyWith(characters: [...characters]..[idx] = character);
  }

  /// Убрать персонажа.
  SceneState removeCharacter(String characterId) => copyWith(
      characters: characters.where((c) => c.id != characterId).toList());

  /// Убрать маркер таймлайна.
  SceneState removeTimelineMarker(String markerId) => copyWith(
      timelineMarkers:
          timelineMarkers.where((m) => m.id != markerId).toList());

  /// Добавить или заменить блок анимации части тела (R6).
  SceneState upsertBodyBlock(BodyBlock block) {
    final idx = bodyBlocks.indexWhere((b) => b.id == block.id);
    if (idx < 0) return copyWith(bodyBlocks: [...bodyBlocks, block]);
    return copyWith(bodyBlocks: [...bodyBlocks]..[idx] = block);
  }

  /// Убрать блок анимации части тела.
  SceneState removeBodyBlock(String blockId) => copyWith(
      bodyBlocks: bodyBlocks.where((b) => b.id != blockId).toList());

  /// Обновить актёра по индексу
  SceneState updateActorAt(int index, Actor actor) {
    if (index < 0 || index >= actors.length) return this;
    return copyWith(actors: [...actors]..[index] = actor);
  }

  /// Добавить камеру
  SceneState addCamera(Camera camera) =>
      copyWith(cameras: [...cameras, camera]);

  /// Удалить камеру по индексу
  SceneState removeCameraAt(int index) {
    if (index < 0 || index >= cameras.length) return this;
    return copyWith(cameras: [...cameras]..removeAt(index));
  }

  /// Обновить камеру по индексу
  SceneState updateCameraAt(int index, Camera camera) {
    if (index < 0 || index >= cameras.length) return this;
    return copyWith(cameras: [...cameras]..[index] = camera);
  }

  /// Добавить осветительный прибор
  SceneState addFixture(Fixture fixture) =>
      copyWith(fixtures: [...fixtures, fixture]);

  /// Удалить осветительный прибор по индексу
  SceneState removeFixtureAt(int index) {
    if (index < 0 || index >= fixtures.length) return this;
    return copyWith(fixtures: [...fixtures]..removeAt(index));
  }

  /// Обновить осветительный прибор по индексу
  SceneState updateFixtureAt(int index, Fixture fixture) {
    if (index < 0 || index >= fixtures.length) return this;
    return copyWith(fixtures: [...fixtures]..[index] = fixture);
  }

  /// Добавить стойку
  SceneState addStand(Stand stand) => copyWith(stands: [...stands, stand]);

  /// Удалить стойку по индексу
  SceneState removeStandAt(int index) {
    if (index < 0 || index >= stands.length) return this;
    return copyWith(stands: [...stands]..removeAt(index));
  }

  /// Обновить стойку по индексу
  SceneState updateStandAt(int index, Stand stand) {
    if (index < 0 || index >= stands.length) return this;
    return copyWith(stands: [...stands]..[index] = stand);
  }

  /// Добавить мебель
  SceneState addFurniture(Furniture item) =>
      copyWith(furniture: [...furniture, item]);

  /// Удалить мебель по индексу
  SceneState removeFurnitureAt(int index) {
    if (index < 0 || index >= furniture.length) return this;
    return copyWith(furniture: [...furniture]..removeAt(index));
  }

  /// Обновить мебель по индексу
  SceneState updateFurnitureAt(int index, Furniture item) {
    if (index < 0 || index >= furniture.length) return this;
    return copyWith(furniture: [...furniture]..[index] = item);
  }

  /// Добавить флаг или сетку
  SceneState addFlag(Flag flag) => copyWith(flags: [...flags, flag]);

  /// Удалить флаг по индексу
  SceneState removeFlagAt(int index) {
    if (index < 0 || index >= flags.length) return this;
    return copyWith(flags: [...flags]..removeAt(index));
  }

  /// Обновить флаг по индексу
  SceneState updateFlagAt(int index, Flag flag) {
    if (index < 0 || index >= flags.length) return this;
    return copyWith(flags: [...flags]..[index] = flag);
  }

  /// Удалить флаг по ID
  SceneState removeFlag(String flagId) {
    final idx = flags.indexWhere((f) => f.id == flagId);
    if (idx < 0) return this;
    return removeFlagAt(idx);
  }

  /// Обновить флаг по ID
  SceneState updateFlag(Flag updated) {
    final idx = flags.indexWhere((f) => f.id == updated.id);
    if (idx < 0) return this;
    return updateFlagAt(idx, updated);
  }

  // ── Методы для работы с заметками (Requirement 34.1–34.5, 50.1–50.4) ────

  /// Добавить заметку.
  SceneState addNote(Note note) => copyWith(notes: [...notes, note]);

  /// Удалить заметку по индексу.
  SceneState removeNoteAt(int index) {
    if (index < 0 || index >= notes.length) return this;
    return copyWith(notes: [...notes]..removeAt(index));
  }

  /// Обновить заметку по индексу.
  SceneState updateNoteAt(int index, Note note) {
    if (index < 0 || index >= notes.length) return this;
    return copyWith(notes: [...notes]..[index] = note);
  }

  /// Удалить заметку по ID.
  SceneState removeNote(String noteId) {
    final idx = notes.indexWhere((n) => n.id == noteId);
    if (idx < 0) return this;
    return removeNoteAt(idx);
  }

  /// Обновить заметку по ID.
  SceneState updateNote(Note updated) {
    final idx = notes.indexWhere((n) => n.id == updated.id);
    if (idx < 0) return this;
    return updateNoteAt(idx, updated);
  }

  /// Следующий порядковый номер для новой заметки.
  int get nextNoteNumber => notes.isEmpty
      ? 1
      : notes.map((n) => n.number).reduce((a, b) => a > b ? a : b) + 1;

  // ── Методы для работы с аннотациями измерений (Requirement 58.4) ─────────

  /// Добавить аннотацию измерения.
  SceneState addMeasurementAnnotation(MeasurementAnnotation annotation) =>
      copyWith(measurementAnnotations: [
        ...measurementAnnotations,
        annotation,
      ]);

  /// Удалить аннотацию измерения по ID.
  SceneState removeMeasurementAnnotation(String annotationId) {
    final updated =
        measurementAnnotations.where((a) => a.id != annotationId).toList();
    return copyWith(measurementAnnotations: updated);
  }

  /// Обновить аннотацию измерения по ID.
  SceneState updateMeasurementAnnotation(MeasurementAnnotation updated) {
    final idx = measurementAnnotations.indexWhere((a) => a.id == updated.id);
    if (idx < 0) return this;
    return copyWith(
        measurementAnnotations: [...measurementAnnotations]..[idx] = updated);
  }

  /// Установить фоновое изображение
  SceneState setBackgroundImage({
    required String path,
    double scale = 1.0,
    double offsetX = 0.0,
    double offsetY = 0.0,
    double opacity = 1.0,
  }) =>
      copyWith(
        backgroundImagePath: path,
        backgroundImageScale: scale,
        backgroundImageOffsetX: offsetX,
        backgroundImageOffsetY: offsetY,
        backgroundImageOpacity: opacity,
      );

  /// Удалить фоновое изображение
  SceneState removeBackgroundImage() => copyWith(clearBackgroundImage: true);

  // ── Методы для работы с этажами (Requirement 55.1–55.3) ──────────────────

  /// Добавить этаж
  SceneState addFloor(Floor floor) => copyWith(floors: [...floors, floor]);

  /// Удалить этаж по ID и снять выбор если он был активным
  SceneState removeFloor(String floorId) {
    final updated = floors.where((f) => f.id != floorId).toList();
    return copyWith(
      floors: updated,
      clearActiveFloorId: activeFloorId == floorId,
    );
  }

  /// Обновить этаж по ID
  SceneState updateFloor(Floor updated) {
    final idx = floors.indexWhere((f) => f.id == updated.id);
    if (idx < 0) return this;
    return copyWith(floors: [...floors]..[idx] = updated);
  }

  /// Установить активный этаж (null = все этажи)
  SceneState setActiveFloor(String? floorId) {
    if (floorId == null) return copyWith(clearActiveFloorId: true);
    return copyWith(activeFloorId: floorId);
  }

  // ── Вспомогательные методы фильтрации по этажу (Requirement 55.4) ────────

  /// Возвращает стены, видимые на активном этаже.
  ///
  /// Объекты без [floorId] видны на всех этажах.
  List<Wall> visibleWalls() {
    if (activeFloorId == null) return walls;
    return walls
        .where((w) => w.floorId == null || w.floorId == activeFloorId)
        .toList();
  }

  /// Возвращает флаги, видимые на активном этаже.
  List<Flag> visibleFlags() {
    if (activeFloorId == null) return flags;
    return flags
        .where((f) => f.floorId == null || f.floorId == activeFloorId)
        .toList();
  }

  /// Возвращает приборы, видимые на активном этаже.
  List<Fixture> visibleFixtures() {
    if (activeFloorId == null) return fixtures;
    return fixtures
        .where((f) => f.floorId == null || f.floorId == activeFloorId)
        .toList();
  }

  /// Возвращает актёров, видимых на активном этаже.
  List<Actor> visibleActors() {
    if (activeFloorId == null) return actors;
    return actors
        .where((a) => a.floorId == null || a.floorId == activeFloorId)
        .toList();
  }

  /// Возвращает камеры, видимые на активном этаже.
  List<Camera> visibleCameras() {
    if (activeFloorId == null) return cameras;
    return cameras
        .where((c) => c.floorId == null || c.floorId == activeFloorId)
        .toList();
  }

  /// Общее количество объектов в сцене
  int get totalObjects =>
      walls.length +
      openings.length +
      actors.length +
      cameras.length +
      fixtures.length +
      stands.length +
      furniture.length +
      flags.length +
      measurementAnnotations.length +
      notes.length;

  /// Проверить, пуста ли сцена
  bool get isEmpty => totalObjects == 0 && backgroundImagePath == null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SceneState &&
          runtimeType == other.runtimeType &&
          listEquals(walls, other.walls) &&
          listEquals(openings, other.openings) &&
          listEquals(actors, other.actors) &&
          listEquals(cameras, other.cameras) &&
          listEquals(fixtures, other.fixtures) &&
          listEquals(stands, other.stands) &&
          listEquals(furniture, other.furniture) &&
          listEquals(flags, other.flags) &&
          listEquals(measurementAnnotations, other.measurementAnnotations) &&
          listEquals(notes, other.notes) &&
          backgroundImagePath == other.backgroundImagePath &&
          backgroundImageScale == other.backgroundImageScale &&
          backgroundImageOffsetX == other.backgroundImageOffsetX &&
          backgroundImageOffsetY == other.backgroundImageOffsetY &&
          backgroundImageOpacity == other.backgroundImageOpacity &&
          listEquals(floors, other.floors) &&
          listEquals(actorPaths, other.actorPaths) &&
          listEquals(timelineMarkers, other.timelineMarkers) &&
          listEquals(replicas, other.replicas) &&
          replicaWordsPerSecond == other.replicaWordsPerSecond &&
          replicaBubblesEnabled == other.replicaBubblesEnabled &&
          listEquals(characters, other.characters) &&
          listEquals(bodyBlocks, other.bodyBlocks) &&
          locationType == other.locationType &&
          showGrid == other.showGrid &&
          snapStepM == other.snapStepM &&
          activeFloorId == other.activeFloorId;

  @override
  int get hashCode => Object.hash(
        Object.hash(
          Object.hashAll(walls),
          Object.hashAll(openings),
          Object.hashAll(actors),
          Object.hashAll(cameras),
          Object.hashAll(fixtures),
          Object.hashAll(stands),
          Object.hashAll(furniture),
          Object.hashAll(flags),
          Object.hashAll(measurementAnnotations),
          Object.hashAll(notes),
        ),
        Object.hash(
          backgroundImagePath,
          backgroundImageScale,
          backgroundImageOffsetX,
          backgroundImageOffsetY,
          backgroundImageOpacity,
          Object.hashAll(floors),
          Object.hashAll(actorPaths),
          Object.hashAll(timelineMarkers),
          Object.hashAll(replicas),
        ),
        Object.hash(
          replicaWordsPerSecond,
          replicaBubblesEnabled,
          Object.hashAll(characters),
        Object.hashAll(bodyBlocks),
          locationType,
          showGrid,
          snapStepM,
          activeFloorId,
        ),
      );

  @override
  String toString() => 'SceneState($totalObjects objects)';
}
