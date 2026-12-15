/// Каталог моделей пака (Фаза 3, PROMPT_RIG_BUILDER): манифесты
/// `assets/catalog/<stem>.json` из SPECS пака + GLB в assets/web3d/models/catalog.
/// Неизвестные характеристики — null (не выдумываем); битые манифесты пропускаются.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/geometry/dimensions.dart';
import '../models/geometry/point.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/actor.dart';
import '../models/scene_objects/camera.dart';
import '../models/scene_objects/fixture.dart';
import '../models/scene_objects/furniture.dart';
import '../models/scene_objects/photometric_data.dart';
import '../models/scene_objects/stand.dart';
import 'scene_controller.dart';
import 'setup_templates.dart' show nextSetupPosition;
import 'undo_manager.dart';

double? _asDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) {
    final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(v.replaceAll(',', '.'));
    return m == null ? null : double.tryParse(m.group(0)!);
  }
  return null;
}

int? _asInt(Object? v) {
  final d = _asDouble(v);
  return d?.round();
}

/// Определение параметра рига из манифеста (rig.json: props).
class RigPropDef {
  final double min;
  final double max;
  final double def;

  const RigPropDef({required this.min, required this.max, required this.def});
}

/// Кость/узел рига из манифеста: prop → вращение частей вокруг оси.
class CatalogRigBone {
  final String name;
  final String prop;
  final int sign;
  final String rotLocal;
  final List<String> parts;

  const CatalogRigBone({
    required this.name,
    required this.prop,
    required this.sign,
    required this.rotLocal,
    required this.parts,
  });
}

/// Запись каталога пака: стойка, прибор или модификатор со спецификациями.
class CatalogEntry {
  final String stem;

  /// Пак-источник: film (дефолт для старых манифестов) | furniture | city | epoch.
  final String pack;
  final String name;
  final String category; // stands | fixtures | modifiers | furniture | architecture | city | decor | actors | rig_parts | wardrobe | misc
  final String? type;
  final String? manufacturer;
  final String? model;
  final double? powerW;
  final double? lumens;
  final int? cctK;
  final String? cri;
  final double? beamAngleDeg;
  final List<double>? sizeMm;
  final double? weightKg;
  final double? minHeightMm;
  final double? maxHeightMm;
  final double? loadKg;
  final String? mount;
  final String glb;
  final String? preview;

  /// Параметры рига (rig.json props) и кости с частями; пусто — статика.
  final Map<String, RigPropDef> rigProps;
  final List<CatalogRigBone> rigBones;

  const CatalogEntry({
    required this.stem,
    this.pack = 'film',
    required this.name,
    required this.category,
    this.type,
    this.manufacturer,
    this.model,
    this.powerW,
    this.lumens,
    this.cctK,
    this.cri,
    this.beamAngleDeg,
    this.sizeMm,
    this.weightKg,
    this.minHeightMm,
    this.maxHeightMm,
    this.loadKg,
    this.mount,
    required this.glb,
    this.preview,
    this.rigProps = const {},
    this.rigBones = const [],
  });

  /// Идентификатор для catalogStem на объектах сцены: у Film-пака — голый stem
  /// (совместимость с уже поставленными приборами), у остальных — pack:stem.
  String get id => pack == 'film' ? stem : '$pack:$stem';

  String get displayName {
    final maker = manufacturer?.trim() ?? '';
    final mdl = model?.trim() ?? '';
    if (maker.isNotEmpty && mdl.isNotEmpty) return '$maker $mdl';
    if (mdl.isNotEmpty) return mdl;
    return name;
  }

  factory CatalogEntry.fromJson(Map<String, dynamic> json) => CatalogEntry(
        stem: json['stem']?.toString() ?? '',
        pack: json['pack']?.toString() ?? 'film',
        name: json['name']?.toString() ?? '',
        category: json['category']?.toString() ?? '',
        type: json['type']?.toString(),
        manufacturer: json['manufacturer']?.toString(),
        model: json['model']?.toString(),
        powerW: _asDouble(json['powerW']),
        lumens: _asDouble(json['lumens']),
        cctK: _asInt(json['cctK']),
        cri: json['cri']?.toString(),
        beamAngleDeg: _asDouble(json['beamAngleDeg']),
        sizeMm: (json['sizeMm'] as List?)
            ?.map((e) => _asDouble(e) ?? 0)
            .toList(),
        weightKg: _asDouble(json['weightKg']),
        minHeightMm: _asDouble(json['minHeightMm']),
        maxHeightMm: _asDouble(json['maxHeightMm']),
        loadKg: _asDouble(json['loadKg']),
        mount: json['mount']?.toString(),
        glb: json['glb']?.toString() ?? '',
        preview: json['preview']?.toString(),
        rigProps: _parseRigProps(json['rigProps']),
        rigBones: _parseRigBones(json['rigBones']),
      );
}

Map<String, RigPropDef> _parseRigProps(Object? value) {
  if (value is! Map) return const {};
  final result = <String, RigPropDef>{};
  value.forEach((k, v) {
    if (v is Map) {
      final m = v.cast<String, dynamic>();
      result[k.toString()] = RigPropDef(
        min: _asDouble(m['min']) ?? 0,
        max: _asDouble(m['max']) ?? 0,
        def: _asDouble(m['default']) ?? 0,
      );
    }
  });
  return result;
}

List<CatalogRigBone> _parseRigBones(Object? value) {
  if (value is! List) return const [];
  final result = <CatalogRigBone>[];
  for (final e in value) {
    if (e is! Map) continue;
    final m = e.cast<String, dynamic>();
    result.add(CatalogRigBone(
      name: m['name']?.toString() ?? '',
      prop: m['prop']?.toString() ?? '',
      sign: _asInt(m['sign']) ?? 1,
      rotLocal: m['rot_local']?.toString() ?? 'X',
      parts: ((m['parts'] as List?) ?? const [])
          .whereType<String>()
          .toList(),
    ));
  }
  return result;
}

const _standTypesByStemPrefix = {
  '01': 'tripod',
  '02': 'c-stand',
  '12': 'combo',
  '13': 'lowboy',
  '14': 'baby',
  '15': 'mini',
  '16': 'crank',
  '17': 'boom',
  '18': 'rolling',
  '19': 'turtle',
  '20': 'ceiling',
};

/// Постановка записи каталога на сцену по категории (единая точка для панели
/// каталога и автоматизации): стойки→Stand, приборы→Fixture с фотометрией
/// манифеста, актёры→Actor, камеры→Camera, остальное→Furniture с габаритами
/// из манифеста. Один шаг undo. Возвращает id созданного объекта.
String placeCatalogEntry(
  ProviderContainer ref,
  CatalogEntry entry, {
  Point? at,
}) {
  final scene = ref.read(sceneControllerProvider);
  final autoPos = nextSetupPosition(scene);
  final pos = at ?? Point(autoPos.x, autoPos.y);
  ref.read(undoManagerProvider.notifier).recordAction(scene);
  final notifier = ref.read(sceneControllerProvider.notifier);
  const uuid = Uuid();

  switch (entry.category) {
    case 'stands':
      final prefix = entry.stem.length >= 2 ? entry.stem.substring(0, 2) : '';
      final minH = (entry.minHeightMm ?? 800) / 1000;
      final maxH = (entry.maxHeightMm ?? 3000) / 1000;
      final sizeZ = entry.sizeMm != null && entry.sizeMm!.length > 2
          ? entry.sizeMm![2]
          : 2000.0;
      final stand = Stand(
        id: uuid.v4(),
        type: _standTypesByStemPrefix[prefix] ?? 'combo',
        position: Point(pos.x, pos.y),
        currentHeight: (sizeZ / 1000).clamp(minH, maxH > minH ? maxH : minH),
        maxHeight: maxH > minH ? maxH : minH,
        minHeight: minH,
        footprint: Dimensions(
          entry.sizeMm != null && entry.sizeMm!.length > 0
              ? entry.sizeMm![0] / 1000
              : 0.8,
          entry.sizeMm != null && entry.sizeMm!.length > 1
              ? entry.sizeMm![1] / 1000
              : 0.8,
        ),
        catalogStem: entry.id,
      );
      notifier.update((s) => s.addStand(stand));
      return stand.id;
    case 'fixtures':
    case 'modifiers':
      final beam = entry.beamAngleDeg ?? 45.0;
      // Маунт: ближайшая стойка в радиусе 1.5 м — прибор ставится на неё
      // (позиция стойки, высота головки = высота стойки), иначе висячий дефолт.
      Stand? mountStand;
      var mountDist = 1.5;
      for (final s in scene.stands) {
        final dx = s.position.x - pos.x, dy = s.position.y - pos.y;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < mountDist) {
          mountDist = d;
          mountStand = s;
        }
      }
      final fixture = Fixture(
        id: uuid.v4(),
        model: entry.displayName,
        manufacturer: entry.manufacturer ?? '',
        position: Point3D(
          mountStand?.position.x ?? pos.x,
          mountStand?.position.y ?? pos.y,
          mountStand?.currentHeight ?? 2.5,
        ),
        power: entry.category == 'modifiers' ? 0 : 0.8,
        photometricData: PhotometricData(
          lumens: entry.lumens ?? 1000,
          beamAngle: beam,
          fieldAngle: (beam * 1.8).clamp(10, 170),
          colorTemperature: entry.cctK ?? 3200,
        ),
        catalogStem: entry.id,
      );
      notifier.update((s) => s.addFixture(fixture));
      return fixture.id;
    case 'actors':
      final sizeZ = entry.sizeMm != null && entry.sizeMm!.length > 2
          ? entry.sizeMm![2] / 1000
          : 1.75;
      final actor = Actor(
        id: uuid.v4(),
        name: entry.displayName,
        position: Point(pos.x, pos.y),
        height: sizeZ.clamp(1.2, 2.1),
        catalogStem: entry.id,
      );
      notifier.update((s) => s.copyWith(actors: [...s.actors, actor]));
      return actor.id;
    case 'cameras':
    case 'rig_parts' when entry.type == 'camera':
      final yaw = math.atan2(pos.y, pos.x) * 180 / math.pi + 180;
      final focalMatch =
          RegExp(r'(\d{2,3})\s*mm\b').firstMatch(entry.displayName);
      final camera = Camera(
        id: uuid.v4(),
        name: entry.displayName,
        position: Point3D(pos.x, pos.y, 1.55),
        rotation: yaw,
        focalLength: double.tryParse(focalMatch?.group(1) ?? '') ?? 35,
        catalogStem: entry.id,
      );
      notifier.update((s) => s.copyWith(cameras: [...s.cameras, camera]));
      return camera.id;
    default:
      // Мебель/архитектура/город/декор/гардероб/конструкции ферм — мебелью
      // с габаритами из манифеста и GLB-подменой в 3D.
      final typeLabel = switch (entry.category) {
        'truss' => 'Ферма',
        'fabrics' => 'Ткань/рама',
        'wardrobe' => 'Гардероб',
        'furniture' => 'Мебель',
        'architecture' => 'Архитектура',
        'city' => 'Город',
        'decor' => 'Декор',
        _ => 'Объект',
      };
      final furniture = Furniture(
        id: uuid.v4(),
        type: typeLabel,
        name: entry.displayName,
        position: Point(pos.x, pos.y),
        size: Dimensions(
          entry.sizeMm != null && entry.sizeMm!.length > 0
              ? (entry.sizeMm![0] / 1000).clamp(0.1, 30)
              : 0.8,
          entry.sizeMm != null && entry.sizeMm!.length > 1
              ? (entry.sizeMm![1] / 1000).clamp(0.1, 30)
              : 0.6,
        ),
        objectHeight: entry.sizeMm != null && entry.sizeMm!.length > 2
            ? (entry.sizeMm![2] / 1000).clamp(0.05, 30)
            : 0.9,
        catalogStem: entry.id,
      );
      notifier.update((s) => s.addFurniture(furniture));
      return furniture.id;
  }
}

/// Все записи каталога: индекс → манифесты (битые пропускаются).
final catalogEntriesProvider = FutureProvider<List<CatalogEntry>>((ref) async {
  final indexJson = await rootBundle.loadString('assets/catalog/index.json');
  final stems =
      ((jsonDecode(indexJson) as Map<String, dynamic>)['stems'] as List? ?? [])
          .cast<String>();
  final entries = <CatalogEntry>[];
  for (final stem in stems) {
    try {
      final raw =
          await rootBundle.loadString('assets/catalog/$stem.json');
      entries.add(
          CatalogEntry.fromJson(jsonDecode(raw) as Map<String, dynamic>));
    } catch (_) {
      // Манифест отсутствует/битый — запись пропускаем, каталог не падаем.
    }
  }
  return entries;
});
