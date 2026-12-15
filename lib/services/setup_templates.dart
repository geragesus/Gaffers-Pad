/// Конструктор световых сборок (R8, §9): шаблоны сетапов и генератор ферм.
///
/// Сборка материализуется в существующие сущности сцены (стойка + прибор из
/// каталога приложения + опциональная рама-флаг): она сразу видна во вкладке
/// «Свет», на плане и в 3D, а параметры правятся обычными панелями. GLB-модели
/// пака и ползунки рига — фаза B/C PROMPT_RIG_BUILDER.md, здесь не делаются.
/// Характеристики приборов берутся из каталога приложения (fixtures.json),
/// диапазоны высот стоек — типовые рабочие, не каталожные.
library;

import '../models/geometry/dimensions.dart';
import '../models/geometry/point.dart';
import '../models/geometry/point3d.dart';
import '../models/scene_objects/flag.dart';
import '../models/scene_objects/furniture.dart';
import '../models/scene_objects/stand.dart';
import '../models/scene_state.dart';
import 'library_manager.dart';

/// Шаблон сетапа: что собирается и с какими типовыми параметрами.
class SetupTemplate {
  final String id;
  final String name;
  final String description;

  /// Точное название модели в каталоге приложения (assets/fixtures).
  final String fixtureModel;

  /// Тип стойки (c-stand/baby/combo/crane — подписи как в приложении).
  final String standType;
  final double standMinM;
  final double standMaxM;
  final double defaultHeightM;

  /// Рама перед прибором (флаг): ширина/высота и тип; null — без рамы.
  final double? frameWidthM;
  final double? frameHeightM;
  final FlagType? frameType;

  /// Вторая стойка под раму (рамы 6×6 и т.п.), смещение по X от первой, м.
  final double? secondStandOffsetM;

  /// Stem модели пака для прибора шаблона (GLB в 3D), если есть близкий аналог.
  final String? catalogStem;

  const SetupTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.fixtureModel,
    required this.standType,
    required this.standMinM,
    required this.standMaxM,
    required this.defaultHeightM,
    this.frameWidthM,
    this.frameHeightM,
    this.frameType,
    this.secondStandOffsetM,
    this.catalogStem,
  });
}

/// Встроенные шаблоны сетапов (R8 §9).
const List<SetupTemplate> setupTemplates = [
  SetupTemplate(
    id: 'cstand-fresnel',
    name: 'Прибор на C-стойке',
    description: 'Лёгкий френель на C-стойке, без рамы.',
    fixtureModel: 'LS 300x',
    standType: 'c-stand',
    standMinM: 0.6,
    standMaxM: 3.0,
    defaultHeightM: 2.0,
    catalogStem: '22_aputure_300d',
  ),
  SetupTemplate(
    id: 'baby-spot',
    name: 'Прибор на baby-стойке',
    description: 'Компактный спот на низкой стойке — нижний свет и блики.',
    fixtureModel: 'DLED4',
    standType: 'baby',
    standMinM: 0.6,
    standMaxM: 2.2,
    defaultHeightM: 1.4,
    catalogStem: '21_amaran_cob60',
  ),
  SetupTemplate(
    id: 'frame-6x6',
    name: 'Рама 6×6 на двух комбо-стойках',
    description:
        'Шёлковая рама 6×6 м на двух стойках, SkyPanel на первой стойке.',
    fixtureModel: 'SkyPanel S60-C',
    standType: 'combo',
    standMinM: 0.8,
    standMaxM: 4.5,
    defaultHeightM: 3.2,
    frameWidthM: 6.0,
    frameHeightM: 6.0,
    frameType: FlagType.silkDiff,
    secondStandOffsetM: 6.0,
    catalogStem: '24_arriskypanel_s60',
  ),
  SetupTemplate(
    id: 'crane-fresnel',
    name: 'Прибор на журавле',
    description: 'Тяжёлый френель на высокой стойке журавля, наклон вниз.',
    fixtureModel: 'Fresnel 2 kW',
    standType: 'crane',
    standMinM: 1.5,
    standMaxM: 8.0,
    defaultHeightM: 5.0,
    catalogStem: '03_fresnel',
  ),
  SetupTemplate(
    id: 'fabric-frame',
    name: 'Ткань на раме',
    description: 'Шёлковая рама 2×2 м на двух baby-стойках, спот за ней.',
    fixtureModel: 'Forza 500B',
    standType: 'baby',
    standMinM: 0.6,
    standMaxM: 2.5,
    defaultHeightM: 1.8,
    frameWidthM: 2.0,
    frameHeightM: 2.0,
    frameType: FlagType.silkDiff,
    secondStandOffsetM: 2.0,
    catalogStem: '23_aputure_600d',
  ),
];

Stand _makeStand(
  String id,
  String type,
  double x,
  double y,
  double height,
  double minM,
  double maxM, {
  String? catalogStem,
}) =>
    Stand(
      id: id,
      type: type,
      position: Point(x, y),
      currentHeight: height,
      maxHeight: maxM,
      minHeight: minM,
      footprint: const Dimensions(1.0, 1.0),
      catalogStem: catalogStem,
    );

/// Stem модели стойки пака по типовому типу стойки шаблона.
String? standStemForType(String standType) => switch (standType) {
      'tripod' => '01_tripod_stand',
      'c-stand' => '02_cstand',
      'combo' => '12_combo_stand',
      'lowboy' => '13_lowboy',
      'baby' => '14_baby_stand',
      'mini' => '15_mini_stand',
      'crank' => '16_crank_stand',
      'crane' => '17_boom_stand',
      'rolling' => '18_rolling_stand',
      'turtle' => '19_turtle_cstand',
      'ceiling' => '20_ceiling_mount',
      _ => null,
    };

/// Результат сборки сетапа в сцену.
class SetupBuildResult {
  final SceneState scene;
  final List<String> warnings;
  final String fixtureId;
  final List<String> standIds;
  const SetupBuildResult({
    required this.scene,
    required this.warnings,
    required this.fixtureId,
    required this.standIds,
  });
}

/// Собрать сетап [template] с прибором [entry] в точке (x, y).
/// Высота стойки клампится к типовому диапазону шаблона с предупреждением;
/// прибор встаёт на высоту стойки и привязывается к ней ([standId]).
SetupBuildResult buildSetup({
  required SceneState scene,
  required SetupTemplate template,
  required FixtureLibraryEntry entry,
  required double standHeightM,
  double tiltDeg = 0,
  double rotationDeg = 0,
  required double x,
  required double y,
  required String Function() newId,
}) {
  final warnings = <String>[];
  final height = standHeightM.clamp(template.standMinM, template.standMaxM);
  if (height != standHeightM) {
    warnings.add(
        'Высота стойки ограничена диапазоном ${template.standMinM.toStringAsFixed(1)}–${template.standMaxM.toStringAsFixed(1)} м');
  }
  var result = scene;
  final standIds = <String>[];

  final standId = newId();
  standIds.add(standId);
  result = result.addStand(_makeStand(
      standId, template.standType, x, y, height, template.standMinM,
      template.standMaxM,
      catalogStem: standStemForType(template.standType)));

  if (template.secondStandOffsetM != null) {
    final id2 = newId();
    standIds.add(id2);
    result = result.addStand(_makeStand(
      id2,
      template.standType,
      x + template.secondStandOffsetM!,
      y,
      height,
      template.standMinM,
      template.standMaxM,
      catalogStem: standStemForType(template.standType),
    ));
  }

  if (template.frameWidthM != null && template.frameType != null) {
    final cx = template.secondStandOffsetM != null
        ? x + template.secondStandOffsetM! / 2
        : x;
    result = result.addFlag(Flag(
      id: newId(),
      position: Point(cx, y - 1.2),
      width: template.frameWidthM!,
      height: template.frameHeightM ?? 2.0,
      type: template.frameType!,
    ));
  }

  final fixtureId = newId();
  final base = entry.toFixture(
    id: fixtureId,
    position: Point3D(x, y, height),
    rotation: rotationDeg,
  );
  final fixture = base.copyWith(
    standId: standId,
    headTilt: tiltDeg,
    tilt: tiltDeg,
    catalogStem: template.catalogStem,
  );
  result = result.addFixture(fixture);

  return SetupBuildResult(
    scene: result,
    warnings: warnings,
    fixtureId: fixtureId,
    standIds: standIds,
  );
}

/// Свободная точка для нового сетапа/фермы: сетка 2 м от (1, 1) по числу стоек.
({double x, double y}) nextSetupPosition(SceneState scene) {
  final n = scene.stands.length;
  return (x: 1.0 + (n % 4) * 2.0, y: 1.0 + (n ~/ 4) * 2.0);
}

/// Сегменты фермы под длину [totalM]: цикл размеров 3+2+1 м по примеру
/// промпта (6 м → [3, 2, 1]), остаток меньше 1 м — последним сегментом.
List<double> trussSegments(double totalM) {
  if (totalM <= 0) return const [];
  final segments = <double>[];
  var rest = totalM;
  const cycle = [3.0, 2.0, 1.0];
  var i = 0;
  while (rest > 1e-9 && i < 10000) {
    final s = cycle[i % cycle.length];
    i++;
    if (s <= rest + 1e-9) {
      segments.add(s);
      rest -= s;
    } else if (rest < 1.0) {
      segments.add(rest);
      rest = 0;
    }
  }
  return segments;
}

/// Поставить башни фермы (комбо-стойки) на стыках сегментов вдоль +X
/// от (x, y) на высоте [heightM] (кламп 0.8–6 м с предупреждением).
/// Каталожные stem'ы (Фаза 3): башни — модель стойки, балки собираются
/// из сегментов 1/2 м нарезкой (50_truss_quad_2000 + 49_truss_quad_1000),
/// клампы — 57_truss_clamp_coupler.
({SceneState scene, List<String> warnings, int towerCount}) buildTruss({
  required SceneState scene,
  required double totalLengthM,
  required double heightM,
  required double x,
  required double y,
  required String Function() newId,
  String? towerCatalogStem,
  String? clampCatalogStem,
  Map<int, String> beamStemsByMm = const {},
}) {
  final warnings = <String>[];
  final height = heightM.clamp(0.8, 6.0);
  if (height != heightM) {
    warnings.add('Высота башен фермы ограничена диапазоном 0.8–6.0 м');
  }
  final segments = trussSegments(totalLengthM);
  var result = scene;
  var cursor = x;
  var count = 0;
  void tower(double tx) {
    result = result.addStand(_makeStand(
        newId(), 'combo', tx, y, height, 0.8, 6.0,
        catalogStem: towerCatalogStem));
    count++;
  }

  tower(cursor);
  for (final seg in segments) {
    cursor += seg;
    tower(cursor);
  }

  // Балки по сегментам и клампы на стыках: сегменты каталога нарезаются
  // кусками 2 м/1 м (beamStemsByMm), клампы — моделью стыковки; без каталога —
  // процедурные секции (прежнее поведение R8).
  var segStart = x;
  for (final seg in segments) {
    if (beamStemsByMm.isEmpty) {
      result = result.addFurniture(Furniture(
        id: newId(),
        type: 'Ферма',
        name: 'Ферма ${seg.toStringAsFixed(seg == seg.roundToDouble() ? 0 : 1)} м',
        position: Point(segStart + seg / 2, y),
        size: Dimensions(seg, 0.3),
        objectHeight: height,
      ));
      segStart += seg;
      continue;
    }
    var restMm = (seg * 1000).round();
    var cursorMm = 0;
    final sortedLens = beamStemsByMm.keys.toList()..sort((a, b) => b.compareTo(a));
    while (restMm > 0) {
      final lensMm = sortedLens.firstWhere(
        (l) => l <= restMm,
        orElse: () => restMm,
      );
      final pieceM = lensMm / 1000;
      result = result.addFurniture(Furniture(
        id: newId(),
        type: 'Ферма',
        name: 'Ферма ${pieceM.toStringAsFixed(pieceM == pieceM.roundToDouble() ? 0 : 1)} м',
        position: Point(segStart + (cursorMm + lensMm / 2) / 1000, y),
        size: Dimensions(pieceM, 0.3),
        objectHeight: height,
        catalogStem: beamStemsByMm[lensMm],
      ));
      cursorMm += lensMm;
      restMm -= lensMm;
    }
    segStart += seg;
  }
  var joint = x;
  for (var i = 0; i <= segments.length; i++) {
    result = result.addFurniture(Furniture(
      id: newId(),
      type: 'Кламп фермы',
      name: 'Кламп',
      position: Point(joint, y),
      size: const Dimensions(0.25, 0.25),
      objectHeight: height,
      catalogStem: clampCatalogStem,
    ));
    if (i < segments.length) joint += segments[i];
  }
  return (scene: result, warnings: warnings, towerCount: count);
}
