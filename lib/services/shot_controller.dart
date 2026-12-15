import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/point3d.dart';
import '../models/project/camera_point.dart';
import '../models/project/cards.dart';
import '../models/project/script_scene.dart';
import '../models/project/shot.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/stand.dart';
import '../models/scene_state.dart';
import 'animation_engine.dart';
import 'scene_controller.dart';
import 'script_assembly_service.dart';
import 'light_delta_service.dart';
import 'undo_manager.dart';

/// Состояние структуры проекта (сцены и шоты).
@immutable
class ProjectStructure {
  final List<SceneItem> scenes;
  final String? currentSceneId;
  final String? currentShotId;

  /// Сцены сценария (Фаза 2): id совпадает с SceneItem.id той же сцены.
  /// Входит в общий снапшот undo вместе со структурой.
  final List<ScriptScene> scriptScenes;

  /// Базовая схема света локации (Фаза 4, шаг 12; в файле — locations[0].
  /// baseLighting). Кадры хранят только дельту lightingOverride;
  /// эффективная схема кадра = merge(база, дельта).
  final List<Fixture> baseLightingFixtures;
  final List<Stand> baseLightingStands;

  /// Карточки персонажей/локаций/реквизита (Фаза B аниматика).
  final List<CharacterCard> characterCards;
  final List<LocationCard> locationCards;
  final List<PropCard> propCards;

  const ProjectStructure({
    this.scenes = const [],
    this.currentSceneId,
    this.currentShotId,
    this.scriptScenes = const [],
    this.baseLightingFixtures = const [],
    this.baseLightingStands = const [],
    this.characterCards = const [],
    this.locationCards = const [],
    this.propCards = const [],
  });

  ProjectStructure copyWith({
    List<SceneItem>? scenes,
    String? currentSceneId,
    String? currentShotId,
    bool clearCurrentShot = false,
    List<ScriptScene>? scriptScenes,
    List<Fixture>? baseLightingFixtures,
    List<Stand>? baseLightingStands,
    List<CharacterCard>? characterCards,
    List<LocationCard>? locationCards,
    List<PropCard>? propCards,
  }) =>
      ProjectStructure(
        scenes: scenes ?? this.scenes,
        currentSceneId: currentSceneId ?? this.currentSceneId,
        currentShotId:
            clearCurrentShot ? null : currentShotId ?? this.currentShotId,
        scriptScenes: scriptScenes ?? this.scriptScenes,
        baseLightingFixtures:
            baseLightingFixtures ?? this.baseLightingFixtures,
        baseLightingStands: baseLightingStands ?? this.baseLightingStands,
        characterCards: characterCards ?? this.characterCards,
        locationCards: locationCards ?? this.locationCards,
        propCards: propCards ?? this.propCards,
      );

  bool hasCard(String cardId) =>
      characterCards.any((c) => c.id == cardId) ||
      locationCards.any((c) => c.id == cardId) ||
      propCards.any((c) => c.id == cardId);

  ScriptScene? scriptSceneById(String? id) =>
      scriptScenes.where((s) => s.id == id).firstOrNull;

  /// Сценарий-сцена текущей сцены проекта (или null, если ещё не заведена).
  ScriptScene? get currentScriptScene => scriptSceneById(currentSceneId);

  SceneItem? get currentScene =>
      scenes.where((s) => s.id == currentSceneId).firstOrNull;

  Shot? get currentShot {
    final scene = currentScene;
    if (scene == null) return null;
    return scene.shots.where((s) => s.id == currentShotId).firstOrNull;
  }
}

/// Контроллер структуры проекта (сцены и шоты).
///
/// Реализует требования:
/// - 35.1–35.6: Создание, переключение, сохранение шотов
/// - 33.1–33.5: Навигация по сценам
class ShotController extends StateNotifier<ProjectStructure> {
  static const _uuid = Uuid();
  final Ref _ref;

  ShotController(this._ref) : super(const ProjectStructure()) {
    _initDefaultScene();
    // Общая локация (Шаг 5, замечание пользователя): правки геометрии живой
    // сцены (стены/проёмы/мебель/подложка/этажи) автоматически уезжают во все
    // кадры — удаление стены на «Локации» видно сразу в каждом кадре.
    _ref.listen<SceneState>(sceneControllerProvider, (prev, next) {
      if (prev == null || !_geometryDiffers(prev, next)) return;
      _syncGeometryToShots(next);
    });
  }

  static bool _geometryDiffers(SceneState a, SceneState b) =>
      !identical(a.walls, b.walls) ||
      !identical(a.openings, b.openings) ||
      !identical(a.furniture, b.furniture) ||
      !identical(a.floors, b.floors) ||
      !identical(a.timelineMarkers, b.timelineMarkers) ||
      !identical(a.replicas, b.replicas) ||
      a.replicaWordsPerSecond != b.replicaWordsPerSecond ||
      a.replicaBubblesEnabled != b.replicaBubblesEnabled ||
      !identical(a.characters, b.characters) ||
      !identical(a.bodyBlocks, b.bodyBlocks) ||
      a.locationType != b.locationType ||
      a.showGrid != b.showGrid ||
      a.snapStepM != b.snapStepM ||
      a.backgroundImagePath != b.backgroundImagePath ||
      a.backgroundImageScale != b.backgroundImageScale ||
      a.backgroundImageOffsetX != b.backgroundImageOffsetX ||
      a.backgroundImageOffsetY != b.backgroundImageOffsetY ||
      a.backgroundImageOpacity != b.backgroundImageOpacity;

  /// Размножить геометрию локации из живой сцены по всем кадрам.
  /// Камеры/приборы/актёры/стойки кадров не трогаются (это их собственные данные).
  /// Оптимизация: кадры, уже совпадающие с живой сценой по полям, пропускаем
  /// без копий; если не изменился ни один кадр — состояние не трогаем вовсе
  /// (иначе каждый тик драга стены пересобирал всё дерево и слал сцену в 3D).
  void _syncGeometryToShots(SceneState next) {
    if (state.scenes.isEmpty) return;
    var changed = false;
    Shot synced(Shot shot) {
      final s = shot.sceneState;
      if (identical(s.walls, next.walls) &&
          identical(s.openings, next.openings) &&
          identical(s.furniture, next.furniture) &&
          identical(s.floors, next.floors) &&
          identical(s.timelineMarkers, next.timelineMarkers) &&
          identical(s.replicas, next.replicas) &&
          s.replicaWordsPerSecond == next.replicaWordsPerSecond &&
          s.replicaBubblesEnabled == next.replicaBubblesEnabled &&
          identical(s.characters, next.characters) &&
          identical(s.bodyBlocks, next.bodyBlocks) &&
          s.locationType == next.locationType &&
          s.showGrid == next.showGrid &&
          s.snapStepM == next.snapStepM &&
          s.backgroundImagePath == next.backgroundImagePath &&
          s.backgroundImageScale == next.backgroundImageScale &&
          s.backgroundImageOffsetX == next.backgroundImageOffsetX &&
          s.backgroundImageOffsetY == next.backgroundImageOffsetY &&
          s.backgroundImageOpacity == next.backgroundImageOpacity) {
        return shot;
      }
      changed = true;
      return shot.copyWith(
        sceneState: s.copyWith(
          walls: next.walls,
          openings: next.openings,
          furniture: next.furniture,
          floors: next.floors,
          timelineMarkers: next.timelineMarkers,
          replicas: next.replicas,
          replicaWordsPerSecond: next.replicaWordsPerSecond,
          replicaBubblesEnabled: next.replicaBubblesEnabled,
          characters: next.characters,
          bodyBlocks: next.bodyBlocks,
          locationType: next.locationType,
          showGrid: next.showGrid,
          snapStepM: next.snapStepM,
          backgroundImagePath: next.backgroundImagePath,
          backgroundImageScale: next.backgroundImageScale,
          backgroundImageOffsetX: next.backgroundImageOffsetX,
          backgroundImageOffsetY: next.backgroundImageOffsetY,
          backgroundImageOpacity: next.backgroundImageOpacity,
        ),
      );
    }

    final scenes = [
      for (final scene in state.scenes)
        scene.copyWith(shots: [for (final shot in scene.shots) synced(shot)]),
    ];
    if (!changed) return;
    state = state.copyWith(scenes: scenes);
  }

  /// Записать единую историю перед кадровой операцией (Шаг 2b):
  /// сцена до изменения + текущая структура — в общий UndoManager.
  void _recordBefore() {
    _ref
        .read(undoManagerProvider.notifier)
        .recordAction(_ref.read(sceneControllerProvider));
  }

  /// Восстановить структуру из снапшота общей истории (вызывается UndoManager).
  void restoreStructure(ProjectStructure structure) {
    state = structure;
  }

  void _initDefaultScene() {
    final scene = SceneItem(
      id: _uuid.v4(),
      name: 'Сцена 1',
    );
    final live = _ref.read(sceneControllerProvider);
    state = state.copyWith(
      scenes: [scene],
      currentSceneId: scene.id,
      scriptScenes: _deriveScriptScenes([scene]),
      baseLightingFixtures: live.fixtures,
      baseLightingStands: live.stands,
    );
  }

  /// Сценарий-сцены из сцен проекта (для файлов без scriptScenes и новых сцен).
  static List<ScriptScene> _deriveScriptScenes(List<SceneItem> scenes) => [
        for (var i = 0; i < scenes.length; i++)
          ScriptScene(
            id: scenes[i].id,
            heading: scenes[i].name,
            description: scenes[i].description,
            locationId: scenes[i].locationId,
            order: i,
            durationSeconds: scenes[i].durationSeconds,
            fps: scenes[i].fps,
          ),
      ];

  // ── Сцены ─────────────────────────────────────────────────────────────────

  /// Добавить новую сцену (вместе с парной сценой сценария, тот же id).
  void addScene(String name) {
    final scene = SceneItem(id: _uuid.v4(), name: name);
    state = state.copyWith(
      scenes: [...state.scenes, scene],
      currentSceneId: scene.id,
      scriptScenes: [
        ...state.scriptScenes,
        ScriptScene(
          id: scene.id,
          heading: name,
          order: state.scenes.length,
        ),
      ],
    );
  }

  /// Переименовать сцену (и заголовок парной сцены сценария).
  void renameScene(String sceneId, String newName) {
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    final updated = state.scenes[idx].copyWith(name: newName);
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(
      scenes: list,
      scriptScenes: [
        for (final s in state.scriptScenes)
          s.id == sceneId ? s.copyWith(heading: newName) : s,
      ],
    );
  }

  /// Настройки сцены (R3): название, длительность, fps, локация, время суток, формат.
  void updateSceneSettings(
    String sceneId, {
    String? name,
    double? durationSeconds,
    int? fps,
    String? locationId,
    bool clearLocationId = false,
    String? timeOfDay,
    String? defaultFormat,
  }) {
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    _recordBefore();
    final updated = state.scenes[idx].copyWith(
      name: name,
      durationSeconds: durationSeconds,
      fps: fps,
      locationId: locationId,
      clearLocationId: clearLocationId,
      timeOfDay: timeOfDay,
      defaultFormat: defaultFormat,
    );
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(
      scenes: list,
      scriptScenes: [
        for (final s in state.scriptScenes)
          if (s.id == sceneId)
            s.copyWith(
              heading: name ?? s.heading,
              durationSeconds: durationSeconds ?? s.durationSeconds,
              fps: fps ?? s.fps,
              locationId: locationId,
              clearLocationId: clearLocationId,
            )
          else
            s,
      ],
    );
  }

  /// Удалить сцену (и парную сцену сценария).
  void removeScene(String sceneId) {
    final list = state.scenes.where((s) => s.id != sceneId).toList();
    state = state.copyWith(
      scenes: list,
      currentSceneId: list.isNotEmpty ? list.first.id : null,
      scriptScenes:
          state.scriptScenes.where((s) => s.id != sceneId).toList(),
    );
  }

  // ── Сценарий (Фаза 2): блоки сцен, все правки — через общую undo-историю ──

  void _updateScriptScene(String sceneId,
      ScriptScene Function(ScriptScene) transform, {bool record = true}) {
    final idx = state.scriptScenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    if (record) _recordBefore();
    final list = [...state.scriptScenes]
      ..[idx] = transform(state.scriptScenes[idx]);
    state = state.copyWith(scriptScenes: list);
  }

  /// Добавить блок в сцену сценария (в конец).
  void addScriptBlock(String sceneId, String kind,
      {String character = '', String text = ''}) {
    _updateScriptScene(sceneId, (s) {
      final order = s.blocks.isEmpty
          ? 0
          : s.blocks.map((b) => b.order).reduce((a, b) => a > b ? a : b) + 1;
      return s.copyWith(blocks: [
        ...s.blocks,
        ScriptBlock(
          id: _uuid.v4(),
          kind: kind,
          character: character,
          text: text,
          order: order,
        ),
      ]);
    });
  }

  /// Изменить блок. `record: false` — для живой правки текста в рамках
  /// одной фокус-сессии (первый вызов с record: true пишет точку undo).
  void updateScriptBlock(String sceneId, String blockId,
      {String? kind, String? character, String? text, bool record = true}) {
    _updateScriptScene(
      sceneId,
      (s) => s.copyWith(blocks: [
        for (final b in s.blocks)
          b.id == blockId
              ? b.copyWith(kind: kind, character: character, text: text)
              : b,
      ]),
      record: record,
    );
  }

  /// Удалить блок (порядок остальных перенумеровывается).
  void deleteScriptBlock(String sceneId, String blockId) {
    _updateScriptScene(
      sceneId,
      (s) => s
          .copyWith(blocks: s.blocks.where((b) => b.id != blockId).toList())
          .renumbered(),
    );
  }

  /// Переместить блок на соседнюю позицию (delta −1/+1).
  void moveScriptBlock(String sceneId, String blockId, int delta) {
    _updateScriptScene(sceneId, (s) {
      final sorted = s.sortedBlocks;
      final i = sorted.indexWhere((b) => b.id == blockId);
      final j = i + delta;
      if (i < 0 || j < 0 || j >= sorted.length) return s;
      final tmp = sorted[i];
      sorted[i] = sorted[j];
      sorted[j] = tmp;
      // Явная перенумеровка: renumbered() сортировал бы по старым order
      // и отменял свап.
      return s.copyWith(blocks: [
        for (var k = 0; k < sorted.length; k++) sorted[k].copyWith(order: k),
      ]);
    });
  }

  /// Заголовок сцены сценария (синхронизирует имя SceneItem, один шаг undo).
  void renameScriptSceneHeading(String sceneId, String heading,
      {bool record = true}) {
    final sIdx = state.scriptScenes.indexWhere((s) => s.id == sceneId);
    if (sIdx < 0) return;
    if (record) _recordBefore();
    final sceneIdx = state.scenes.indexWhere((s) => s.id == sceneId);
    state = state.copyWith(
      scriptScenes: [
        for (final s in state.scriptScenes)
          s.id == sceneId ? s.copyWith(heading: heading) : s,
      ],
      scenes: [
        for (var i = 0; i < state.scenes.length; i++)
          i == sceneIdx ? state.scenes[i].copyWith(name: heading) : state.scenes[i],
      ],
    );
  }

  /// Импорт сценария (Фаза 2, шаг 2.4): сцены добавляются в конец проекта
  /// парными SceneItem + ScriptScene (id защищены от коллизий), одним
  /// шагом undo, и открывается первая импортированная сцена. Вызывается
  /// только после предпросмотра и подтверждения пользователем.
  void importScriptScenes(List<ScriptScene> imported) {
    if (imported.isEmpty) return;
    _recordBefore();
    final existingIds = <String>{
      for (final s in state.scenes) s.id,
      for (final s in state.scriptScenes) s.id,
    };
    final newScenes = [...state.scenes];
    final newScript = [...state.scriptScenes];
    var order = newScript.length;
    String? firstImportedId;
    for (final s in imported) {
      var id = s.id;
      if (id.isEmpty || existingIds.contains(id)) id = _uuid.v4();
      existingIds.add(id);
      firstImportedId ??= id;
      newScenes.add(SceneItem(
        id: id,
        name: s.heading,
        description: s.description,
        locationId: s.locationId,
        durationSeconds: s.durationSeconds,
        fps: s.fps,
      ));
      newScript.add(s.copyWith(id: id, order: order++));
    }
    state = state.copyWith(scenes: newScenes, scriptScenes: newScript);
    if (firstImportedId != null) switchToScene(firstImportedId);
  }

  /// Применение плана сборки сцены из сценария (Фаза 2, шаг 2.6):
  /// сцена заменяется собранной, кадры дописываются в парную SceneItem —
  /// всё одним шагом общей undo-истории. План строится
  /// [planScriptAssembly] и показывается в предпросмотре до применения.
  void applyScriptAssembly(String scriptSceneId, ScriptAssemblyPlan plan) {
    if (plan.isEmpty) return;
    final idx = state.scenes.indexWhere((s) => s.id == scriptSceneId);
    if (idx < 0) return;
    // Фаза C аниматика: сборка заодно создаёт карточки-черновики персонажей
    // реплик (без дублей по имени), тем же шагом undo.
    final script = state.scriptSceneById(scriptSceneId);
    final existingCardNames = {
      for (final c in state.characterCards) c.name.trim().toUpperCase(),
    };
    final newCards = <CharacterCard>[];
    if (script != null) {
      for (final block in script.sortedBlocks) {
        if (block.kind != kScriptBlockDialogue) continue;
        final name = block.character.trim();
        if (name.isEmpty || !existingCardNames.add(name.toUpperCase())) {
          continue;
        }
        newCards.add(CharacterCard(
          id: _uuid.v4(),
          characterRecordId: plan.assembledScene.characters
              .where((ch) =>
                  ch.name.trim().toUpperCase() == name.toUpperCase())
              .firstOrNull
              ?.id,
          name: name,
        ));
      }
    }
    _recordBefore();
    _ref.read(sceneControllerProvider.notifier).setState(plan.assembledScene);
    final list = [...state.scenes];
    list[idx] = list[idx]
        .copyWith(shots: [...list[idx].shots, ...plan.newShots]);
    state = state.copyWith(
      scenes: list,
      characterCards: [...state.characterCards, ...newCards],
    );
  }

  // ── Свет кадра: база + дельта (Фаза 4, шаг 12) ───────────────────────────

  ({int sceneIdx, int shotIdx, Shot shot})? _locateShot(String shotId) {
    for (var si = 0; si < state.scenes.length; si++) {
      final shotIdx =
          state.scenes[si].shots.indexWhere((s) => s.id == shotId);
      if (shotIdx >= 0) {
        return (
          sceneIdx: si,
          shotIdx: shotIdx,
          shot: state.scenes[si].shots[shotIdx],
        );
      }
    }
    return null;
  }

  void _replaceShot(({int sceneIdx, int shotIdx, Shot shot}) loc, Shot updated) {
    final list = [...state.scenes];
    list[loc.sceneIdx] = list[loc.sceneIdx].updateShotAt(loc.shotIdx, updated);
    state = state.copyWith(scenes: list);
  }

  /// Сбросить дельту кадра: схема кадра становится базовой (один undo).
  void resetShotLightingToBase(String shotId) {
    final loc = _locateShot(shotId);
    if (loc == null) return;
    _recordBefore();
    final updated = loc.shot.copyWith(
      lightingOverride: const {},
      sceneState: loc.shot.sceneState.copyWith(
        fixtures: [...state.baseLightingFixtures],
        stands: [...state.baseLightingStands],
      ),
    );
    _replaceShot(loc, updated);
    if (state.currentShotId == shotId) {
      final live = _ref.read(sceneControllerProvider);
      _ref.read(sceneControllerProvider.notifier).setState(live.copyWith(
            fixtures: [...state.baseLightingFixtures],
            stands: [...state.baseLightingStands],
          ));
    }
  }

  /// Скопировать схему света из одного кадра в другой (дельта + снимок).
  void copyLightingToShot(String fromShotId, String toShotId) {
    if (fromShotId == toShotId) return;
    final from = _locateShot(fromShotId);
    final to = _locateShot(toShotId);
    if (from == null || to == null) return;
    final delta =
        computeLightDelta(state.baseLightingFixtures, from.shot.sceneState.fixtures);
    final effective = applyLightDelta(state.baseLightingFixtures, delta);
    _recordBefore();
    _replaceShot(
      to,
      to.shot.copyWith(
        lightingOverride: delta,
        sceneState: to.shot.sceneState.copyWith(
          fixtures: effective,
          stands: [...from.shot.sceneState.stands],
        ),
      ),
    );
    if (state.currentShotId == toShotId) {
      final live = _ref.read(sceneControllerProvider);
      _ref.read(sceneControllerProvider.notifier).setState(live.copyWith(
            fixtures: effective,
            stands: [...from.shot.sceneState.stands],
          ));
    }
  }

  /// Текущую схему кадра сделать базовой: дельты всех кадров пересчитываются
  /// от новой базы, снимки кадров не меняются (один undo).
  void setBaseLightingFromShot(String shotId) {
    final loc = _locateShot(shotId);
    if (loc == null) return;
    _recordBefore();
    final newBaseFixtures = [...loc.shot.sceneState.fixtures];
    final newBaseStands = [...loc.shot.sceneState.stands];
    state = state.copyWith(
      baseLightingFixtures: newBaseFixtures,
      baseLightingStands: newBaseStands,
      scenes: [
        for (final scene in state.scenes)
          scene.copyWith(shots: [
            for (final s in scene.shots)
              s.copyWith(
                lightingOverride: s.id == shotId
                    ? const {}
                    : computeLightDelta(newBaseFixtures, s.sceneState.fixtures),
              ),
          ]),
      ],
    );
  }

  // ── Карточки (Фаза B аниматика) ──────────────────────────────────────────

  /// Карточка персонажа из записи персонажа сцены; существующая возвращается как есть.
  String createCharacterCardFromRecord(String characterRecordId) {
    final existing = state.characterCards
        .where((c) => c.characterRecordId == characterRecordId)
        .firstOrNull;
    if (existing != null) return existing.id;
    final record = _ref
        .read(sceneControllerProvider)
        .characters
        .where((ch) => ch.id == characterRecordId)
        .firstOrNull;
    _recordBefore();
    final card = CharacterCard(
      id: _uuid.v4(),
      characterRecordId: characterRecordId,
      name: record?.name ?? '',
      age: record?.ageGroup ?? '',
      gender: record?.gender ?? '',
      build: record?.build ?? '',
    );
    state = state.copyWith(characterCards: [...state.characterCards, card]);
    return card.id;
  }

  /// Карточки-черновики по персонажам реплик сцены сценария (без дублей по имени).
  /// Возвращает число созданных; вся операция — один шаг undo.
  int createCharacterCardsFromScriptScene(String scriptSceneId) {
    final script = state.scriptSceneById(scriptSceneId);
    if (script == null) return 0;
    final scene = _ref.read(sceneControllerProvider);
    final existingNames = {
      for (final c in state.characterCards) c.name.trim().toUpperCase(),
    };
    final names = <String>[];
    for (final block in script.sortedBlocks) {
      if (block.kind != kScriptBlockDialogue) continue;
      final name = block.character.trim();
      if (name.isEmpty) continue;
      if (existingNames.contains(name.toUpperCase()) ||
          names.any((n) => n.toUpperCase() == name.toUpperCase())) {
        continue;
      }
      names.add(name);
    }
    if (names.isEmpty) return 0;
    _recordBefore();
    state = state.copyWith(characterCards: [
      ...state.characterCards,
      for (final name in names)
        CharacterCard(
          id: _uuid.v4(),
          characterRecordId: scene.characters
              .where((ch) =>
                  ch.name.trim().toUpperCase() == name.toUpperCase())
              .firstOrNull
              ?.id,
          name: name,
        ),
    ]);
    return names.length;
  }

  void updateCharacterCard(
      String id, CharacterCard Function(CharacterCard) transform) {
    final idx = state.characterCards.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _recordBefore();
    final list = [...state.characterCards]
      ..[idx] = transform(state.characterCards[idx]);
    state = state.copyWith(characterCards: list);
  }

  void deleteCharacterCard(String id) {
    if (!state.characterCards.any((c) => c.id == id)) return;
    _recordBefore();
    state = state.copyWith(
      characterCards: state.characterCards.where((c) => c.id != id).toList(),
      scenes: _stripCardFromShots(id),
    );
  }

  String createLocationCard({String name = ''}) {
    _recordBefore();
    final card = LocationCard(id: _uuid.v4(), name: name);
    state = state.copyWith(locationCards: [...state.locationCards, card]);
    return card.id;
  }

  void updateLocationCard(
      String id, LocationCard Function(LocationCard) transform) {
    final idx = state.locationCards.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _recordBefore();
    final list = [...state.locationCards]
      ..[idx] = transform(state.locationCards[idx]);
    state = state.copyWith(locationCards: list);
  }

  void deleteLocationCard(String id) {
    if (!state.locationCards.any((c) => c.id == id)) return;
    _recordBefore();
    state = state.copyWith(
      locationCards: state.locationCards.where((c) => c.id != id).toList(),
      scenes: _stripCardFromShots(id),
    );
  }

  String createPropCard({String name = ''}) {
    _recordBefore();
    final card = PropCard(id: _uuid.v4(), name: name);
    state = state.copyWith(propCards: [...state.propCards, card]);
    return card.id;
  }

  void updatePropCard(String id, PropCard Function(PropCard) transform) {
    final idx = state.propCards.indexWhere((c) => c.id == id);
    if (idx < 0) return;
    _recordBefore();
    final list = [...state.propCards]
      ..[idx] = transform(state.propCards[idx]);
    state = state.copyWith(propCards: list);
  }

  void deletePropCard(String id) {
    if (!state.propCards.any((c) => c.id == id)) return;
    _recordBefore();
    state = state.copyWith(
      propCards: state.propCards.where((c) => c.id != id).toList(),
      scenes: _stripCardFromShots(id),
    );
  }

  List<SceneItem> _stripCardFromShots(String cardId) => [
        for (final scene in state.scenes)
          scene.copyWith(shots: [
            for (final shot in scene.shots)
              shot.cardIds.contains(cardId)
                  ? shot.copyWith(
                      cardIds: shot.cardIds.where((c) => c != cardId).toList())
                  : shot,
          ]),
      ];

  /// Привязать карточку к кадру (без дублей).
  void attachCardToShot(String shotId, String cardId) {
    if (!state.hasCard(cardId)) return;
    final loc = _locateShot(shotId);
    if (loc == null || loc.shot.cardIds.contains(cardId)) return;
    _recordBefore();
    _replaceShot(
        loc, loc.shot.copyWith(cardIds: [...loc.shot.cardIds, cardId]));
  }

  void detachCardFromShot(String shotId, String cardId) {
    final loc = _locateShot(shotId);
    if (loc == null || !loc.shot.cardIds.contains(cardId)) return;
    _recordBefore();
    _replaceShot(
      loc,
      loc.shot.copyWith(
          cardIds: loc.shot.cardIds.where((c) => c != cardId).toList()),
    );
  }

  // ── Шоты ──────────────────────────────────────────────────────────────────

  /// Переключиться на сцену (Req 35.1).
  ///
  /// Делает сцену активной и загружает первый кадр если есть.
  void switchToScene(String sceneId) {
    if (state.currentSceneId == sceneId) return;
    _saveCurrentShot();
    state = state.copyWith(currentSceneId: sceneId, clearCurrentShot: true);
    // Если в новой сцене есть кадры — переключаемся на первый
    final scene = state.currentScene;
    if (scene != null && scene.shots.isNotEmpty) {
      switchToShot(scene.shots.first.id);
    }
  }

  /// Добавить шот в текущую сцену.
  void addShot({String? number, String? description}) {
    _recordBefore();
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;

    // Сохраняем текущее состояние сцены в новый шот
    final currentScene = _ref.read(sceneControllerProvider);
    final shotNumber =
        number ?? '${(state.currentScene?.shots.length ?? 0) + 1}';

    final shot = Shot(
      id: _uuid.v4(),
      number: shotNumber,
      description: description ?? '',
      sceneState: currentScene,
    );

    _updateCurrentScene((s) => s.addShot(shot));
    state = state.copyWith(currentShotId: shot.id);
  }

  /// Добавить шот с заданным состоянием сцены (Req 30.1, 31.4).
  ///
  /// Используется при применении локации к новому шоту.
  /// Сохраняет текущий шот перед добавлением нового.
  void addShotWithState(
    SceneState sceneState, {
    String? number,
    String? description,
  }) {
    _recordBefore();
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;

    // Сохраняем текущий шот
    _saveCurrentShot();

    final shotNumber =
        number ?? '${(state.currentScene?.shots.length ?? 0) + 1}';

    final shot = Shot(
      id: _uuid.v4(),
      number: shotNumber,
      description: description ?? '',
      sceneState: sceneState,
    );

    _updateCurrentScene((s) => s.addShot(shot));
    state = state.copyWith(currentShotId: shot.id);

    // Переключаемся на состояние нового шота
    _ref.read(sceneControllerProvider.notifier).setState(sceneState);
  }

  /// Переключиться на шот (Req 35.6).
  ///
  /// Сохраняет текущее состояние сцены в текущий шот,
  /// затем загружает состояние выбранного шота.
  void switchToShot(String shotId) {
    // Сохраняем текущий шот
    _saveCurrentShot();

    // Находим новый шот
    final scene = state.currentScene;
    if (scene == null) return;
    final shot = scene.shots.where((s) => s.id == shotId).firstOrNull;
    if (shot == null) return;

    // Записываем в историю undo
    final current = _ref.read(sceneControllerProvider);
    _ref.read(undoManagerProvider.notifier).recordAction(current);

    // Загружаем состояние шота
    _ref.read(sceneControllerProvider.notifier).setState(shot.sceneState);
    state = state.copyWith(currentShotId: shotId);
  }

  /// Сохранить текущее состояние сцены в текущий шот.
  void _saveCurrentShot() {
    final shotId = state.currentShotId;
    if (shotId == null) return;

    final scene = state.currentScene;
    if (scene == null) return;

    final shotIdx = scene.shots.indexWhere((s) => s.id == shotId);
    if (shotIdx < 0) return;

    final currentSceneState = _ref.read(sceneControllerProvider);
    // Also save current animation to the shot
    final currentAnimation = _ref.read(sceneAnimationProvider);
    // Фаза 4: дельта кадра пересчитывается от базовой схемы при сохранении.
    final updatedShot = scene.shots[shotIdx].copyWith(
        sceneState: currentSceneState,
        animation: currentAnimation,
        lightingOverride: computeLightDelta(
            state.baseLightingFixtures, currentSceneState.fixtures));

    _updateCurrentScene((s) => s.updateShotAt(shotIdx, updatedShot));
  }

  /// Удалить шот.
  void removeShot(String shotId) {
    _recordBefore();
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    _updateCurrentScene((s) => s.removeShotAt(idx));
    if (state.currentShotId == shotId) {
      state = state.copyWith(clearCurrentShot: true);
    }
  }

  /// Дублировать кадр после оригинала и выбрать копию (Шаг 2).
  void duplicateShot(String shotId) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    _recordBefore();
    final copy = scene.shots[idx].copyWith(id: _uuid.v4());
    final list = [...scene.shots]..insert(idx + 1, copy);
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: copy.id);
  }

  /// Создать кадр в точке [start] общего таймлайна (R4: «+ Кадр» ставит блок
  /// в ползунок, длина по умолчанию 3 с). Кадры сортируются по началу.
  String? addShotAtTime(double start, {double durationSeconds = 3}) {
    final scene = state.currentScene;
    if (scene == null) return null;
    _recordBefore();
    _saveCurrentShot();
    final currentScene = state.currentScene;
    if (currentScene == null) return null;
    var maxNumber = 0;
    for (final s in currentScene.shots) {
      final n = int.tryParse(s.number);
      if (n != null && n > maxNumber) maxNumber = n;
    }
    final from = state.currentShot;
    final live = _ref.read(sceneControllerProvider);
    final cam = from?.sceneState.cameras.firstOrNull ??
        live.cameras.firstOrNull ??
        Camera(
          id: 'shot-cam',
          name: 'Камера кадра',
          position: const Point3D(2.5, 3.5, 1.55),
          rotation: 180,
          focalLength: 35,
        );
    final clampedStart = start.clamp(0.0, 3600.0).toDouble();
    final shot = Shot(
      id: _uuid.v4(),
      number: '${maxNumber + 1}',
      durationSeconds: durationSeconds.clamp(0.5, 600).toDouble(),
      miseStart: clampedStart,
      format: from?.format ?? currentScene.defaultFormat,
      support: from?.support ?? shotSupportHandheld,
      sliderLength: from?.sliderLength ?? 3,
      craneMaxHeight: from?.craneMaxHeight ?? 8,
      type: from?.type ?? ShotType.medium,
      sceneState: live.copyWith(cameras: [cam]),
      cameraPoints: [
        CameraPoint(
          id: _uuid.v4(),
          time: 0,
          x: cam.position.x,
          y: cam.position.y,
          height: cam.position.z,
          yaw: cam.rotation,
          tilt: cam.tilt,
          focalLength: cam.focalLength,
        ),
      ],
    );
    final list = [...currentScene.shots, shot]
      ..sort((a, b) => a.miseStart.compareTo(b.miseStart));
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: shot.id);
    return shot.id;
  }

  /// Удалить несколько кадров одной записью истории (R2 мульти-выбор).
  void removeShots(List<String> shotIds) {
    if (shotIds.isEmpty) return;
    final scene = state.currentScene;
    if (scene == null || !scene.shots.any((s) => shotIds.contains(s.id))) {
      return;
    }
    _recordBefore();
    final remaining = [
      for (final s in scene.shots)
        if (!shotIds.contains(s.id)) s,
    ];
    _updateCurrentScene((s) => s.copyWith(shots: remaining));
    if (state.currentShotId != null &&
        shotIds.contains(state.currentShotId)) {
      if (remaining.isNotEmpty) {
        state = state.copyWith(currentShotId: remaining.first.id);
        _ref
            .read(sceneControllerProvider.notifier)
            .setState(remaining.first.sceneState);
      } else {
        state = state.copyWith(clearCurrentShot: true);
      }
    }
  }

  /// Дублировать несколько кадров одной записью истории (R2, вставка буфера).
  void duplicateShots(List<String> shotIds) {
    if (shotIds.isEmpty) return;
    final scene = state.currentScene;
    if (scene == null) return;
    final sources = [
      for (final id in shotIds)
        ...scene.shots.where((s) => s.id == id),
    ];
    if (sources.isEmpty) return;
    _recordBefore();
    final list = [...scene.shots];
    for (final src in sources) {
      final idx = list.indexWhere((s) => s.id == src.id);
      if (idx < 0) continue;
      list.insert(idx + 1, src.copyWith(id: _uuid.v4()));
    }
    _updateCurrentScene((s) => s.copyWith(shots: list));
  }

  /// Переместить кадр на одну позицию (delta −1/+1) в ленте (Шаг 2).
  void moveShot(String shotId, int delta) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    final target = idx + delta;
    if (idx < 0 || target < 0 || target >= scene.shots.length) return;
    _recordBefore();
    final list = [...scene.shots];
    final item = list.removeAt(idx);
    list.insert(target, item);
    _updateCurrentScene((s) => s.copyWith(shots: list));
  }

  /// Обновить метаданные кадра (номер, описание, крупность, тайминг, формат).
  /// [record] = false — живой жест (drag): запись уже сделана первым вызовом.
  void updateShot(String shotId, Shot Function(Shot) transform,
      {bool record = true}) {
    final scene = state.currentScene;
    if (scene == null) return;
    final idx = scene.shots.indexWhere((s) => s.id == shotId);
    if (idx < 0) return;
    if (record) _recordBefore();
    _updateCurrentScene((s) => s.updateShotAt(idx, transform(s.shots[idx])));
  }

  /// Создать следующий кадр после [fromShotId] (Enter в полёте, Шаг 4):
  /// пустой кадр длительностью 3 с, его камера — [camera], первая точка
  /// камеры — в момент 0 на этой позе. Камера остаётся на месте (новый кадр
  /// становится текущим без смены живой сцены).
  String? createNextShot(String fromShotId, Camera camera) {
    final scene = state.currentScene;
    if (scene == null) return null;
    final idx = scene.shots.indexWhere((s) => s.id == fromShotId);
    if (idx < 0) return null;
    final from = scene.shots[idx];
    _recordBefore();
    var maxNumber = 0;
    for (final s in scene.shots) {
      final n = int.tryParse(s.number);
      if (n != null && n > maxNumber) maxNumber = n;
    }
    final shot = Shot(
      id: _uuid.v4(),
      number: '${maxNumber + 1}',
      description: '',
      durationSeconds: 3,
      type: from.type,
      miseStart: from.miseStart + from.durationSeconds,
      format: from.format,
      support: from.support,
      sliderLength: from.sliderLength,
      craneMaxHeight: from.craneMaxHeight,
      sceneState: _ref.read(sceneControllerProvider).copyWith(cameras: [camera]),
      cameraPoints: [
        CameraPoint(
          id: _uuid.v4(),
          time: 0,
          x: camera.position.x,
          y: camera.position.y,
          height: camera.position.z,
          yaw: camera.rotation,
          tilt: camera.tilt,
          focalLength: camera.focalLength,
        ),
      ],
    );
    final list = [...scene.shots]..insert(idx + 1, shot);
    _updateCurrentScene((s) => s.copyWith(shots: list));
    state = state.copyWith(currentShotId: shot.id);
    return shot.id;
  }

  bool _focalGesture = false;
  int _focalToken = 0;

  /// Живая правка фокусного расстояния камеры текущего кадра (Z/X в полёте):
  /// серия быстрых изменений пишется в общую историю один раз за жест.
  void applyFocalLive(double focalMm) {
    final shot = state.currentShot;
    if (shot == null) return;
    final cam = shot.sceneState.cameras.firstOrNull;
    if (cam == null) return;
    if (!_focalGesture) {
      _recordBefore();
      _focalGesture = true;
    }
    final token = ++_focalToken;
    _updateCurrentScene((s) => s.updateShotAt(
          s.shots.indexWhere((e) => e.id == shot.id),
          shot.copyWith(
            sceneState: shot.sceneState.copyWith(cameras: [
              for (final c in shot.sceneState.cameras)
                c.id == cam.id ? c.copyWith(focalLength: focalMm) : c,
            ]),
          ),
        ));
    Future.delayed(const Duration(milliseconds: 800), () {
      if (token == _focalToken) _focalGesture = false;
    });
  }

  /// Загрузить структуру проекта из JSON (Req 12.4).  ///
  /// Ожидает формат: {'scenes': [...], 'currentSceneId': '...', 'currentShotId': '...'}.
  void loadFromJson(Map<String, dynamic> json) {
    _ref.read(undoManagerProvider.notifier).clear();
    try {
      final scenesJson = json['scenes'] as List<dynamic>? ?? [];
      final scenes = scenesJson
          .map((e) => SceneItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final currentSceneId = json['currentSceneId'] as String?;
      final currentShotId = json['currentShotId'] as String?;

      // Сценарий (Фаза 2): явный список из файла или вывод из сцен —
      // старые файлы без scriptScenes получают пустые блоки, id совпадают.
      var scriptScenes = <ScriptScene>[];
      final rawScript = json['scriptScenes'];
      if (rawScript is List) {
        for (final entry in rawScript) {
          if (entry is Map) {
            try {
              scriptScenes
                  .add(ScriptScene.fromJson(entry.cast<String, dynamic>()));
            } catch (_) {
              // Битый элемент пропускаем, сцены не теряем.
            }
          }
        }
      }
      if (scriptScenes.isEmpty) scriptScenes = _deriveScriptScenes(scenes);

      // Базовая схема света (Фаза 4): явная из файла; в старых файлах без
      // ключа базой становится живая сцена (как в миграции v1).
      var baseFixtures = <Fixture>[];
      var baseStands = <Stand>[];
      final rawBase = json['baseLighting'];
      if (rawBase is Map) {
        final baseMap = rawBase.cast<String, dynamic>();
        for (final e in (baseMap['fixtures'] as List? ?? const [])) {
          if (e is Map) {
            try {
              baseFixtures.add(Fixture.fromJson(e.cast<String, dynamic>()));
            } catch (_) {}
          }
        }
        for (final e in (baseMap['stands'] as List? ?? const [])) {
          if (e is Map) {
            try {
              baseStands.add(Stand.fromJson(e.cast<String, dynamic>()));
            } catch (_) {}
          }
        }
      } else {
        final live = _ref.read(sceneControllerProvider);
        baseFixtures = live.fixtures;
        baseStands = live.stands;
      }

      // Карточки (Фаза B): терпимый разбор, битые элементы пропускаются.
      var charCards = <CharacterCard>[];
      var locCards = <LocationCard>[];
      var propCards = <PropCard>[];
      final rawCards = json['cards'];
      if (rawCards is Map) {
        final cardsMap = rawCards.cast<String, dynamic>();
        for (final e in (cardsMap['characters'] as List? ?? const [])) {
          if (e is Map) {
            try {
              charCards.add(CharacterCard.fromJson(e.cast<String, dynamic>()));
            } catch (_) {}
          }
        }
        for (final e in (cardsMap['locations'] as List? ?? const [])) {
          if (e is Map) {
            try {
              locCards.add(LocationCard.fromJson(e.cast<String, dynamic>()));
            } catch (_) {}
          }
        }
        for (final e in (cardsMap['props'] as List? ?? const [])) {
          if (e is Map) {
            try {
              propCards.add(PropCard.fromJson(e.cast<String, dynamic>()));
            } catch (_) {}
          }
        }
      }

      state = ProjectStructure(
        scenes: scenes,
        currentSceneId:
            currentSceneId ?? (scenes.isNotEmpty ? scenes.first.id : null),
        currentShotId: currentShotId,
        scriptScenes: scriptScenes,
        baseLightingFixtures: baseFixtures,
        baseLightingStands: baseStands,
        characterCards: charCards,
        locationCards: locCards,
        propCards: propCards,
      );
      _syncGeometryToShots(_ref.read(sceneControllerProvider));
    } catch (_) {
      // If loading fails, reset to default
      reset();
    }
  }

  /// Сбросить структуру проекта к начальному состоянию (Req 12.4).
  void reset() {
    _ref.read(undoManagerProvider.notifier).clear();
    state = const ProjectStructure();
    _initDefaultScene();
  }

  void _updateCurrentScene(SceneItem Function(SceneItem) transform) {
    final sceneId = state.currentSceneId;
    if (sceneId == null) return;
    final idx = state.scenes.indexWhere((s) => s.id == sceneId);
    if (idx < 0) return;
    final updated = transform(state.scenes[idx]);
    final list = [...state.scenes]..[idx] = updated;
    state = state.copyWith(scenes: list);
  }
}

/// Провайдер контроллера структуры проекта.
final shotControllerProvider =
    StateNotifierProvider<ShotController, ProjectStructure>(
  (ref) => ShotController(ref),
);
