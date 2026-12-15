/// Дельта света кадра относительно базовой схемы (Фаза 4, шаг 12).
///
/// Формат дельты — тот же JSON, что пишет миграция v2
/// (`{added, changed:[{id,fields}], removedIds}`): внутри приложения
/// дельта хранится в `Shot.lightingOverride`, эффективная схема кадра —
/// `applyLightDelta(base, delta)`. Операции сброса/копирования/перебазирования
/// выполняет ShotController (один шаг undo на операцию).
library;

import '../models/project/light_key.dart';
import '../models/scene_objects/fixture.dart';
import 'project_migration.dart';

/// Эффективные уровни приборов в локальном времени кадра с учётом LightKey
/// (Фаза 4, шаг 12): мощность и CCT по ключам, иначе — параметры прибора.
List<({String id, double power, int cct})> computeEffectiveLightLevels(
  List<LightKey> keys,
  List<Fixture> fixtures,
  double tLocal,
) =>
    [
      for (final f in fixtures)
        (
          id: f.id,
          power: lightPowerAt(keys, f.id, tLocal) ?? f.power,
          cct: lightCctAt(keys, f.id, tLocal) ??
              f.photometricData.colorTemperature,
        ),
    ];

/// Дельта между базовой схемой и схемой кадра (по id приборов).
Map<String, dynamic> computeLightDelta(
        List<Fixture> base, List<Fixture> shot) =>
    diffFixtures(
      [for (final f in base) f.toJson()],
      [for (final f in shot) f.toJson()],
    );

/// Эффективная схема кадра: база после применения дельты.
List<Fixture> applyLightDelta(
    List<Fixture> base, Map<String, dynamic> delta) {
  final maps = applyLightingOverride(
    [for (final f in base) f.toJson()],
    delta,
  );
  final result = <Fixture>[];
  for (final map in maps) {
    try {
      result.add(Fixture.fromJson(map));
    } catch (_) {
      // Частично битый элемент дельты пропускаем, а не теряем схему.
    }
  }
  return result;
}

bool lightDeltaIsEmpty(Map<String, dynamic> delta) {
  bool emptyList(Object? v) => v == null || (v is List && v.isEmpty);
  return emptyList(delta['added']) &&
      emptyList(delta['changed']) &&
      emptyList(delta['removedIds']);
}

({int added, int changed, int removed}) lightDeltaCounts(
    Map<String, dynamic> delta) {
  int len(String key) => (delta[key] as List?)?.length ?? 0;
  return (
    added: len('added'),
    changed: len('changed'),
    removed: len('removedIds'),
  );
}

String _pct(num v) => '${(v * 100).round()}%';

String _num1(Object? v) =>
    v is num ? v.toStringAsFixed(1) : '—';

String _describeField(String key, Object? value, Fixture? baseFixture) {
  switch (key) {
    case 'power':
      final pct = value is num ? _pct(value) : '—';
      final old = baseFixture?.power;
      return old == null ? 'мощность $pct' : 'мощность ${_pct(old)} → $pct';
    case 'position':
      if (value is Map) {
        return 'позиция (${_num1(value['x'])}, ${_num1(value['y'])}, ${_num1(value['z'])})';
      }
      return 'позиция изменена';
    case 'rotation':
      return 'поворот ${_num1(value)}°';
    case 'tilt':
      return 'наклон ${_num1(value)}°';
    case 'pan':
      return 'pan ${_num1(value)}°';
    case 'headTilt':
      return 'наклон головы ${_num1(value)}°';
    case 'zoomAngle':
      return 'зум ${_num1(value)}°';
    case 'model':
      return 'модель $value';
    case 'manufacturer':
      return 'производитель $value';
    case 'gelId':
      return value == null ? 'гель снят' : 'гель $value';
    case 'castShadow':
      return value == true ? 'тени включены' : 'тени выключены';
    case 'dmxAddress':
      return 'DMX-адрес $value';
    case 'dmxUniverse':
      return 'DMX-вселенная $value';
    case 'standId':
      return value == null ? 'отвязан от стойки' : 'привязан к стойке';
    case 'floorId':
      return value == null ? 'этаж: любой' : 'этаж $value';
    case 'photometricData':
      return 'фотометрия обновлена';
    default:
      return '$key: $value';
  }
}

/// Человекочитаемое описание дельты для диалога «Сравнить с базой».
List<String> describeLightDelta(
    List<Fixture> base, Map<String, dynamic> delta) {
  final byId = {for (final f in base) f.id: f};
  String deviceLabel(Map map) {
    final model = (map['model'] as String?)?.trim();
    final maker = (map['manufacturer'] as String?)?.trim();
    final name = (model != null && model.isNotEmpty)
        ? model
        : 'прибор ${map['id']}';
    return (maker != null && maker.isNotEmpty) ? '$name ($maker)' : name;
  }

  final lines = <String>[];
  for (final entry in (delta['added'] as List? ?? const [])) {
    if (entry is Map) lines.add('Добавлен: ${deviceLabel(entry.cast())}');
  }
  for (final entry in (delta['changed'] as List? ?? const [])) {
    if (entry is! Map) continue;
    final map = entry.cast<String, dynamic>();
    final id = map['id'] as String? ?? '';
    final baseFixture = byId[id];
    final label = baseFixture != null
        ? deviceLabel(baseFixture.toJson())
        : 'прибор $id';
    final fields = (map['fields'] as Map?)?.cast<String, dynamic>() ?? {};
    final parts = [
      for (final e in fields.entries) _describeField(e.key, e.value, baseFixture),
    ];
    lines.add('Изменён: $label — ${parts.join(', ')}');
  }
  for (final entry in (delta['removedIds'] as List? ?? const [])) {
    final id = entry.toString();
    final baseFixture = byId[id];
    lines.add(
        'Удалён: ${baseFixture != null ? deviceLabel(baseFixture.toJson()) : 'прибор $id'}');
  }
  return lines;
}
