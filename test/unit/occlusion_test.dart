/// Шаг 1: окклюзия стен — актёры видны сквозь стены между камерой и сценой.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/wall.dart';
import 'package:gaffers_pad/services/occlusion.dart';

void main() {
  // Комната 5x4: back (0,0)-(5,0), right (5,0)-(5,4), front (5,4)-(0,4), left (0,4)-(0,0)
  const walls = [
    Wall(id: 'back', start: Point(0, 0), end: Point(5, 0)),
    Wall(id: 'right', start: Point(5, 0), end: Point(5, 4)),
    Wall(id: 'front', start: Point(5, 4), end: Point(0, 4)),
    Wall(id: 'left', start: Point(0, 4), end: Point(0, 0)),
  ];
  const actorInside = (x: 2.5, y: 2.0);

  test('камера снаружи комнаты: ближние стены окклюдированы, дальние — нет', () {
    // Камера строго перед передней стеной (y=8 смотрит в -Y): луч к актёру
    // пересекает front до актёра; back — позади актёра, не окклюдирована.
    final occ = occludedWallIds(
      camera: (x: 2.5, y: 8.0),
      walls: walls,
      actorPoints: const [actorInside],
    );
    expect(occ, {'front'});
  });

  test('камера по диагонали: актёры за разными стенами — обе окклюдированы', () {
    final occ = occludedWallIds(
      camera: (x: 8.0, y: 8.0),
      walls: walls,
      actorPoints: const [actorInside, (x: 4.5, y: 1.0)],
    );
    expect(occ, {'front', 'right'});
  });

  test('камера внутри комнаты: ничего не окклюдировано', () {
    final occ = occludedWallIds(
      camera: (x: 2.5, y: 3.5),
      walls: walls,
      actorPoints: const [actorInside],
    );
    expect(occ, isEmpty);
  });

  test('актёр снаружи, камера снаружи с той же стороны: ничего не окклюдировано', () {
    final occ = occludedWallIds(
      camera: (x: 2.5, y: 8.0),
      walls: walls,
      actorPoints: const [(x: 3.0, y: 6.0)],
    );
    expect(occ, isEmpty);
  });

  test('настройка выключена: пустой результат при той же геометрии', () {
    final occ = occludedWallIds(
      camera: (x: 2.5, y: 8.0),
      walls: walls,
      actorPoints: const [actorInside],
      enabled: false,
    );
    expect(occ, isEmpty);
  });

  test('нет актёров: пустой результат', () {
    expect(
      occludedWallIds(camera: (x: 2.5, y: 8.0), walls: walls, actorPoints: const []),
      isEmpty,
    );
  });

  test('луч точно в угол не считается пересечением промежуточной точки', () {    // Луч (7.5,6.5)→(2.5,1.5) проходит точно через угол (5,4) — конец обеих стен.
    final occ = occludedWallIds(
      camera: (x: 7.5, y: 6.5),
      walls: walls,
      actorPoints: const [(x: 2.5, y: 1.5)],
    );
    expect(occ, isEmpty);
  });

  group('1b: не только актёры', () {
    test('мебель за передней стеной: стена окклюдирована без актёров', () {
      final occ = occludedWallIds(
        camera: (x: 2.5, y: 8.0),
        walls: walls,
        actorPoints: const [(x: 2.5, y: 2.0)], // позиция стола
      );
      expect(occ, {'front'});
    });

    test('прибор за правой стеной: окклюдирована правая стена', () {
      final occ = occludedWallIds(
        camera: (x: 9.0, y: 2.0),
        walls: walls,
        actorPoints: const [(x: 2.5, y: 2.0)],
      );
      expect(occ, {'right'});
    });

    test('сцена без актёров: точки только от мебели/приборов — окклюзия работает', () {
      // Ни одного актёра: точки задают мебель (2.5,2) и прибор стойки (4.5,1).
      final occ = occludedWallIds(
        camera: (x: 8.0, y: 8.0),
        walls: walls,
        actorPoints: const [(x: 2.5, y: 2.0), (x: 4.5, y: 1.0)],
      );
      expect(occ, {'front', 'right'});
    });

    test('пустой список точек (нет объектов): ничего не скрывается', () {
      expect(
        occludedWallIds(
            camera: (x: 8.0, y: 8.0), walls: walls, actorPoints: const []),
        isEmpty,
      );
    });
  });
}
