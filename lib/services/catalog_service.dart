/// Каталог моделей пака (Фаза 3, PROMPT_RIG_BUILDER): манифесты
/// `assets/catalog/<stem>.json` из SPECS пака + GLB в assets/web3d/models/catalog.
/// Неизвестные характеристики — null (не выдумываем); битые манифесты пропускаются.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  final String name;
  final String category; // stands | fixtures | modifiers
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

  String get displayName {
    final maker = manufacturer?.trim() ?? '';
    final mdl = model?.trim() ?? '';
    if (maker.isNotEmpty && mdl.isNotEmpty) return '$maker $mdl';
    if (mdl.isNotEmpty) return mdl;
    return name;
  }

  factory CatalogEntry.fromJson(Map<String, dynamic> json) => CatalogEntry(
        stem: json['stem']?.toString() ?? '',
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
