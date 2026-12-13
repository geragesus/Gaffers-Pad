/// R6: позы актёра, блоки частей тела, скорость и фаза ходьбы.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/scene_objects/actor_path.dart';
import 'package:gaffers_pad/models/scene_objects/actor_pose.dart';
import 'package:gaffers_pad/models/scene_objects/body_block.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/actor_animation.dart';
import 'package:gaffers_pad/services/example_project.dart';
import 'package:gaffers_pad/services/scene_controller.dart';
import 'package:gaffers_pad/services/shot_controller.dart';
import 'package:gaffers_pad/views/widgets/mise_timeline.dart';

void main() {
  group('ActorPose', () {
    test('кламп пределов суставов', () {
      const p = ActorPose(shoulderL: 999, kneeR: -50, elbowL: -10);
      final c = p.clamped();
      expect(c.shoulderL, 170);
      expect(c.kneeR, 0);
      expect(c.elbowL, 0);
    });

    test('lerp и mirror', () {
      const a = ActorPose.neutral;
      const b = ActorPose(shoulderL: 90, hipR: 40);
      final mid = a.lerpTo(b, 0.5);
      expect(mid.shoulderL, 45);
      expect(mid.hipR, 20);
      final mirrored = b.mirrored();
      expect(mirrored.shoulderR, 90);
      expect(mirrored.hipL, 40);
    });

    test('пресеты и JSON round-trip', () {
      expect(ActorPose.preset('sit').hipL, 85);
      expect(ActorPose.preset('sit').kneeL, 85);
      expect(ActorPose.preset('point').shoulderR, 85);
      const pose = ActorPose(shoulderL: 30, kneeR: 20, headYaw: -15);
      expect(ActorPose.fromJson(pose.toJson()), pose);
      expect(ActorPose.neutral.toJson(), isEmpty);
    });
  });

  group('BodyBlock', () {
    test('вес трапеции: вход, середина, выход, вне блока', () {
      const block = BodyBlock(
        id: 'b1',
        actorId: 'a1',
        group: 'arms',
        start: 2,
        duration: 4,
        fadeSeconds: 1,
      );
      expect(block.weightAt(1.9), 0);
      expect(block.weightAt(2.5), closeTo(0.5, 1e-9));
      expect(block.weightAt(4), 1);
      expect(block.weightAt(5.5), closeTo(0.5, 1e-9));
      expect(block.weightAt(6), 0);
    });

    test('поза блока интерполируется по ключам', () {
      const block = BodyBlock(
        id: 'b1',
        actorId: 'a1',
        group: 'arms',
        start: 0,
        duration: 4,
        keys: [
          BodyPoseKey(time: 0, pose: ActorPose(shoulderL: 0)),
          BodyPoseKey(time: 4, pose: ActorPose(shoulderL: 90)),
        ],
      );
      expect(block.poseAt(2).shoulderL, 45);
      expect(block.poseAt(99).shoulderL, 90);
    });

    test('JSON round-trip блока', () {
      const block = BodyBlock(
        id: 'b1',
        actorId: 'a1',
        group: 'legs',
        start: 1,
        duration: 3,
        fadeSeconds: 0.5,
        keys: [BodyPoseKey(time: 0, pose: ActorPose(hipL: 40))],
      );
      final back = BodyBlock.fromJson(block.toJson());
      expect(back.actorId, 'a1');
      expect(back.keys.single.pose.hipL, 40);
    });
  });

  group('effectiveActorPose и ходьба', () {
    final path = ActorPath(actorId: 'a1', points: const [
      PathPoint(id: 'p1', x: 0, y: 0, time: 0, pauseAfter: 1, pose: ActorPose(shoulderL: 20)),
      PathPoint(id: 'p2', x: 2.4, y: 0, time: 3, pose: ActorPose(shoulderL: 80)),
    ]);

    test('поза интерполируется между точками, в паузе держится', () {
      expect(poseFromPath(path, 0.5).shoulderL, 20);
      expect(poseFromPath(path, 2).shoulderL, closeTo(20 + (80 - 20) * 0.5, 1e-9));
      expect(poseFromPath(path, 99).shoulderL, 80);
    });

    test('блок рук поверх ходьбы блендится по весу', () {
      final scene = SceneState(
        actorPaths: [path],
        bodyBlocks: const [
          BodyBlock(
            id: 'b1',
            actorId: 'a1',
            group: 'arms',
            start: 1,
            duration: 2,
            fadeSeconds: 0.5,
            keys: [BodyPoseKey(time: 0, pose: ActorPose(shoulderL: 90))],
          ),
        ],
      );
      // t=1.25: пауза кончилась в 1.0, база уже 27.5; вес входа 0.5 → mix(27.5,90)=58.75.
      expect(effectiveActorPose(scene, 'a1', 1.25).shoulderL,
          closeTo(58.75, 1e-9));
      // Вне блока — только базовая поза.
      expect(effectiveActorPose(scene, 'a1', 0.5).shoulderL, 20);
    });

    test('скорость, дистанция и фаза растут по маршруту', () {
      expect(actorSpeedAt(path, 2), closeTo(1.4, 0.15)); // CR: скорость в середине выше средней
      expect(actorSpeedAt(path, 0.5), 0); // пауза
      expect(actorDistanceAt(path, 3), closeTo(2.4, 0.05));
      final phase0 = walkPhaseAt(path, 1, 1.75);
      final phase1 = walkPhaseAt(path, 3, 1.75);
      expect(phase1, greaterThan(phase0));
      expect(walkModeForSpeed(0.05), WalkMode.stand);
      expect(walkModeForSpeed(1.2), WalkMode.walk);
      expect(walkModeForSpeed(4), WalkMode.run);
      expect(walkIntensity(0), 0);
      expect(walkIntensity(4), greaterThan(1.0));
    });
  });

  testWidgets('R6 регрессия: точки маршрута актёров видны на таймлайне',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final c = ProviderContainer();
    addTearDown(c.dispose);
    final example = buildExampleProject();
    c.read(sceneControllerProvider.notifier).setState(example);
    c.read(shotControllerProvider.notifier)
        .loadFromJson(buildExampleStructure(example));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
          home: Scaffold(body: MiseTimelineWidget(showShotBlocks: false)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final pointContainers = find.byWidgetPredicate((w) =>
        w is Container &&
        w.constraints?.minWidth == 8 &&
        w.constraints?.maxWidth == 8 &&
        w.constraints?.minHeight == 14 &&
        w.constraints?.maxHeight == 14);
    // Пример «Кухня»: маршруты 3 + 2 точки.
    expect(pointContainers, findsNWidgets(5));
  });
}
