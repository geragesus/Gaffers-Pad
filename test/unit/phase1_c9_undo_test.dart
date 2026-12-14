/// AUDIT C9: сервисы не должны писать фантомные шаги undo при
/// несуществующих id / пустой сцене (recordAction — после валидации).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/dimensions.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_objects/stand.dart';
import 'package:gaffers_pad/services/dmx_service.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/stand_service.dart';
import 'package:gaffers_pad/services/undo_manager.dart';

ProviderContainer _seeded() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  const stand = Stand(
    id: 's1',
    type: 'c-stand',
    position: Point(1, 1),
    currentHeight: 2,
    maxHeight: 3,
    minHeight: 0.5,
    footprint: Dimensions(0.5, 0.5),
  );
  const fixture = Fixture(
    id: 'f1',
    model: 'Test',
    position: Point3D(2, 2, 1),
    photometricData: PhotometricData(
      lumens: 1000,
      beamAngle: 45,
      fieldAngle: 90,
      colorTemperature: 3200,
    ),
  );
  c.read(sceneControllerProvider.notifier).update(
        (s) => s.addStand(stand).addFixture(fixture),
      );
  return c;
}

int _undoDepth(ProviderContainer c) =>
    c.read(undoManagerProvider).undoStack.length;

void main() {
  test('attach/detach/height с плохими id не пишут undo', () {
    final c = _seeded();
    final stands = c.read(standServiceProvider);

    stands.attachFixtureToStand('нет-такого', 's1');
    stands.attachFixtureToStand('f1', 'нет-такой');
    stands.detachFixture('нет-такого');
    stands.updateStandHeight('нет-такой', 2.5);
    expect(_undoDepth(c), 0, reason: 'фантомных шагов быть не должно');
  });

  test('валидные attach/detach пишут ровно по одному шагу', () {
    final c = _seeded();
    final stands = c.read(standServiceProvider);

    stands.attachFixtureToStand('f1', 's1');
    expect(_undoDepth(c), 1);
    expect(c.read(sceneControllerProvider).fixtures.single.standId, 's1');

    stands.detachFixture('f1');
    expect(_undoDepth(c), 2);
    expect(c.read(sceneControllerProvider).fixtures.single.standId, isNull);
  });

  test('DMX autoAddress на пустой сцене не пишет undo', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(dmxServiceProvider).autoAddress();
    expect(_undoDepth(c), 0);
  });
}
