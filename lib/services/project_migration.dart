/// Миграция формата проекта .gpd: v1.1 → v2.0 (DESIGN.md, §6).
///
/// v1.1: `{version, savedAt, scene:{...SceneState}, projectStructure:
/// {scenes:[{shots:[{sceneState}]}]}, schedule, bundles?, versions?}`
/// v2.0: `{version, savedAt, project, locations:[{geometry, baseLighting}],
/// scriptScenes, miseScenes, shots:[{..., lightingOverride,
/// legacySceneState}], schedule, bundles, versions}`
///
/// Чистые функции над JSON-картами: их легко тестировать без UI.
/// Загрузчик (`ProjectDeserializer`) понимает обе версии; запись всегда
/// идёт в v2.0, перед первой перезаписью v1-файла создаётся бэкап
/// (`ensureV1Backup`).
library;

import 'dart:convert';
import 'dart:io';

import '../models/project/cards.dart';
import '../models/project/script_scene.dart';
import '../models/scene_state.dart';

/// Текущая версия формата проекта.
const String projectVersionV2 = '2.0';

/// Id единственной локации, которую умеет v1 (базовая сцена файла).
const String kMainLocationId = 'loc-main';

const _geometryKeys = [
  'walls',
  'openings',
  'floors',
  'furniture',
  'flags',
  'measurementAnnotations',
  'notes',
  'backgroundImagePath',
  'backgroundImageScale',
  'backgroundImageOffsetX',
  'backgroundImageOffsetY',
  'backgroundImageOpacity',
  'activeFloorId',
  'actorPaths',
  'timelineMarkers',
  'replicas',
  'replicaWordsPerSecond',
  'replicaBubblesEnabled',
  'characters',
  'bodyBlocks',
  'locationType',
  'showGrid',
  'snapStepM',
];

const _geometryListKeys = [
  'walls',
  'openings',
  'floors',
  'furniture',
  'flags',
  'measurementAnnotations',
  'notes',
  'actorPaths',
  'timelineMarkers',
  'replicas',
  'characters',
  'bodyBlocks',
];

/// Нормализовать блок карточек (Фаза B): `{characters,locations,props}` —
/// битые элементы пропускаются, отсутствующий блок — пустые списки.
Map<String, dynamic> _normalizeCards(dynamic raw) {
  final out = <String, dynamic>{
    'characters': <dynamic>[],
    'locations': <dynamic>[],
    'props': <dynamic>[],
  };
  if (raw is! Map) return out;
  final map = raw.cast<String, dynamic>();
  final chars = out['characters'] as List;
  for (final e in (map['characters'] as List? ?? const [])) {
    if (e is Map) {
      try {
        chars.add(CharacterCard.fromJson(e.cast<String, dynamic>()).toJson());
      } catch (_) {}
    }
  }
  final locs = out['locations'] as List;
  for (final e in (map['locations'] as List? ?? const [])) {
    if (e is Map) {
      try {
        locs.add(LocationCard.fromJson(e.cast<String, dynamic>()).toJson());
      } catch (_) {}
    }
  }
  final props = out['props'] as List;
  for (final e in (map['props'] as List? ?? const [])) {
    if (e is Map) {
      try {
        props.add(PropCard.fromJson(e.cast<String, dynamic>()).toJson());
      } catch (_) {}
    }
  }
  return out;
}

List<Map<String, dynamic>> _asMapList(dynamic value) =>
    (value as List<dynamic>? ?? [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();

bool _deepEquals(dynamic a, dynamic b) => jsonEncode(a) == jsonEncode(b);

dynamic _deepCopy(dynamic value) => jsonDecode(jsonEncode(value));

/// Крупность кадра из `ShotType.name` v1.
String scaleFromShotType(dynamic type) {
  switch (type as String?) {
    case 'wide':
    case 'establishing':
      return 'общий';
    case 'medium':
    case 'cutaway':
      return 'средний';
    case 'closeUp':
      return 'крупный';
    case 'insert':
      return 'деталь';
    default:
      return 'средний';
  }
}

/// Обратное соответствие: крупность v2 → `ShotType.name` v1.
String shotTypeFromScale(dynamic scale) {
  switch (scale as String?) {
    case 'общий':
      return 'wide';
    case 'крупный':
      return 'closeUp';
    case 'деталь':
      return 'insert';
    case 'средний':
    default:
      return 'medium';
  }
}

/// Разница между базовой схемой света и схемой кадра (по id приборов).
Map<String, dynamic> diffFixtures(
  List<Map<String, dynamic>> base,
  List<Map<String, dynamic>> shot,
) {
  final baseById = {for (final f in base) f['id'] as String: f};
  final shotIds = <String>{};
  final added = <Map<String, dynamic>>[];
  final changed = <Map<String, dynamic>>[];

  for (final f in shot) {
    final id = f['id'] as String;
    shotIds.add(id);
    final b = baseById[id];
    if (b == null) {
      added.add(_deepCopy(f) as Map<String, dynamic>);
      continue;
    }
    final fields = <String, dynamic>{};
    final keys = {...b.keys, ...f.keys};
    for (final k in keys) {
      if (!_deepEquals(b[k], f[k])) fields[k] = _deepCopy(f[k]);
    }
    if (fields.isNotEmpty) changed.add({'id': id, 'fields': fields});
  }

  final removedIds =
      baseById.keys.where((id) => !shotIds.contains(id)).toList();
  return {'added': added, 'changed': changed, 'removedIds': removedIds};
}

/// Эффективная схема кадра: база минус удалённые, с патчами и добавлениями.
List<Map<String, dynamic>> applyLightingOverride(
  List<Map<String, dynamic>> base,
  Map<String, dynamic> override,
) {
  final removed = (override['removedIds'] as List<dynamic>? ?? [])
      .map((e) => e as String)
      .toSet();
  final result = <Map<String, dynamic>>[
    for (final f in base)
      if (!removed.contains(f['id']))
        _deepCopy(f) as Map<String, dynamic>,
  ];
  for (final c in _asMapList(override['changed'])) {
    final idx = result.indexWhere((f) => f['id'] == c['id']);
    if (idx < 0) continue;
    final fields = (c['fields'] as Map).cast<String, dynamic>();
    result[idx] = {...result[idx], ...fields};
  }
  for (final a in _asMapList(override['added'])) {
    result.add(_deepCopy(a) as Map<String, dynamic>);
  }
  return result;
}

/// Собрать v2-конверт из компонентов v1-представления.
/// [sceneJson] — `SceneState.toJson()`, [structureJson] — как в v1
/// (`{scenes:[{id,name,description,shots:[...]}], currentSceneId, ...}`).
Map<String, dynamic> buildV2({
  required Map<String, dynamic> sceneJson,
  Map<String, dynamic>? structureJson,
  Map<String, dynamic>? schedule,
  List<dynamic>? bundles,
  List<dynamic>? versions,
  String? savedAt,
  bool cameraPointsAreLocal = false,
}) {
  final geometry = <String, dynamic>{};
  for (final k in _geometryKeys) {
    if (sceneJson.containsKey(k)) geometry[k] = sceneJson[k];
  }
  for (final k in _geometryListKeys) {
    geometry.putIfAbsent(k, () => <dynamic>[]);
  }

  // Фаза 4: явная база из структуры приложения имеет приоритет;
  // без неё — прежнее поведение (база = приборы живой сцены).
  final baseLightingSrc = structureJson?['baseLighting'] is Map
      ? (structureJson!['baseLighting'] as Map).cast<String, dynamic>()
      : null;
  final baseFixtures = baseLightingSrc != null
      ? _asMapList(baseLightingSrc['fixtures'])
      : _asMapList(sceneJson['fixtures']);
  final baseLighting = {
    'fixtures': baseFixtures,
    'stands': baseLightingSrc != null
        ? (baseLightingSrc['stands'] ?? [])
        : (sceneJson['stands'] ?? []),
  };

  final v1Scenes = _asMapList(structureJson?['scenes']);
  final scriptScenes = <Map<String, dynamic>>[];
  final miseScenes = <Map<String, dynamic>>[];
  final shots = <Map<String, dynamic>>[];

  // Фаза 2: явные scriptScenes из структуры приложения (с блоками) имеют
  // приоритет; без них — прежний вывод из сцен (пустые блоки).
  final explicitScript = _asMapList(structureJson?['scriptScenes']);
  for (final s in explicitScript) {
    try {
      scriptScenes.add(ScriptScene.fromJson(s).toJson());
    } catch (_) {
      // Битый элемент пропускаем; сцены ниже всё равно создадут fallback.
    }
  }

  void addShot(Map<String, dynamic> shot, String scriptSceneId) {
    final snap = (shot['sceneState'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    final snapFixtures = _asMapList(snap['fixtures']);
    final cameras = _asMapList(snap['cameras']);
    final miseStart = (shot['miseStart'] as num? ?? 0).toDouble();
    // R1: ключи камеры — локальные (t_local = t_global − start). Старые v1-точки
    // глобальные: пересчитываем при миграции; нативные (сохранение) уже локальны.
    final rawPoints = _asMapList(shot['cameraPoints']);
    final localPoints = cameraPointsAreLocal
        ? rawPoints
        : [
            for (final p in rawPoints)
              {
                ...p,
                'time': (((p['time'] as num?) ?? 0).toDouble() - miseStart)
                    .clamp(0.0, 3600.0),
              },
          ];
    shots.add({
      'id': shot['id'],
      'number': shot['number'],
      'description': shot['description'] ?? '',
      'durationSeconds': shot['durationSeconds'] ?? 5.0,
      'scale': scaleFromShotType(shot['type']),
      'scriptSceneId': scriptSceneId,
      'camera': cameras.isEmpty ? null : cameras.first,
      'lightingOverride': (baseLightingSrc != null &&
              shot['lightingOverride'] is Map &&
              (shot['lightingOverride'] as Map).isNotEmpty)
          ? shot['lightingOverride']
          : diffFixtures(baseFixtures, snapFixtures),
      'legacySceneState': snap,
      'animation': shot['animation'],
      'miseStart': shot['miseStart'] ?? 0,
      'format': shot['format'] ?? '16:9',
      'cameraPoints': localPoints,
      'lightKeys': shot['lightKeys'] ?? <dynamic>[],
      'support': shot['support'] ?? 'handheld',
      'sliderLength': shot['sliderLength'] ?? 3,
      'craneMaxHeight': shot['craneMaxHeight'] ?? 8,
      'linkedBlockIds': shot['linkedBlockIds'] ?? <dynamic>[],
    });
  }

  if (v1Scenes.isEmpty && explicitScript.isEmpty) {
    scriptScenes.add({
      'id': 'scene-main',
      'heading': 'Сцена 1',
      'description': '',
      'locationId': kMainLocationId,
      'order': 0,
      'blocks': <dynamic>[],
    });
    miseScenes.add({
      'id': 'mise-scene-main',
      'scriptSceneId': 'scene-main',
      'actors': sceneJson['actors'] ?? [],
      'paths': <dynamic>[],
    });
  } else {
    for (var i = 0; i < v1Scenes.length; i++) {
      final s = v1Scenes[i];
      final id = s['id'] as String? ?? 'scene-$i';
      if (explicitScript.isEmpty) {
        scriptScenes.add({
          'id': id,
          'heading': s['name'] ?? 'Сцена ${i + 1}',
          'description': s['description'] ?? '',
          'locationId': kMainLocationId,
          'order': i,
          'durationSeconds': s['durationSeconds'] ?? 60,
          'fps': s['fps'] ?? 24,
          'blocks': <dynamic>[],
        });
      }
      miseScenes.add({
        'id': 'mise-$id',
        'scriptSceneId': id,
        'actors': i == 0 ? (sceneJson['actors'] ?? []) : <dynamic>[],
        'paths': <dynamic>[],
      });
      for (final shot in _asMapList(s['shots'])) {
        addShot(shot, id);
      }
    }
  }

  // Явные scriptScenes без сцен структуры: актёры базовой сцены не теряем.
  if (miseScenes.isEmpty && scriptScenes.isNotEmpty) {
    final firstId = scriptScenes.first['id'];
    miseScenes.add({
      'id': 'mise-$firstId',
      'scriptSceneId': firstId,
      'actors': sceneJson['actors'] ?? [],
      'paths': <dynamic>[],
    });
  }

  return {
    'version': projectVersionV2,
    'savedAt': savedAt ?? DateTime.now().toIso8601String(),
    'project': {'id': 'proj-main', 'name': 'Проект'},
    'locations': [
      {
        'id': kMainLocationId,
        'name': 'Основная локация',
        'geometry': geometry,
        'baseLighting': baseLighting,
      },
    ],
    'scriptScenes': scriptScenes,
    'miseScenes': miseScenes,
    'shots': shots,
    'cards': _normalizeCards(structureJson?['cards']),
    if (schedule != null) 'schedule': schedule,
    if (bundles != null) 'bundles': bundles,
    if (versions != null) 'versions': versions,
  };
}

/// Мигрировать распарсенный v1.1-конверт в v2.0-конверт.
Map<String, dynamic> migrateV1ToV2(Map<String, dynamic> v1) {
  final bundles = v1['bundles'] as List<dynamic>?;
  // bundles в v1 — List<Map>; buildV2 принимает List<dynamic>.
  return buildV2(
    sceneJson: (v1['scene'] as Map).cast<String, dynamic>(),
    structureJson: (v1['projectStructure'] as Map?)?.cast<String, dynamic>(),
    schedule: (v1['schedule'] as Map?)?.cast<String, dynamic>(),
    bundles: bundles,
    versions: v1['versions'] as List<dynamic>?,
    savedAt: v1['savedAt'] as String?,
  );
}

Map<String, dynamic> _firstLocation(Map<String, dynamic> v2) {
  final locs = _asMapList(v2['locations']);
  return locs.isEmpty ? <String, dynamic>{} : locs.first;
}

Map<String, dynamic> _firstMise(Map<String, dynamic> v2) {
  final mises = _asMapList(v2['miseScenes']);
  return mises.isEmpty ? <String, dynamic>{} : mises.first;
}

/// Рабочая сцена из v2: геометрия локации + базовая схема + актёры
/// первой мизансцены + камера первого кадра (остальные камеры кадров
/// живут в shots[].camera и legacySceneState).
SceneState sceneFromV2(Map<String, dynamic> v2) {
  final loc = _firstLocation(v2);
  final geometry = (loc['geometry'] as Map?)?.cast<String, dynamic>() ??
      <String, dynamic>{};
  final base = (loc['baseLighting'] as Map?)?.cast<String, dynamic>() ??
      <String, dynamic>{};
  final shots = _asMapList(v2['shots']);
  final firstCamera = shots.isEmpty ? null : shots.first['camera'];

  final sceneJson = <String, dynamic>{
    ...geometry,
    'fixtures': base['fixtures'] ?? [],
    'stands': base['stands'] ?? [],
    'actors': _firstMise(v2)['actors'] ?? [],
    'cameras': firstCamera == null ? [] : [firstCamera],
  };
  return SceneState.fromJson(sceneJson);
}

/// Структура проекта (формат v1: scenes/shots) из v2-конверта —
/// обратное отображение для текущего внутреннего состояния приложения.
Map<String, dynamic> structureFromV2(Map<String, dynamic> v2) {
  final loc = _firstLocation(v2);
  final geometry = (loc['geometry'] as Map?)?.cast<String, dynamic>() ??
      <String, dynamic>{};
  final base = (loc['baseLighting'] as Map?)?.cast<String, dynamic>() ??
      <String, dynamic>{};
  final baseFixtures = _asMapList(base['fixtures']);
  final scriptScenes = _asMapList(v2['scriptScenes']);
  final shots = _asMapList(v2['shots']);

  Map<String, dynamic> reconstructedSceneJson(Map<String, dynamic> shot) {
    final override =
        (shot['lightingOverride'] as Map?)?.cast<String, dynamic>() ??
            <String, dynamic>{};
    final mise = _asMapList(v2['miseScenes'])
        .where((m) => m['scriptSceneId'] == shot['scriptSceneId'])
        .toList();
    return {
      ...geometry,
      'fixtures': applyLightingOverride(baseFixtures, override),
      'stands': base['stands'] ?? [],
      'actors': mise.isEmpty ? [] : (mise.first['actors'] ?? []),
      'cameras': shot['camera'] == null ? [] : [shot['camera']],
    };
  }

  final scenesJson = <Map<String, dynamic>>[];
  for (final s in scriptScenes) {
    final sceneShots = <Map<String, dynamic>>[];
    for (final shot in shots.where((sh) => sh['scriptSceneId'] == s['id'])) {
      final legacy =
          (shot['legacySceneState'] as Map?)?.cast<String, dynamic>();
      sceneShots.add({
        'id': shot['id'],
        'number': shot['number'],
        'description': shot['description'] ?? '',
        'durationSeconds': shot['durationSeconds'] ?? 5.0,
        'type': shotTypeFromScale(shot['scale']),
        'sceneState': legacy ?? reconstructedSceneJson(shot),
        'animation': shot['animation'] ?? <String, dynamic>{},
        'miseStart': shot['miseStart'] ?? 0,
        'format': shot['format'] ?? '16:9',
        'cameraPoints': shot['cameraPoints'] ?? <dynamic>[],
        'lightKeys': shot['lightKeys'] ?? <dynamic>[],
        'support': shot['support'] ?? 'handheld',
        'sliderLength': shot['sliderLength'] ?? 3,
        'craneMaxHeight': shot['craneMaxHeight'] ?? 8,
        'linkedBlockIds': shot['linkedBlockIds'] ?? <dynamic>[],
        'lightingOverride':
            (shot['lightingOverride'] as Map?)?.cast<String, dynamic>() ??
                <String, dynamic>{},
      });
    }
    scenesJson.add({
      'id': s['id'],
      'name': s['heading'] ?? 'Сцена',
      'description': s['description'] ?? '',
      'shots': sceneShots,
      'durationSeconds': s['durationSeconds'] ?? 60,
      'fps': s['fps'] ?? 24,
    });
  }

  // Фаза 2: блоки сценария пробрасываем в структуру (нормализация моделью).
  final normalizedScript = <Map<String, dynamic>>[];
  for (final s in scriptScenes) {
    try {
      normalizedScript.add(ScriptScene.fromJson(s).toJson());
    } catch (_) {
      // Битый элемент пропускаем; сцена в scenesJson строится выше отдельно.
    }
  }

  return {
    'scenes': scenesJson,
    'currentSceneId': scriptScenes.isEmpty ? null : scriptScenes.first['id'],
    'currentShotId': shots.isEmpty ? null : shots.first['id'],
    'scriptScenes': normalizedScript,
    'baseLighting': loc['baseLighting'] ??
        {'fixtures': <dynamic>[], 'stands': <dynamic>[]},
    'cards': _normalizeCards(v2['cards']),
  };
}

/// Перед перезаписью файла формата v1 создать его резервную копию рядом:
/// `<path>.v<version>.bak.<timestamp>`. Для файлов v2+ ничего не делает.
/// Ошибки пробрасываются — сохранение без бэкапа при сбое не выполняем.
Future<File?> ensureV1Backup(String filePath) async {
  final file = File(filePath);
  if (!await file.exists()) return null;
  final dynamic decoded;
  try {
    decoded = jsonDecode(await file.readAsString(encoding: utf8));
  } catch (_) {
    // Не проектный JSON — бэкап не нужен, атомарная запись защитит файл.
    return null;
  }
  if (decoded is! Map) return null;
  final version = decoded['version'] as String?;
  if (version == null || !version.startsWith('1.')) return null;

  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final ts = '${now.year}${two(now.month)}${two(now.day)}'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  final backup = File('$filePath.v$version.bak.$ts');
  await file.copy(backup.path);
  return backup;
}
