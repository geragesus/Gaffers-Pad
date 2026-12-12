import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/actor_path.dart';
import '../../services/mise_playback.dart';
import '../../services/scene_controller.dart';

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
                      for (var i = 0; i < scene.actors.length; i++)
                        Positioned(
                          left: 8,
                          top: 6 + i * 26,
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
    final y = 6 + actorIndex * 26;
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
