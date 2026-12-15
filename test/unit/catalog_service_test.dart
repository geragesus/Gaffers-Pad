/// Каталог пака (Фаза 3): манифесты в assets/catalog загружаются,
/// записи парсятся терпимо, catalogStem переживает JSON приборов/стоек.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/view3d_scene_export.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/services/catalog_service.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  test('гардероб актёра: JSON round-trip и payload экспорта', () {
    final actor = Actor.fromJson(const Actor(
      id: 'a1',
      name: 'Анна',
      position: Point(1, 1),
      catalogStem: '96_actor_female_standing',
      wardrobeStems: ['171_top_tshirt_white', '111_bottom_jeans_slim'],
    ).toJson());
    expect(actor.wardrobeStems, ['171_top_tshirt_white', '111_bottom_jeans_slim']);

    final scene = SceneState.empty().addActor(actor);
    final payload = exportSceneFor3D(scene, const {}, catalogByStem: {
      '171_top_tshirt_white': const CatalogEntry(
        stem: '171_top_tshirt_white',
        name: 'T-shirt',
        category: 'wardrobe',
        glb: 'models/catalog/171_top_tshirt_white.glb',
      ),
      '111_bottom_jeans_slim': const CatalogEntry(
        stem: '111_bottom_jeans_slim',
        name: 'Jeans',
        category: 'wardrobe',
        glb: 'models/catalog/111_bottom_jeans_slim.glb',
      ),
    });
    final actors = payload['actors'] as List;
    final wardrobe = (actors.single as Map)['wardrobe'] as List;
    expect(wardrobe, [
      'models/catalog/171_top_tshirt_white.glb',
      'models/catalog/111_bottom_jeans_slim.glb',
    ]);
  });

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

  test('placeCatalogEntry: прибор и мебель встают на сцену с catalogStem', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);

    const fresnel = CatalogEntry(
      stem: '03_fresnel',
      name: 'Френель 2K',
      category: 'fixtures',
      lumens: 22000,
      cctK: 3200,
      beamAngleDeg: 45,
      glb: 'models/catalog/03_fresnel.glb',
    );
    final fixtureId = placeCatalogEntry(c, fresnel);
    var scene = c.read(sceneControllerProvider);
    expect(scene.fixtures.single.id, fixtureId);
    expect(scene.fixtures.single.catalogStem, '03_fresnel');
    expect(scene.fixtures.single.photometricData.lumens, 22000);

    const sofa = CatalogEntry(
      stem: 'sofa_2',
      pack: 'furniture',
      name: 'Диван',
      category: 'furniture',
      sizeMm: [1800, 800, 850],
      glb: 'models/catalog/furniture/sofa_2.glb',
    );
    final furnitureId = placeCatalogEntry(c, sofa);
    scene = c.read(sceneControllerProvider);
    final placed = scene.furniture.singleWhere((f) => f.id == furnitureId);
    expect(placed.catalogStem, 'furniture:sofa_2');
    expect(placed.size.width, closeTo(1.8, 0.01));
    expect(placed.objectHeight, closeTo(0.85, 0.01));

    const actorEntry = CatalogEntry(
      stem: '95_actor_m',
      name: 'Актёр М',
      category: 'actors',
      sizeMm: [400, 250, 1750],
      glb: 'models/catalog/95_actor_m.glb',
    );
    placeCatalogEntry(c, actorEntry);
    scene = c.read(sceneControllerProvider);
    expect(scene.actors.single.catalogStem, '95_actor_m');
    expect(scene.actors.single.height, closeTo(1.75, 0.01));
  });

  test('маунт: прибор у стойки ставится на её высоту и позицию', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sceneNotifier = container.read(sceneControllerProvider.notifier);
    const stand = Stand(
      id: 'stand-1',
      type: 'c-stand',
      position: Point(2, 2),
      currentHeight: 3.1,
      maxHeight: 3.3,
      minHeight: 1.2,
      footprint: Dimensions(0.9, 0.9),
    );
    sceneNotifier.update((s) => s.addStand(stand));

    const entry = CatalogEntry(
      stem: '03_fresnel',
      name: 'Fresnel',
      category: 'fixtures',
      glb: 'models/catalog/03_fresnel.glb',
    );
    final id = placeCatalogEntry(container, entry, at: const Point(2.4, 2.2));
    final fixture = container
        .read(sceneControllerProvider)
        .fixtures
        .where((f) => f.id == id)
        .first;
    expect(fixture.position.x, 2);
    expect(fixture.position.y, 2);
    expect(fixture.position.z, 3.1);
    expect(fixture.catalogStem, '03_fresnel');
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
