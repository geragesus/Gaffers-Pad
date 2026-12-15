/// Иерархия таймлайна: видимые актёры окна кадра (режим «Кадр» в мизансцене).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/views/widgets/mise_timeline.dart';

SceneState _scene() => SceneState.fromJson({
      'actors': [
        {
          'id': 'a1', 'name': 'Анна', 'height': 1.7, 'rotation': 0,
          'position': {'x': 1, 'y': 1}
        },
        {
          'id': 'a2', 'name': 'Борис', 'height': 1.8, 'rotation': 0,
          'position': {'x': 2, 'y': 2}
        },
        {
          'id': 'a3', 'name': 'Вера', 'height': 1.65, 'rotation': 0,
          'position': {'x': 3, 'y': 3}
        },
      ],
      'actorPaths': [
        {
          'id': 'p1',
          'actorId': 'a1',
          'points': [
            {'id': 'pp1', 'x': 1, 'y': 1, 'time': 8},
          ],
        },
        {
          'id': 'p2',
          'actorId': 'a2',
          'points': [
            {'id': 'pp2', 'x': 2, 'y': 2, 'time': 20},
          ],
        },
      ],
      'replicas': [
        {
          'id': 'r1',
          'text': 'Привет.',
          'character': 'Вера',
          'start': 9,
          'duration': 1,
        },
      ],
    });

void main() {
  test('roundTimeToFrame: сетка кадров 24 fps', () {
    expect(roundTimeToFrame(1.02, 24), closeTo(1.0, 1e-9));
    expect(roundTimeToFrame(1.03, 24), closeTo(1.0416667, 1e-6));
    expect(roundTimeToFrame(0, 24), 0);
    expect(roundTimeToFrame(5.5, 0), 5.5, reason: 'fps=0 — без округления');
  });

  test('без окна — все актёры; в окне кадра — только с активностью внутри', () {
    final scene = _scene();
    expect(visibleActorIndices(scene, null), [0, 1, 2]);

    final window = Shot(
      id: 'sh1',
      number: '1',
      miseStart: 7,
      durationSeconds: 7,
      sceneState: SceneState.empty(),
    );
    // Анна: точка маршрута t=8 внутри [7,14]; Борис: только t=20 — вне;
    // Вера: реплика t=9 внутри.
    expect(visibleActorIndices(scene, window), [0, 2]);
  });
}
