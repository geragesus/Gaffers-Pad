import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/actor_path.dart';
import '../../services/mise_playback.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';

/// Блок реплики-заглушки на таймлайне (Этап 4: только заглушка, текст позже).
typedef ReplicaBlock = ({double start, double duration});

final replicaBlocksProvider =
    StateProvider<List<ReplicaBlock>>((ref) => const [
          (start: 1.0, duration: 2.0),
          (start: 5.0, duration: 2.0),
        ]);

/// Таймлайн мизансцены: транспорт, дорожки актёров с точками маршрута,
/// дорожка реплик-заглушек. Проигрывание двигает провайдер [misePlaybackProvider].
class MiseTimelineWidget extends ConsumerStatefulWidget {
  const MiseTimelineWidget({super.key});

  @override
  ConsumerState<MiseTimelineWidget> createState() => _MiseTimelineWidgetState();
}

class _MiseTimelineWidgetState extends ConsumerState<MiseTimelineWidget>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  String? _dragCamPointId;
  double? _dragCamTime;
  String? _dragShotId;
  double _dragShotDelta = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      if (dt <= 0) return;
      final scene = ref.read(sceneControllerProvider);
      var duration = 5.0;
      for (final p in scene.actorPaths) {
        if (p.duration > duration) duration = p.duration;
      }
      final shot = ref.read(shotControllerProvider).currentShot;
      if (shot != null) {
        final end = shot.miseStart + shot.durationSeconds;
        if (end > duration) duration = end;
        for (final p in shot.cameraPoints) {
          if (p.time > duration) duration = p.time;
        }
      }
      ref.read(misePlaybackProvider.notifier).advance(dt, duration);
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  String _fmt(double sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).floor().toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    final playback = ref.watch(misePlaybackProvider);
    final replicas = ref.watch(replicaBlocksProvider);
    final currentShot = ref.watch(shotControllerProvider).currentShot;
    final allShots =
        ref.watch(shotControllerProvider).currentScene?.shots ?? const [];
    if (playback.playing && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!playback.playing && _ticker.isActive) {
      _ticker.stop();
    }

    var duration = 5.0;
    for (final p in scene.actorPaths) {
      if (p.duration > duration) duration = p.duration;
    }
    for (final r in replicas) {
      if (r.start + r.duration > duration) duration = r.start + r.duration;
    }
    if (currentShot != null) {
      final end = currentShot.miseStart + currentShot.durationSeconds;
      if (end > duration) duration = end;
      for (final p in currentShot.cameraPoints) {
        if (p.time > duration) duration = p.time;
      }
    }
    for (final s in allShots) {
      final end = s.miseStart + s.durationSeconds;
      if (end > duration) duration = end;
    }

    const palette = [
      Color(0xFFE5534B),
      Color(0xFF4FC3F7),
      Color(0xFF57AB5A),
      Color(0xFFD29922),
      Color(0xFFB07FE8),
      Color(0xFFE88BB0),
    ];

    return Container(
      color: const Color(0xFF1E1E1E),
      child: Column(
        children: [
          Container(
            height: 34,
            color: const Color(0xFF252526),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              IconButton(
                tooltip: playback.playing ? 'Пауза (Space)' : 'Играть (Space)',
                icon: Icon(
                    playback.playing ? Icons.pause : Icons.play_arrow,
                    size: 18),
                onPressed: () {
                  if (!playback.playing && playback.time >= duration) {
                    ref.read(misePlaybackProvider.notifier).seek(0);
                  }
                  ref.read(misePlaybackProvider.notifier).toggle();
                },
                constraints:
                    const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
              Text(
                '${_fmt(playback.time)} / ${_fmt(duration)}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: () =>
                    ref.read(misePlaybackProvider.notifier).cycleSpeed(),
                child: Text('${playback.speed}×',
                    style: const TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () {
                  final list = [...replicas];
                  list.add((start: playback.time, duration: 2.0));
                  ref.read(replicaBlocksProvider.notifier).state = list;
                },
                icon: const Icon(Icons.add, size: 14),
                label:
                    const Text('Реплика', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
              ),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final trackWidth = constraints.maxWidth - 150;
                double xForTime(double t) =>
                    150 + (duration <= 0 ? 0 : t / duration * trackWidth);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) {
                    final t = ((d.localPosition.dx - 150) / trackWidth)
                            .clamp(0.0, 1.0) *
                        duration;
                    ref.read(misePlaybackProvider.notifier).seek(t);
                  },
                  child: Stack(
                    children: [
                      // Блоки кадров сцены (Шаг 5): клик выбирает кадр и ставит
                      // ползунок в его начало; блок тянется по времени вместе
                      // с точками камеры кадра.
                      for (final shot in allShots)
                        Positioned(
                          left: xForTime(shot.miseStart +
                              (_dragShotId == shot.id ? _dragShotDelta : 0)),
                          top: 4,
                          width: (shot.durationSeconds / duration * trackWidth)
                              .clamp(28.0, 2000.0),
                          height: 20,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              ref
                                  .read(shotControllerProvider.notifier)
                                  .switchToShot(shot.id);
                              ref
                                  .read(misePlaybackProvider.notifier)
                                  .seek(shot.miseStart);
                            },
                            onPanStart: (_) =>
                                setState(() {
                                  _dragShotId = shot.id;
                                  _dragShotDelta = 0;
                                }),
                            onPanUpdate: (d) => setState(() {
                              _dragShotDelta += d.delta.dx / trackWidth * duration;
                            }),
                            onPanEnd: (_) {
                              final delta = _dragShotDelta;
                              final shotId = _dragShotId;
                              setState(() {
                                _dragShotId = null;
                                _dragShotDelta = 0;
                              });
                              if (shotId == null || delta == 0) return;
                              final cur = ref
                                      .read(shotControllerProvider)
                                      .currentScene
                                      ?.shots
                                      .where((e) => e.id == shotId)
                                      .firstOrNull ??
                                  shot;
                              final newStart =
                                  (cur.miseStart + delta).clamp(0.0, 3600.0);
                              final shift = newStart - cur.miseStart;
                              ref
                                  .read(shotControllerProvider.notifier)
                                  .updateShot(
                                    shotId,
                                    (s) => s.copyWith(
                                      miseStart: newStart,
                                      cameraPoints: [
                                        for (final e in s.cameraPoints)
                                          e.copyWith(
                                              time: (e.time + shift)
                                                  .clamp(0.0, 3600.0)),
                                      ]..sort((a, b) => a.time.compareTo(b.time)),
                                    ),
                                  );
                            },
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: shot.id == currentShot?.id
                                    ? const Color(0xFF2E7CC2)
                                    : const Color(0xFF3A3F4A),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                    color: shot.id == currentShot?.id
                                        ? const Color(0xFF8EC9FF)
                                        : Colors.white24),
                              ),
                              child: Text(
                                'Кадр ${shot.number}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      for (var i = 0; i < scene.actors.length; i++)
                        Positioned(
                          left: 8,
                          top: 30 + i * 26,
                          width: 134,
                          child: Text(
                            scene.actors[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      for (var i = 0; i < scene.actors.length; i++)
                        ..._actorTrack(
                            scene, i, palette[i % palette.length], xForTime,
                            duration, trackWidth),
                      // Дорожка камеры текущего кадра: точки тянутся по времени (Шаг 5)
                      if (currentShot != null &&
                          currentShot.cameraPoints.isNotEmpty) ...[
                        Positioned(
                          left: 8,
                          top: 30 + scene.actors.length * 26 + 4,
                          width: 134,
                          child: Text('Камера ${currentShot.number}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFF4FC3F7))),
                        ),
                        for (final point in currentShot.cameraPoints)
                          Positioned(
                            left: xForTime(
                                    _dragCamPointId == point.id &&
                                            _dragCamTime != null
                                        ? _dragCamTime!
                                        : point.time) -
                                7,
                            top: 30 + scene.actors.length * 26 + 1,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onPanStart: (_) {
                                setState(() {
                                  _dragCamPointId = point.id;
                                  _dragCamTime = point.time;
                                });
                              },
                              onPanUpdate: (d) {
                                final box =
                                    ctx.findRenderObject() as RenderBox;
                                final local = box.globalToLocal(d.globalPosition);
                                final t = ((local.dx - 150) / trackWidth)
                                    .clamp(0.0, 1.0) *
                                    duration;
                                setState(() => _dragCamTime = t);
                              },
                              onPanEnd: (_) {
                                final shotId = currentShot.id;
                                final pid = _dragCamPointId;
                                final t = _dragCamTime;
                                setState(() {
                                  _dragCamPointId = null;
                                  _dragCamTime = null;
                                });
                                if (pid != null && t != null) {
                                  ref
                                      .read(shotControllerProvider.notifier)
                                      .updateShot(shotId, (s) => s.copyWith(
                                            cameraPoints: [
                                              for (final e in s.cameraPoints)
                                                e.id == pid
                                                    ? e.copyWith(time: t)
                                                    : e,
                                            ]..sort(
                                                (a, b) => a.time.compareTo(b.time))),
                                          );
                                }
                              },
                              child: Tooltip(
                                message:
                                    'Точка камеры ${_fmt(point.time)} — тянуть по времени',
                                child: Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4FC3F7),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                      // Дорожка реплик (заглушки)
                      Positioned(
                        left: 8,
                        bottom: 6,
                        width: 134,
                        child: const Text('Реплики',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF9E9E9E))),
                      ),
                      for (final r in replicas)
                        Positioned(
                          left: xForTime(r.start),
                          bottom: 4,
                          width:
                              (r.duration / duration * trackWidth).clamp(18, 400),
                          height: 18,
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF3A3F4A),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: const Text('Реплика',
                                style: TextStyle(
                                    fontSize: 10, color: Colors.white70)),
                          ),
                        ),
                      // Курсор времени
                      Positioned(
                        left: xForTime(playback.time),
                        top: 2,
                        bottom: 2,
                        child: Container(width: 2, color: Colors.redAccent),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _actorTrack(
    dynamic scene,
    int actorIndex,
    Color color,
    double Function(double) xForTime,
    double duration,
    double trackWidth,
  ) {
    final actor = scene.actors[actorIndex];
    final path = scene.pathForActor(actor.id) as ActorPath?;
    if (path == null || path.points.isEmpty) return const [];
    final y = 30 + actorIndex * 26;
    return [
      for (var i = 0; i < path.points.length - 1; i++)
        Positioned(
          left: xForTime(path.points[i].time + path.points[i].pauseAfter),
          top: y + 5,
          width: ((path.points[i + 1].time -
                      (path.points[i].time + path.points[i].pauseAfter)) /
                  duration *
                  trackWidth)
              .clamp(0.0, 2000),
          height: 8,
          child: Container(
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      for (final p in path.points)
        Positioned(
          left: xForTime(p.time) - 4,
          top: y + 2,
          child: Container(
            width: 8,
            height: 14,
            decoration: BoxDecoration(
              color: p.pauseAfter > 0 ? Colors.orange : color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
    ];
  }
}
