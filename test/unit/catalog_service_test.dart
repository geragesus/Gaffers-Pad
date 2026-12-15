/// Каталог пака (Фаза 3): манифесты в assets/catalog загружаются,
/// записи парсятся терпимо, catalogStem переживает JSON приборов/стоек.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/services/catalog_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('каталог из ассетов: записи пака с манифестами', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final entries = await container.read(catalogEntriesProvider.future);
    expect(entries, isNotEmpty);
    final fresnel =
        entries.where((e) => e.stem == '03_fresnel').firstOrNull;
    expect(fresnel, isNotNull);
    expect(fresnel!.lumens, 22000);
    expect(fresnel.cctK, 3200);
    expect(fresnel.glb, 'models/catalog/03_fresnel.glb');
    expect(fresnel.rigProps.keys, contains('tilt_deg'));
    expect(fresnel.rigProps['tilt_deg']!.max, 90);
    expect(fresnel.rigBones, isNotEmpty);
    expect(fresnel.rigBones.first.prop, isNotEmpty);
    expect(entries.any((e) => e.category == 'stands'), isTrue);
    expect(entries.any((e) => e.category == 'modifiers'), isTrue);
    expect(entries.every((e) => e.stem.isNotEmpty && e.glb.isNotEmpty), isTrue);
  });

  test('CatalogEntry.fromJson терпит мусор и строковые числа', () {
    final e = CatalogEntry.fromJson({
      'stem': 'x',
      'name': 'Тест',
      'category': 'fixtures',
      'powerW': '1200',
      'beamAngleDeg': '18–55 (фокус)',
      'glb': 'models/catalog/x.glb',
    });
    expect(e.powerW, 1200);
    expect(e.beamAngleDeg, 18);
    final garbage = CatalogEntry.fromJson({'stem': 5});
    expect(garbage.stem, '5');
    expect(garbage.lumens, isNull);
  });

  test('catalogStem переживает JSON у прибора и стойки', () {
    final fixture = Fixture.fromJson({
      ...const Fixture(
        id: 'f1',
        model: 'Fresnel',
        position: Point3D(0, 0, 2),
        photometricData: PhotometricData(
          lumens: 1000,
          beamAngle: 40,
          fieldAngle: 80,
          colorTemperature: 3200,
        ),
        catalogStem: '03_fresnel',
      ).toJson(),
    });
    expect(fixture.catalogStem, '03_fresnel');

    final stand = Stand.fromJson(const Stand(
      id: 's1',
      type: 'c-stand',
      position: Point(1, 1),
      currentHeight: 2,
      maxHeight: 3,
      minHeight: 1,
      footprint: Dimensions(0.8, 0.8),
      catalogStem: '02_cstand',
    ).toJson());
    expect(stand.catalogStem, '02_cstand');

    final legacy = Fixture.fromJson({
      ...const Fixture(
        id: 'f2',
        model: 'Old',
        position: Point3D(0, 0, 2),
        photometricData: PhotometricData(
          lumens: 1000,
          beamAngle: 40,
          fieldAngle: 80,
          colorTemperature: 3200,
        ),
      ).toJson(),
    });
    expect(legacy.catalogStem, isNull);
  });
}
