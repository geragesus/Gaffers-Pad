/// Этап 4: данные маршрута актёра и интерполяция (чистая логика Dart).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point.dart';
import 'package:gaffers_pad/models/scene_objects/actor.dart';
import 'package:gaffers_pad/models/scene_objects/actor_path.dart';
import 'package:gaffers_pad/models/scene_state.dart';

void main() {
  group('retimePoints', () {
    test('времена по длинам сегментов и паузам', () {
      final pts = retimePoints(const [
        PathPoint(id: 'a', x: 0, y: 0, time: 99, pauseAfter: 2),
        PathPoint(id: 'b', x: 3, y: 0, time: 99, pauseAfter: 1),
        PathPoint(id: 'c', x: 3, y: 4, time: 99),
      ]);
      expect(pts[0].time, 0);
      expect(pts[1].time, closeTo(2 + 3 / 1.2, 1e-9));
      expect(pts[2].time, closeTo(2 + 2.5 + 1 + 4 / 1.2, 1e-9));
    });
  });

  group('sampleActorPath', () {
    final path = ActorPath(actorId: 'a1', points: retimePoints(const [
      PathPoint(id: 'a', x: 0, y: 0, time: 0, pauseAfter: 1),
      PathPoint(id: 'b', x: 2.4, y: 0, time: 0),
      PathPoint(id: 'c', x: 2.4, y: 2.4, time: 0, rotation: 90),
    ]));

    test('до старта и на первой точке: стоит, смотрит по ходу', () {
      final s = sampleActorPath(path, 0)!;
      expect(s.x, 0);
      expect(s.moving, isFalse);
      expect(s.rotation, 0);
    });

    test('в паузе после первой точки: не двигается', () {
      final s = sampleActorPath(path, 0.5)!;
      expect(s.x, 0);
      expect(s.moving, isFalse);
    });

    test('в движении: середина сегмента по Catmull-Rom, взгляд по ходу', () {
      // Сегмент a→b: старт 1.0, прибытие 1+2.0=3.0; t=2 — середина.
      // CR с касательными по времени даёт x≈1.28 (будущая точка влияет).
      final s = sampleActorPath(path, 2.0)!;
      expect(s.x, closeTo(1.28, 1e-9));
      expect(s.y, closeTo(-0.12, 0.02)); // CR заранее загибает к следующему повороту
      expect(s.moving, isTrue);
      expect(s.rotation, 0);
    });

    test('явный поворот в точке назначения интерполируется кратчайшей дугой', () {
      // Сегмент b→c идёт вверх (90°), явный rotation=90 в точке c.
      final depart = path.points[1].time + path.points[1].pauseAfter;
      final arrive = path.points[2].time;
      final mid = sampleActorPath(path, (depart + arrive) / 2)!;
      expect(mid.x, closeTo(2.52, 0.02)); // CR-середина с будущим влиянием
      expect(mid.y, closeTo(1.02, 0.02)); // CR-середина с будущим касательным влиянием
      expect(mid.rotation, closeTo(90, 1e-6));
      expect(mid.moving, isTrue);
    });

    test('после конца: последняя точка, не двигается', () {
      final s = sampleActorPath(path, 999)!;
      expect(s.x, 2.4);
      expect(s.y, 2.4);
      expect(s.rotation, 90);
      expect(s.moving, isFalse);
    });

    test('пустой путь и одна точка', () {
      expect(sampleActorPath(const ActorPath(actorId: 'x'), 1), isNull);
      final one = sampleActorPath(
          const ActorPath(actorId: 'x', points: [
            PathPoint(id: 'p', x: 1, y: 2, time: 0, rotation: 45),
          ]),
          5);
      expect(one!.rotation, 45);
      expect(one.moving, isFalse);
    });

    test('кратчайшая дуга через 0°: 350° → 10° идёт через 0, а не назад', () {
      final p = ActorPath(actorId: 'a', points: const [
        PathPoint(id: 'a', x: 0, y: 0, time: 0, rotation: 350),
        PathPoint(id: 'b', x: 1, y: 0, time: 1, rotation: 10),
      ]);
      final mid = sampleActorPath(p, 0.5)!;
      expect(mid.rotation, closeTo(0, 1e-9));
    });
  });

  group('кривые и скорость отрезков (R3)', () {
    test('linear-режим: середина ровно посередине', () {
      final p = ActorPath(actorId: 'a', points: const [
        PathPoint(id: 'a', x: 0, y: 0, time: 0, segmentMode: actorSegmentLinear),
        PathPoint(id: 'b', x: 2, y: 0, time: 2),
      ]);
      expect(sampleActorPath(p, 1)!.x, 1.0);
    });

    test('скорость отрезка считается из расстояния и времени без паузы', () {
      const pts = [
        PathPoint(id: 'a', x: 0, y: 0, time: 0, pauseAfter: 1),
        PathPoint(id: 'b', x: 3, y: 4, time: 3.5),
      ];
      // dist=5, движение 3.5−1=2.5 с → 2 м/с.
      expect(segmentSpeed(pts, 0), closeTo(2.0, 1e-9));
      expect(segmentSpeed(pts, 5), 0);
    });

    test('setSegmentSpeed пересчитывает прибытие и сдвигает последующие точки', () {
      const pts = [
        PathPoint(id: 'a', x: 0, y: 0, time: 0),
        PathPoint(id: 'b', x: 3, y: 4, time: 5),
        PathPoint(id: 'c', x: 6, y: 8, time: 10),
      ];
      // Скорость 2.5 м/с на отрезке 0→1: время 5/2.5=2 с (было 5), сдвиг −3.
      final out = setSegmentSpeed(pts, 0, 2.5);
      expect(out.map((e) => e.time), [0.0, 2.0, 7.0]);
      expect(segmentSpeed(out, 0), closeTo(2.5, 1e-9));
    });

    test('segmentMode пишется только когда не smooth', () {
      const p = PathPoint(id: 'a', x: 0, y: 0, time: 0);
      expect(p.toJson().containsKey('segmentMode'), isFalse);
      const locked = PathPoint(
          id: 'a', x: 0, y: 0, time: 0, segmentMode: actorSegmentLinear);
      expect(PathPoint.fromJson(locked.toJson()).segmentMode,
          actorSegmentLinear);
    });
  });

  group('pointsWithActorMove (Шаг 5: drag актёра на таймлайне)', () {
    test('пустой маршрут: стартовая точка в 0 и точка перемещения на времени t', () {
      final pts = pointsWithActorMove(
        const [],
        time: 2,
        x: 3,
        y: 4,
        startX: 1,
        startY: 1,
        startId: 's',
        pointId: 'p',
      );
      expect(pts.length, 2);
      expect(pts[0].time, 0);
      expect(pts[0].x, 1);
      expect(pts[1].time, 2);
      expect(pts[1].x, 3);
      expect(pts[1].y, 4);
    });

    test('повторный drag на том же времени заменяет точку, а не плодит', () {
      var pts = pointsWithActorMove(const [], time: 2, x: 3, y: 4, startX: 1, startY: 1, startId: 's', pointId: 'p');
      pts = pointsWithActorMove(pts, time: 2.02, x: 5, y: 6, startX: 3, startY: 4, startId: 's2', pointId: 'p2');
      expect(pts.length, 2);
      expect(pts[1].x, 5);
      expect(pts[1].id, 'p');
    });

    test('существующий маршрут: остальные точки не сдвигаются', () {
      const existing = [
        PathPoint(id: 'a', x: 0, y: 0, time: 0),
        PathPoint(id: 'b', x: 9, y: 9, time: 10),
      ];
      final pts = pointsWithActorMove(existing, time: 4, x: 2, y: 2, startX: 0, startY: 0, startId: 's', pointId: 'p');
      expect(pts.length, 3);
      expect(pts.map((e) => e.time), [0.0, 4.0, 10.0]);
      expect(pts.last.x, 9);
    });
  });

  group('JSON и SceneState', () {
    test('путь сохраняется и читается обратно', () {
      const scene = SceneState(
        actors: [Actor(id: 'a1', position: Point(0, 0))],
        actorPaths: [
          ActorPath(actorId: 'a1', points: [
            PathPoint(id: 'p1', x: 0, y: 0, time: 0, pauseAfter: 1.5),
            PathPoint(id: 'p2', x: 2, y: 0, time: 2.5, rotation: 90),
          ]),
        ],
      );
      final back = SceneState.fromJson(scene.toJson());
      expect(back.pathForActor('a1'), scene.actorPaths.single);
      expect(back.pathForActor('a1')!.duration, 2.5);
    });

    test('старый .gpd без actorPaths открывается, поле пусто и не пишется', () {
      const scene = SceneState(
        actors: [Actor(id: 'a1', position: Point(0, 0))],
      );
      final json = scene.toJson();
      expect(json.containsKey('actorPaths'), isFalse);
      expect(SceneState.fromJson(json).actorPaths, isEmpty);
    });

    test('removeActorAt удаляет и маршрут актёра', () {
      const scene = SceneState(
        actors: [
          Actor(id: 'a1', position: Point(0, 0)),
          Actor(id: 'a2', position: Point(1, 0)),
        ],
        actorPaths: [
          ActorPath(actorId: 'a1', points: [
            PathPoint(id: 'p', x: 0, y: 0, time: 0),
          ]),
        ],
      );
      final next = scene.removeActorAt(0);
      expect(next.actors.map((a) => a.id), ['a2']);
      expect(next.actorPaths, isEmpty);
    });

    test('upsertActorPath заменяет маршрут того же актёра', () {
      const s1 = SceneState();
      final s2 = s1.upsertActorPath(const ActorPath(actorId: 'a', points: [
        PathPoint(id: 'p', x: 1, y: 1, time: 0),
      ]));
      final s3 = s2.upsertActorPath(const ActorPath(actorId: 'a', points: [
        PathPoint(id: 'p', x: 2, y: 2, time: 0),
      ]));
      expect(s3.actorPaths.length, 1);
      expect(s3.actorPaths.single.points.single.x, 2);
    });
  });
}
