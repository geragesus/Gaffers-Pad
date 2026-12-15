import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/project/shot.dart';
import '../../models/scene_objects/actor_path.dart';
import '../../models/scene_objects/body_block.dart';
import '../../models/scene_objects/replica.dart';
import '../../models/scene_objects/timeline_marker.dart';
import '../../models/scene_state.dart';
import '../../services/fly_state.dart';
import '../../services/mise_playback.dart';
import '../../services/selection_controller.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';
import '../../services/timeline_snap.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

/// Единая длительность таймлайна (фикс аудита 2026-12-13): настройки сцены,
/// все кадры, маршруты и реплики; минимум 5 с. Раньше ticker и build считали
/// длительность по-разному, а настройка длительности сцены игнорировалась.
double timelineDurationFor(
    SceneState scene, List<Shot> shots, double sceneDurationSeconds) {
  var duration = sceneDurationSeconds > 5 ? sceneDurationSeconds : 5.0;
  for (final p in scene.actorPaths) {
    if (p.duration > duration) duration = p.duration;
  }
  for (final r in scene.replicas) {
    final end = r.start + r.duration;
    if (end > duration) duration = end;
  }
  for (final s in shots) {
    final end = s.miseStart + s.durationSeconds;
    if (end > duration) duration = end;
    for (final p in s.cameraPoints) {
      final globalEnd = s.miseStart + p.time;
      if (globalEnd > duration) duration = globalEnd;
    }
  }
  return duration;
}

/// Таймлайн мизансцены: транспорт, дорожки актёров с точками маршрута,
/// дорожка реплик. Проигрывание двигает провайдер [misePlaybackProvider].
/// Округление времени к ближайшему кадру сетки (как в Premiere/AE):
/// все ключи на всех дорожках живут на одной кадровой сетке сцены.
double roundTimeToFrame(double t, num fps) =>
    fps > 0 ? (t * fps).round() / fps : t;

/// Ключевой кадр таймлайна: ромб (повёрнутый квадрат), как ключи в
/// After Effects / Premiere. [size] — диагональ ромба.
class KeyDiamond extends StatelessWidget {
  final double size;
  final Color fill;
  final bool selected;

  /// Сущность ключа: 'actor' | 'camera' | 'light' (для тестов и семантики).
  final String kind;

  const KeyDiamond({
    super.key,
    required this.size,
    required this.fill,
    this.selected = false,
    this.kind = '',
  });

  @override
  Widget build(BuildContext context) {
    final inner = size * 0.72;
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Transform.rotate(
          angle: math.pi / 4,
          child: Container(
            width: inner,
            height: inner,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(1.5),
              // Светлая кайма как у ключей AE: ромб читается на тёмной дорожке.
              border: Border.all(
                color: selected
                    ? AppTheme.primaryBright
                    : const Color(0xD9F0EAD8),
                width: selected ? 2.0 : 1.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Индексы актёров с активностью внутри окна кадра: точка маршрута
/// или реплика пересекается с [start, end]. Без окна — все актёры.
/// Используется режимом «Кадр» в мизансцене (скрывает пустые дорожки).
List<int> visibleActorIndices(SceneState scene, Shot? window) {
  if (window == null) {
    return [for (var i = 0; i < scene.actors.length; i++) i];
  }
  final start = window.miseStart;
  final end = start + window.durationSeconds;
  final result = <int>[];
  for (var i = 0; i < scene.actors.length; i++) {
    final actor = scene.actors[i];
    final path = scene.pathForActor(actor.id);
    final hasPoint = path != null &&
        path.points.any((p) => p.time >= start && p.time <= end);
    final hasReplica = scene.replicas.any((r) =>
        r.characterName.trim() == actor.name.trim() &&
        r.end > start &&
        r.start < end);
    if (hasPoint || hasReplica) result.add(i);
  }
  return result;
}

class MiseTimelineWidget extends ConsumerStatefulWidget {
  /// Показывать блоки кадров (Раскадровка). В «Мизансцене» — только бледные метки (R3).
  final bool showShotBlocks;

  /// Локальное окно кадра (R4, вход в кадр): показаны только точки камеры кадра.
  final Shot? shotWindow;

  /// Реплики редактируются только в «Мизансцене» (R5); в раскадровке — чтение.
  final bool replicasEditable;

  /// Только мизансцена: дорожки камеры, маркеров и света скрыты —
  /// остаются актёры и реплики (камера/свет редактируются в раскадровке).
  final bool miseOnly;

  const MiseTimelineWidget(
      {super.key,
      this.showShotBlocks = true,
      this.shotWindow,
      this.replicasEditable = true,
      this.miseOnly = false});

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
  String? _resizeShotId;
  double _resizeDuration = 0;
  bool _snap = true;
  String? _selectedReplicaId;
  int? _dragReplicaIndex;
  double _dragReplicaStart = 0;
  int? _resizeReplicaIndex;
  double _resizeReplicaDuration = 0;
  String? _dragBodyBlockId;
  double _dragBodyStart = 0;
  String? _resizeBodyBlockId;
  double _resizeBodyDuration = 0;
  double _zoomPxPerSec = 0; // 0 = fit
  double _scrollSec = 0;
  double _lastTrackWidth = 0;
  double _viewStart = 0;
  double _viewLength = 0;
  double _lastDuration = 0;
  final Set<String> _selectedShotIds = {};
  List<String> _copiedShotIds = const [];
  bool _showShotMarkers = true;
  bool? _shotModeOverride;
  String? _selectedMarkerId;
  String? _dragMarkerId;
  double? _dragMarkerTime;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      if (dt <= 0) return;
      final scene = ref.read(sceneControllerProvider);
      final structure = ref.read(shotControllerProvider);
      var duration = timelineDurationFor(
        scene,
        structure.currentScene?.shots ?? const [],
        structure.currentScene?.durationSeconds ?? 0,
      );
      final sw = widget.shotWindow;
      if (sw != null) {
        duration = sw.miseStart + sw.durationSeconds;
      }
      ref.read(misePlaybackProvider.notifier).advance(dt, duration);
      // Следование окна за ползунком при зуме.
      final now = ref.read(misePlaybackProvider).time;
      if (_zoomPxPerSec > 0 &&
          _viewLength > 0 &&
          (now < _viewStart || now > _viewStart + _viewLength) &&
          mounted) {
        setState(() {
          _scrollSec = (now - _viewLength * 0.2).clamp(0.0, 1e9);
        });
      }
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
    final replicas = scene.replicas;
    final currentShot = ref.watch(shotControllerProvider).currentShot;
    final sceneItem = ref.watch(shotControllerProvider).currentScene;
    final sceneFps = sceneItem?.fps ?? 24;
    final allShots = sceneItem?.shots ?? const [];
    if (playback.playing && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!playback.playing && _ticker.isActive) {
      _ticker.stop();
    }

    var duration = timelineDurationFor(
        scene, allShots, sceneItem?.durationSeconds ?? 0);
    // Иерархия времени: сцена → кадр-окно → треки. В мизансцене режим кадра
    // включается локальным тумблером; в раскрадовке окно приходит параметром.
    final effectiveShot = widget.shotWindow ??
        (_shotModeOverride == true ? currentShot : null);
    final visibleActorIdx = visibleActorIndices(scene, effectiveShot);
    // В режиме кадра доски актёров скрыты; в мизансцене видны только
    // актёры с активностью внутри окна кадра (остальные строки свёрнуты).
    final actorRows =
        widget.shotWindow == null ? visibleActorIdx.length : 0;

    const palette = [
      Color(0xFFE5534B),
      Color(0xFFFFB300),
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
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
              IconButton(
                tooltip: playback.playing ? 'Пауза (Space)' : 'Играть (Space)',
                icon: Icon(
                    playback.playing ? Icons.pause : Icons.play_arrow,
                    size: 18),
                onPressed: () {
                final sw = effectiveShot;
                  if (!playback.playing) {
                    if (sw != null) {
                      if (playback.time < sw.miseStart ||
                          playback.time >=
                              sw.miseStart + sw.durationSeconds) {
                        ref
                            .read(misePlaybackProvider.notifier)
                            .seek(sw.miseStart);
                      }
                    } else if (playback.time >= duration) {
                      ref.read(misePlaybackProvider.notifier).seek(0);
                    }
                  }
                  ref.read(misePlaybackProvider.notifier).toggle();
                },
                constraints:
                    const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
              Text(
                '${formatTimecode(playback.time, sceneFps)} / ${formatTimecode(duration, sceneFps)}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: () =>
                    ref.read(misePlaybackProvider.notifier).cycleSpeed(),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(36, 26),
                ),
                child: Text('${playback.speed}×',
                    style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                onPressed: () => setState(() => _snap = !_snap),
                icon: Icon(_snap ? Icons.link : Icons.link_off, size: 14),
                label: Text('Магнит ${_snap ? 'вкл' : 'выкл'}',
                    style: const TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                  foregroundColor:
                      _snap ? const Color(0xFFFFD9A0) : Colors.white70,
                ),
              ),
              if (!widget.showShotBlocks)
                IconButton(
                  tooltip: _showShotMarkers
                      ? 'Метки кадров: показаны'
                      : 'Метки кадров: скрыты',
                  icon: Icon(
                      _showShotMarkers
                          ? Icons.bookmark
                          : Icons.bookmark_border,
                      size: 17),
                  onPressed: () =>
                      setState(() => _showShotMarkers = !_showShotMarkers),
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
              OutlinedButton.icon(
                onPressed: () {
                  final before = ref.read(sceneControllerProvider);
                  ref.read(undoManagerProvider.notifier).recordAction(before);
                  ref.read(sceneControllerProvider.notifier).update(
                      (s) => s.upsertTimelineMarker(TimelineMarker(
                          id: const Uuid().v4(),
                          time: playback.time)));
                },
                icon: const Icon(Icons.flag_outlined, size: 14),
                label: const Text('Маркер', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
              ),
              if (_selectedMarkerId != null)
                IconButton(
                  tooltip: 'Удалить маркер',
                  icon: const Icon(Icons.delete_outline, size: 17),
                  onPressed: () {
                    final before = ref.read(sceneControllerProvider);
                    ref.read(undoManagerProvider.notifier).recordAction(before);
                    ref.read(sceneControllerProvider.notifier).update(
                        (s) => s.removeTimelineMarker(_selectedMarkerId!));
                    setState(() => _selectedMarkerId = null);
                  },
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
              IconButton(
                tooltip: 'Отдалить',
                icon: const Icon(Icons.zoom_out, size: 17),
                onPressed: () {
                  final cur = _zoomPxPerSec > 0
                      ? _zoomPxPerSec
                      : (_lastTrackWidth > 0 && duration > 0
                          ? _lastTrackWidth / duration
                          : 60.0);
                  setState(() => _zoomPxPerSec =
                      (cur / 1.5).clamp(1.0, 1000.0).toDouble());
                },
                constraints:
                    const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                tooltip: 'Приблизить',
                icon: const Icon(Icons.zoom_in, size: 17),
                onPressed: () {
                  final cur = _zoomPxPerSec > 0
                      ? _zoomPxPerSec
                      : (_lastTrackWidth > 0 && duration > 0
                          ? _lastTrackWidth / duration
                          : 60.0);
                  setState(() {
                    _zoomPxPerSec =
                        (cur * 1.5).clamp(1.0, 1000.0).toDouble();
                    _scrollSec =
                        (playback.time - (_lastTrackWidth / 2) / _zoomPxPerSec)
                            .clamp(0.0, 1e9);
                  });
                },
                constraints:
                    const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
              ),
              IconButton(
                tooltip: 'Вписать всё',
                icon: const Icon(Icons.fit_screen, size: 17),
                onPressed: () => setState(() {
                  _zoomPxPerSec = 0;
                  _scrollSec = 0;
                }),
                constraints:
                    const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
              ),
              if (_selectedShotIds.isNotEmpty) ...[
                TextButton.icon(
                  onPressed: () {
                    ref
                        .read(shotControllerProvider.notifier)
                        .removeShots(_selectedShotIds.toList());
                    setState(() => _selectedShotIds.clear());
                  },
                  icon: const Icon(Icons.delete_outline, size: 15),
                  label: const Text('Удалить кадры',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _copiedShotIds =
                      _selectedShotIds.toList()),
                  icon: const Icon(Icons.copy, size: 15),
                  label: const Text('Копировать',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              ],
              if (_copiedShotIds.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    ref
                        .read(shotControllerProvider.notifier)
                        .duplicateShots(_copiedShotIds);
                  },
                  icon: const Icon(Icons.content_paste, size: 15),
                  label: const Text('Вставить',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              if (_selectedReplicaId != null &&
                  replicas.any((r) => r.id == _selectedReplicaId) &&
                  widget.replicasEditable)
                IconButton(
                  tooltip: 'Удалить реплику',
                  icon: const Icon(Icons.delete_outline, size: 17),
                  onPressed: () {
                    final before = ref.read(sceneControllerProvider);
                    ref.read(undoManagerProvider.notifier).recordAction(before);
                    ref.read(sceneControllerProvider.notifier).update(
                        (s) => s.removeReplica(_selectedReplicaId!));
                    setState(() => _selectedReplicaId = null);
                  },
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
                      if (widget.shotWindow == null && currentShot != null) ...[
                        Builder(builder: (context) {
                          final sorted = [...allShots]
                            ..sort((a, b) => a.miseStart.compareTo(b.miseStart));
                          final idx = sorted.indexWhere(
                              (s) => s.id == currentShot.id);
                          void enter(Shot s) {
                            ref
                                .read(shotControllerProvider.notifier)
                                .switchToShot(s.id);
                            ref
                                .read(misePlaybackProvider.notifier)
                                .seek(s.miseStart);
                            setState(() => _shotModeOverride = true);
                          }

                          return Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Предыдущий кадр',
                                icon: const Icon(Icons.skip_previous, size: 16),
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                padding: EdgeInsets.zero,
                                onPressed: idx > 0
                                    ? () => enter(sorted[idx - 1])
                                    : null,
                              ),
                              IconButton(
                                tooltip: 'Следующий кадр',
                                icon: const Icon(Icons.skip_next, size: 16),
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                padding: EdgeInsets.zero,
                                onPressed: idx >= 0 && idx < sorted.length - 1
                                    ? () => enter(sorted[idx + 1])
                                    : null,
                              ),
                            ],
                          );
                        }),
                OutlinedButton.icon(
                  onPressed: () {
                    final turningOn = effectiveShot == null;
                    setState(() => _shotModeOverride = turningOn);
                    if (turningOn) {
                      ref
                          .read(misePlaybackProvider.notifier)
                          .seek(currentShot.miseStart);
                    }
                  },
                  icon: Icon(
                      effectiveShot != null
                          ? Icons.crop_free
                          : Icons.fullscreen_exit,
                      size: 14),
                  label: Text(
                      effectiveShot != null
                          ? 'Кадр ${currentShot.number}'
                          : 'Вся сцена',
                      style: const TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
                      ],
              const SizedBox(width: 8),
              if (widget.replicasEditable)
                IconButton(
                  tooltip: scene.replicaBubblesEnabled
                      ? 'Облачка реплик: включены'
                      : 'Облачка реплик: выключены',
                  icon: Icon(
                      scene.replicaBubblesEnabled
                          ? Icons.chat_bubble_outline
                          : Icons.chat_bubble_outline,
                      size: 17,
                      color: scene.replicaBubblesEnabled
                          ? const Color(0xFFFFD9A0)
                          : Colors.white54),
                  onPressed: () {
                    final before = ref.read(sceneControllerProvider);
                    ref.read(undoManagerProvider.notifier).recordAction(before);
                    ref.read(sceneControllerProvider.notifier).update(
                        (s) => s.copyWith(
                            replicaBubblesEnabled:
                                !s.replicaBubblesEnabled));
                  },
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
              if (widget.replicasEditable)
                OutlinedButton.icon(
                  onPressed: () {
                    final text = 'Новая реплика';
                    final before = ref.read(sceneControllerProvider);
                    ref.read(undoManagerProvider.notifier).recordAction(before);
                    ref.read(sceneControllerProvider.notifier).update(
                          (s) => s.upsertReplica(Replica(
                            id: const Uuid().v4(),
                            text: text,
                            characterName:
                                s.actors.firstOrNull?.name ?? '',
                            start: playback.time,
                            duration: estimateReplicaDuration(text,
                                wordsPerSecond: s.replicaWordsPerSecond),
                          )),
                        );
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
          ),
          Expanded(
            child: Listener(
              onPointerSignal: (e) {
                if (e is! PointerScrollEvent) return;
                final dy = e.scrollDelta.dy;
                if (dy == 0 || _lastTrackWidth <= 0 || _lastDuration <= 0) {
                  return;
                }
                if (HardwareKeyboard.instance.isControlPressed) {
                  final cur = _zoomPxPerSec > 0
                      ? _zoomPxPerSec
                      : _lastTrackWidth / _lastDuration;
                  final nz =
                      (cur * (dy < 0 ? 1.25 : 0.8)).clamp(1.0, 1000.0).toDouble();
                  final cursorT = _viewStart +
                      (e.localPosition.dx - 150) / _lastTrackWidth * _viewLength;
                  setState(() {
                    _zoomPxPerSec = nz;
                    _scrollSec =
                        (cursorT - (e.localPosition.dx - 150) / nz)
                            .clamp(0.0, 1e9);
                  });
                } else if (_zoomPxPerSec > 0) {
                  setState(() {
                    _scrollSec =
                        (_scrollSec + dy / _zoomPxPerSec).clamp(0.0, 1e9);
                  });
                }
              },
              child: LayoutBuilder(
              builder: (ctx, constraints) {
                final trackWidth = constraints.maxWidth - 150;
                _lastTrackWidth = trackWidth;
                _lastDuration = duration;
                final sw = widget.shotWindow;
                final view = sw != null
                    ? (
                        start: (sw.miseStart - 1).clamp(0.0, duration),
                        length: (sw.durationSeconds + 2)
                            .clamp(0.5, duration)
                            .toDouble(),
                      )
                    : timelineWindow(
                        duration: duration,
                        zoomPxPerSec: _zoomPxPerSec,
                        scrollSec: _scrollSec,
                        viewportWidth: trackWidth,
                      );
                _viewStart = view.start;
                _viewLength = view.length;
                double xForTime(double t) =>
                    150 + (t - view.start) / view.length * trackWidth;
                double timeAtX(double dx) =>
                    view.start + (dx - 150) / trackWidth * view.length;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) {
                    final raw = timeAtX(d.localPosition.dx)
                        .clamp(view.start, view.start + view.length);
                    final targets = <double>[
                      for (final s in allShots) ...[
                        s.miseStart,
                        s.miseStart + s.durationSeconds,
                      ],
                      if (currentShot != null)
                        for (final p in currentShot.cameraPoints)
                          currentShot.miseStart + p.time,
                    ];
                    ref.read(misePlaybackProvider.notifier).seek(
                          snapTimelineTime(raw, enabled: _snap, targets: targets),
                        );
                  },
                  child: Stack(
                    children: [
                      // Кадровая сетка: мелкие риски по кадрам при достаточном зуме
                      // (общая сетка для всех дорожек — ключи магнитятся к ней).
                      if (trackWidth / view.length / sceneFps >= 5)
                        for (var f = (view.start * sceneFps).floor();
                            f <= (view.start + view.length) * sceneFps;
                            f++)
                          if (f % sceneFps.round() != 0)
                            Positioned(
                              left: xForTime(f / sceneFps) - 0.5,
                              top: 14,
                              width: 1,
                              height: f % 5 == 0 ? 5 : 3,
                              child: Container(color: Colors.white12),
                            ),
                      // Шкала времени: деления и подписи (мм:сс:кк).
                      for (var sec = view.start.floor();
                          sec <= view.start + view.length;
                          sec += view.length <= 20
                              ? 1
                              : (view.length <= 60 ? 5 : 10)) ...[
                        Positioned(
                          left: xForTime(sec.toDouble()) - 0.5,
                          top: 11,
                          width: 1,
                          height: 6,
                          child: Container(color: Colors.white24),
                        ),
                        Positioned(
                          left: xForTime(sec.toDouble()) - 22,
                          top: 0,
                          width: 44,
                          child: Text(formatTimecode(sec.toDouble(), sceneFps),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white54)),
                        ),
                      ],
                      // Перетаскивание ползунка по линейке.
                      Positioned(
                        left: 150,
                        right: 0,
                        top: 0,
                        height: 16,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onPanUpdate: (d) {
                            final raw = timeAtX(d.localPosition.dx + 150)
                                .clamp(view.start, view.start + view.length);
                            ref.read(misePlaybackProvider.notifier).seek(
                                  snapTimelineTime(raw,
                                      enabled: _snap,
                                      targets: [
                                        for (final s in allShots) ...[
                                          s.miseStart,
                                          s.miseStart + s.durationSeconds,
                                        ],
                                        if (currentShot != null)
                                          for (final p
                                              in currentShot.cameraPoints)
                                            currentShot.miseStart + p.time,
                                      ]),
                                );
                          },
                        ),
                      ),
                      // Блоки кадров сцены (Раскадровка). В «Мизансцене» — только
                      // бледные метки начала/конца кадров (R3).
                      if (widget.showShotBlocks && widget.shotWindow == null)
                      for (final shot in allShots)
                        Positioned(
                          left: xForTime(shot.miseStart +
                              (_dragShotId == shot.id ? _dragShotDelta : 0)),
                          top: 18,
                          width: ((_resizeShotId == shot.id
                                      ? _resizeDuration
                                      : shot.durationSeconds) /
                                  view.length *
                                  trackWidth)
                              .clamp(28.0, 2000.0),
                          height: 20,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              // Shift+клик — мульти-выбор блоков (R2).
                              if (HardwareKeyboard.instance.isShiftPressed) {
                                setState(() {
                                  if (_selectedShotIds.contains(shot.id)) {
                                    _selectedShotIds.remove(shot.id);
                                  } else {
                                    _selectedShotIds.add(shot.id);
                                  }
                                });
                                return;
                              }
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
                            onPanCancel: () => setState(() {
                              _dragShotId = null;
                              _dragShotDelta = 0;
                            }),
                            onPanUpdate: (d) => setState(() {
                              _dragShotDelta += d.delta.dx / trackWidth * view.length;
                            }),
                            onPanEnd: (_) {
                              final delta = _dragShotDelta;
                              final shotId = _dragShotId;
                              setState(() {
                                _dragShotId = null;
                                _dragShotDelta = 0;
                              });
                              if (shotId == null) return;
                              // Клик с микродвижением: pan-распознаватель съел tap —
                              // переключаем кадр вручную (баг R0).
                              final tapThreshold =
                                  4 / trackWidth * view.length;
                              if (delta.abs() <= tapThreshold) {
                                if (HardwareKeyboard.instance.isShiftPressed) {
                                  setState(() {
                                    if (_selectedShotIds.contains(shotId)) {
                                      _selectedShotIds.remove(shotId);
                                    } else {
                                      _selectedShotIds.add(shotId);
                                    }
                                  });
                                  return;
                                }
                                ref
                                    .read(shotControllerProvider.notifier)
                                    .switchToShot(shotId);
                                ref
                                    .read(misePlaybackProvider.notifier)
                                    .seek(shot.miseStart);
                                return;
                              }
                              if (delta == 0) return;
                              final cur = ref
                                      .read(shotControllerProvider)
                                      .currentScene
                                      ?.shots
                                      .where((e) => e.id == shotId)
                                      .firstOrNull ??
                                  shot;
                              final newStart = snapTimelineTime(
                                cur.miseStart + delta,
                                enabled: _snap,
                                targets: [
                                  for (final o in allShots)
                                    if (o.id != cur.id) ...[
                                      o.miseStart,
                                      o.miseStart + o.durationSeconds,
                                    ],
                                ],
                              ).clamp(0.0, 3600.0);
                              // R1: точки камеры локальны — при переносе блока не сдвигаются.
                              ref
                                  .read(shotControllerProvider.notifier)
                                  .updateShot(
                                    shotId,
                                    (s) => s.copyWith(miseStart: newStart),
                                  );
                            },
                            child: Stack(
                              children: [
                                Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                color: (shot.id == currentShot?.id ||
                                        _selectedShotIds.contains(shot.id))
                                    ? const Color(0xFF2E7CC2)
                                    : const Color(0xFF3A3F4A),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                    color: (shot.id == currentShot?.id ||
                                            _selectedShotIds
                                                .contains(shot.id))
                                        ? const Color(0xFFFFD9A0)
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
                                // Правый край: обрезка длительности кадра.
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: 12,
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.resizeColumn,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onPanStart: (_) => setState(() {
                                        _resizeShotId = shot.id;
                                        _resizeDuration = shot.durationSeconds;
                                      }),
                                      onPanUpdate: (d) {
                                        final otherStarts = [
                                          for (final o in allShots)
                                            if (o.id != shot.id) o.miseStart,
                                        ];
                                        final raw = _resizeDuration +
                                            d.delta.dx / trackWidth * view.length;
                                        setState(() {
                                          _resizeDuration = clampShotDuration(
                                              shot.miseStart, raw, otherStarts);
                                        });
                                      },
                                      onPanEnd: (_) {
                                        final dur = _resizeDuration;
                                        final shotId = _resizeShotId;
                                        setState(() {
                                          _resizeShotId = null;
                                          _resizeDuration = 0;
                                        });
                                        if (shotId == null) return;
                                        ref
                                            .read(shotControllerProvider.notifier)
                                            .updateShot(
                                              shotId,
                                              (s) => s.copyWith(
                                                  durationSeconds: dur),
                                            );
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Интервалы кадров на всей сцене: полосы-окна с подписями;
                      // тап — вход в кадр (режим кадра + курсор на начало).
                      if (!widget.showShotBlocks &&
                          widget.shotWindow == null &&
                          _showShotMarkers)
                        for (final shot in allShots)
                          Positioned(
                            left: xForTime(shot.miseStart),
                            top: 40,
                            bottom: 0,
                            width: (shot.durationSeconds / view.length *
                                    trackWidth)
                                .clamp(6.0, 4000.0),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                ref
                                    .read(shotControllerProvider.notifier)
                                    .switchToShot(shot.id);
                                ref
                                    .read(misePlaybackProvider.notifier)
                                    .seek(shot.miseStart);
                                setState(() => _shotModeOverride = true);
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  color: shot.id == currentShot?.id
                                      ? AppTheme.primary.withValues(alpha: 0.10)
                                      : Colors.white.withValues(alpha: 0.03),
                                  border: Border(
                                    left: BorderSide(
                                      color: shot.id == currentShot?.id
                                          ? AppTheme.primary
                                          : const Color(0xFF38332A),
                                    ),
                                  ),
                                ),
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                        left: 4, top: 2),
                                    child: Text(
                                      'Кадр ${shot.number}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: shot.id == currentShot?.id
                                            ? AppTheme.primaryBright
                                            : AppTheme.textDisabled,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      if (widget.shotWindow == null)
                      for (var vi = 0; vi < visibleActorIdx.length; vi++)
                        Positioned(
                          left: 8,
                          top: 44 + vi * 26,
                          width: 134,
                          child: Text(
                            scene.actors[visibleActorIdx[vi]].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      if (widget.shotWindow == null)
                      for (final ai in visibleActorIdx)
                        ..._actorTrack(
                            scene,
                            ai,
                            palette[ai % palette.length],
                            xForTime,
                            view.length,
                            trackWidth,
                            fps: sceneFps.toDouble()),
                      // Дорожка камеры текущего кадра: точки тянутся по времени (Шаг 5)
                      if (!widget.miseOnly &&
                          currentShot != null &&
                          currentShot.cameraPoints.isNotEmpty) ...[
                        Positioned(
                          left: 8,
                          top: 44 + actorRows * 26 + 4,
                          width: 134,
                          child: Text('Камера ${currentShot.number}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFFFFB300))),
                        ),
                        for (final point in currentShot.cameraPoints)
                          Positioned(
                          left: xForTime(currentShot.miseStart +
                                  (_dragCamPointId == point.id &&
                                          _dragCamTime != null
                                      ? _dragCamTime!
                                      : point.time)) -
                              8,
                            top: 44 + actorRows * 26,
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
                                final raw = timeAtX(local.dx);
                                final snappedGlobal = snapTimelineTime(raw,
                                    enabled: _snap,
                                    targets: [
                                      for (final s in allShots) ...[
                                        s.miseStart,
                                        s.miseStart + s.durationSeconds,
                                      ],
                                      for (final e in currentShot.cameraPoints)
                                        if (e.id != point.id)
                                          currentShot.miseStart + e.time,
                                    ]);
                                // Preview храним в локальном времени кадра (R1);
                                // ключ не выходит за границы своего кадра и
                                // магнитится к кадровой сетке при включённом магните.
                                final localT = (snappedGlobal -
                                        currentShot.miseStart)
                                    .clamp(0.0, currentShot.durationSeconds);
                                setState(() => _dragCamTime =
                                    _snap ? roundTimeToFrame(localT, sceneFps) : localT);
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
                                child: const KeyDiamond(
                                    size: 17,
                                    kind: 'camera',
                                    fill: Color(0xFFFFB300)),
                              ),
                            ),
                          ),
                      ],
                      // Дорожка маркеров сцены (R3): флажки, тянутся по времени.
                      // В режиме окна кадра скрыта (R4).
                      if (widget.shotWindow == null && !widget.miseOnly)
                      Positioned(
                        left: 8,
                        top: 44 + actorRows * 26 + 28,
                        width: 134,
                        child: const Text('Маркеры',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF9E9E9E))),
                      ),
                      if (widget.shotWindow == null && !widget.miseOnly)
                      for (final m in scene.timelineMarkers)
                        Positioned(
                          left: xForTime(_dragMarkerId == m.id &&
                                  _dragMarkerTime != null
                              ? _dragMarkerTime!
                              : m.time) -
                              5,
                          top: 44 + actorRows * 26 + 27,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                setState(() => _selectedMarkerId = m.id),
                            onPanStart: (_) => setState(() {
                              _dragMarkerId = m.id;
                              _dragMarkerTime = m.time;
                              _selectedMarkerId = m.id;
                            }),
                            onPanUpdate: (d) {
                              final box =
                                  ctx.findRenderObject() as RenderBox;
                              final local = box.globalToLocal(d.globalPosition);
                              final raw = timeAtX(local.dx);
                              setState(() {
                                final snapped = snapTimelineTime(raw,
                                    enabled: _snap,
                                    targets: [
                                      for (final s in allShots) ...[
                                        s.miseStart,
                                        s.miseStart + s.durationSeconds,
                                      ],
                                    ]);
                                _dragMarkerTime = _snap
                                    ? roundTimeToFrame(snapped, sceneFps)
                                    : snapped;
                              });
                            },
                            onPanEnd: (_) {
                              final mid = _dragMarkerId;
                              final t = _dragMarkerTime;
                              setState(() {
                                _dragMarkerId = null;
                                _dragMarkerTime = null;
                              });
                              if (mid == null || t == null || t == m.time) {
                                return;
                              }
                              final before =
                                  ref.read(sceneControllerProvider);
                              ref
                                  .read(undoManagerProvider.notifier)
                                  .recordAction(before);
                              ref.read(sceneControllerProvider.notifier).update(
                                  (s) => s.upsertTimelineMarker(
                                      m.copyWith(time: t)));
                            },
                            child: Tooltip(
                              message: m.text,
                              child: Icon(
                                _selectedMarkerId == m.id
                                    ? Icons.flag
                                    : Icons.outlined_flag,
                                size: 15,
                                color: _selectedMarkerId == m.id
                                    ? const Color(0xFFFFD9A0)
                                    : const Color(0xFFFFD54F),
                              ),
                            ),
                          ),
                        ),
                      // Дорожка реплик (заглушки): своя строка, не перекрывает точки камеры.
                      // Редактируются только в «Мизансцене» (R4): в окне кадра скрыты.
                      if (widget.shotWindow == null)
                      Positioned(
                        left: 8,
                        top: 44 + actorRows * 26 + 58,
                        width: 134,
                        child: const Text('Реплики',
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF9E9E9E))),
                      ),
                      if (widget.shotWindow == null)
                      for (var ri = 0; ri < replicas.length; ri++)
                        Positioned(
                          left: xForTime(_dragReplicaIndex == ri
                              ? _dragReplicaStart
                              : replicas[ri].start),
                          top: 44 + actorRows * 26 + 57,
                          width: ((_resizeReplicaIndex == ri
                                      ? _resizeReplicaDuration
                                      : replicas[ri].duration) /
                                  view.length *
                                  trackWidth)
                              .clamp(18, 2000),
                          height: 18,
                          child: widget.replicasEditable
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setState(
                                      () => _selectedReplicaId = replicas[ri].id),
                                  onPanStart: (_) => setState(() {
                                    _dragReplicaIndex = ri;
                                    _dragReplicaStart = replicas[ri].start;
                                    _selectedReplicaId = replicas[ri].id;
                                  }),
                                  onPanUpdate: (d) => setState(() {
                                    _dragReplicaStart +=
                                        d.delta.dx / trackWidth * view.length;
                                  }),
                                  onPanEnd: (_) {
                                    final idx = _dragReplicaIndex;
                                    final start = _dragReplicaStart;
                                    setState(() {
                                      _dragReplicaIndex = null;
                                    });
                                    if (idx == null || idx >= replicas.length) {
                                      return;
                                    }
                                    final snappedRaw = snapTimelineTime(start,
                                        enabled: _snap,
                                        targets: [
                                          for (final s in allShots) ...[
                                            s.miseStart,
                                            s.miseStart + s.durationSeconds,
                                          ],
                                        ]);
                                    final snapped = _snap
                                        ? roundTimeToFrame(snappedRaw, sceneFps)
                                        : snappedRaw;
                                    if (snapped == replicas[idx].start) {
                                      return;
                                    }
                                    final before =
                                        ref.read(sceneControllerProvider);
                                    ref
                                        .read(undoManagerProvider.notifier)
                                        .recordAction(before);
                                    ref
                                        .read(sceneControllerProvider.notifier)
                                        .update((s) => s.upsertReplica(
                                            replicas[idx]
                                                .copyWith(start: snapped)));
                                  },
                                  child: Stack(
                                    children: [
                                      Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF3A3F4A),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                          border: Border.all(
                                              color: _selectedReplicaId ==
                                                      replicas[ri].id
                                                  ? const Color(0xFFFFD9A0)
                                                  : Colors.white24),
                                        ),
                                        child: Text(
                                            replicas[ri].text.isEmpty
                                                ? 'Реплика'
                                                : replicas[ri].text,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.white70)),
                                      ),
                                      Positioned(
                                        right: 0,
                                        top: 0,
                                        bottom: 0,
                                        width: 10,
                                        child: MouseRegion(
                                          cursor:
                                              SystemMouseCursors.resizeColumn,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onPanStart: (_) => setState(() {
                                              _resizeReplicaIndex = ri;
                                              _resizeReplicaDuration =
                                                  replicas[ri].duration;
                                              _selectedReplicaId =
                                                  replicas[ri].id;
                                            }),
                                            onPanUpdate: (d) => setState(() {
                                              _resizeReplicaDuration =
                                                  (_resizeReplicaDuration +
                                                          d.delta.dx /
                                                              trackWidth *
                                                              view.length)
                                                      .clamp(0.5, 600.0);
                                            }),
                                            onPanEnd: (_) {
                                              final idx = _resizeReplicaIndex;
                                              final dur =
                                                  _resizeReplicaDuration;
                                              setState(() {
                                                _resizeReplicaIndex = null;
                                                _resizeReplicaDuration = 0;
                                              });
                                              if (idx == null ||
                                                  idx >= replicas.length) {
                                                return;
                                              }
                                              final rep = replicas[idx];
                                              final endSnap = snapTimelineTime(
                                                  rep.start + dur,
                                                  enabled: _snap,
                                                  targets: [
                                                    for (final s in allShots) s
                                                        .miseStart,
                                                    for (final s in allShots)
                                                      s.miseStart +
                                                          s.durationSeconds,
                                                  ]);
                                              final newDur =
                                                  (endSnap - rep.start)
                                                      .clamp(0.5, 600.0)
                                                      .toDouble();
                                              final before = ref.read(
                                                  sceneControllerProvider);
                                              ref
                                                  .read(undoManagerProvider
                                                      .notifier)
                                                  .recordAction(before);
                                              ref
                                                  .read(sceneControllerProvider
                                                      .notifier)
                                                  .update((s) =>
                                                      s.upsertReplica(rep
                                                          .copyWith(
                                                              duration:
                                                                  newDur)));
                                            },
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Container(
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF3A3F4A),
                                    borderRadius: BorderRadius.circular(4),
                                    border:
                                        Border.all(color: const Color(0xFF38332A)),
                                  ),
                                  child: Text(
                                      replicas[ri].text.isEmpty
                                          ? 'Реплика'
                                          : replicas[ri].text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.white70)),
                                ),
                        ),
                      // Дорожка света текущего кадра: ключи диммера/CCT по приборам.
                      if (!widget.miseOnly &&
                          currentShot != null &&
                          currentShot.lightKeys.isNotEmpty) ...[
                        Positioned(
                          left: 8,
                          top: 44 + actorRows * 26 + 88,
                          width: 134,
                          child: const Text('Свет',
                              style: TextStyle(
                                  fontSize: 12, color: AppTheme.primaryBright)),
                        ),
                        for (final key in currentShot.lightKeys)
                          Positioned(
                            left: xForTime(currentShot.miseStart + key.time) - 8,
                            top: 44 + actorRows * 26 + 86,
                            child: Tooltip(
                              message: '${key.fixtureId} · '
                                  '${(key.power * 100).round()}% · ${key.colorTemperature}K',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  final idx = scene.fixtures
                                      .indexWhere((f) => f.id == key.fixtureId);
                                  if (idx >= 0) {
                                    ref
                                        .read(selectionControllerProvider
                                            .notifier)
                                        .selectOne(SelectedObject(
                                            id: scene.fixtures[idx].id,
                                            type: SelectionType.fixture,
                                            index: idx));
                                  }
                                },
                                child: const KeyDiamond(
                                    size: 16,
                                    kind: 'light',
                                    fill: AppTheme.primaryBright),
                              ),
                            ),
                          ),
                      ],
                      // Курсор времени
                      Positioned(
                        left: xForTime(playback.time),
                        top: 2,
                        bottom: 2,
                        child: Container(width: 2, color: AppTheme.primary),
                      ),
                    ],
                  ),
                );
              },
            ),
            ),
          ),
          // Мини-обзор длительности (R2): окно зума и ползунок; клик/тяга центрирует окно.
          Container(
            height: widget.shotWindow == null ? 16 : 0,
            color: const Color(0xFF252526),
            child: LayoutBuilder(
              builder: (ctx, c) {
                final tw = c.maxWidth - 150;
                if (tw <= 0 || _lastDuration <= 0) {
                  return const SizedBox.shrink();
                }
                double xOf(double t) => 150 + t / _lastDuration * tw;
                void centerAt(double dx) {
                  final t =
                      ((dx - 150) / tw * _lastDuration).clamp(0.0, _lastDuration);
                  setState(() {
                    _scrollSec = (t - _viewLength / 2).clamp(0.0, 1e9);
                  });
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => centerAt(d.localPosition.dx),
                  onPanUpdate: (d) => centerAt(d.localPosition.dx),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 150,
                        right: 0,
                        top: 7,
                        height: 2,
                        child: Container(color: Colors.white12),
                      ),
                      Positioned(
                        left: xOf(_viewStart),
                        width: (_viewLength / _lastDuration * tw).clamp(6.0, 1e9),
                        top: 3,
                        height: 10,
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFFFFD9A0)),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      Positioned(
                        left: xOf(playback.time) - 0.5,
                        top: 2,
                        width: 1,
                        height: 12,
                        child: Container(color: Colors.redAccent),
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
    double trackWidth, {
    double fps = 24,
  }) {
    final actor = scene.actors[actorIndex];
    final path = scene.pathForActor(actor.id) as ActorPath?;
    final blocks = (scene.bodyBlocks as List)
        .cast<BodyBlock>()
        .where((b) => b.actorId == actor.id)
        .toList();
    if ((path == null || path.points.isEmpty) && blocks.isEmpty) {
      return const [];
    }
    final y = 44 + actorIndex * 26;
    const groupColors = {
      'arms': Color(0xFFFF9800),
      'legs': Color(0xFF57AB5A),
      'head': Color(0xFFB07FE8),
    };
    double groupOffset(String g) => g == 'arms' ? 16 : (g == 'legs' ? 19 : 22);
    return [
      // Без соединительных полос: только ромбы-ключи (как в AE) — полосы-
      // «палочки» между точками путали ориентир (замечание пользователя).
      // Блоки анимации частей тела (R6): полосы под сегментом маршрута.
      for (final block in blocks)
        Positioned(
          left: xForTime(_dragBodyBlockId == block.id
              ? _dragBodyStart
              : block.start),
          top: y + groupOffset(block.group) - 3,
          width: ((_resizeBodyBlockId == block.id
                      ? _resizeBodyDuration
                      : block.duration) /
                  duration *
                  trackWidth)
              .clamp(6.0, 2000),
          height: 9,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => ref
                .read(selectedBodyBlockProvider.notifier)
                .state = block.id,
            onPanStart: (_) => setState(() {
              _dragBodyBlockId = block.id;
              _dragBodyStart = block.start;
              ref.read(selectedBodyBlockProvider.notifier).state = block.id;
            }),
            onPanUpdate: (d) => setState(() {
              _dragBodyStart += d.delta.dx / trackWidth * duration;
            }),
            onPanEnd: (_) {
              final bid = _dragBodyBlockId;
              final start = _dragBodyStart;
              setState(() => _dragBodyBlockId = null);
              if (bid == null) return;
              final snappedValue = snapTimelineTime(start, enabled: _snap);
              final snapped = _snap
                  ? roundTimeToFrame(snappedValue, fps)
                  : snappedValue;
              if (snapped == block.start) return;
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref.read(sceneControllerProvider.notifier).update(
                  (s) => s.upsertBodyBlock(
                      block.copyWith(start: snapped.clamp(0.0, 3600.0))));
            },
            child: Stack(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: groupColors[block.group] ?? Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: 10,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (_) => setState(() {
                        _resizeBodyBlockId = block.id;
                        _resizeBodyDuration = block.duration;
                        ref.read(selectedBodyBlockProvider.notifier).state =
                            block.id;
                      }),
                      onPanUpdate: (d) => setState(() {
                        _resizeBodyDuration =
                            (_resizeBodyDuration +
                                    d.delta.dx / trackWidth * duration)
                                .clamp(0.5, 600.0);
                      }),
                      onPanEnd: (_) {
                        final bid = _resizeBodyBlockId;
                        final dur = _resizeBodyDuration;
                        setState(() {
                          _resizeBodyBlockId = null;
                          _resizeBodyDuration = 0;
                        });
                        if (bid == null || dur == block.duration) return;
                        final before = ref.read(sceneControllerProvider);
                        ref
                            .read(undoManagerProvider.notifier)
                            .recordAction(before);
                        ref.read(sceneControllerProvider.notifier).update(
                            (s) => s.upsertBodyBlock(
                                block.copyWith(duration: dur)));
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      // Точки маршрута (были потеряны в R6 при добавлении блоков тела):
      // оранжевые при паузе — как до R6, поверх блоков.
      if (path != null)
        for (var pi = 0; pi < path.points.length; pi++)
          Positioned(
            left: xForTime(path.points[pi].time) - 8,
            top: y + 4,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final p = path.points[pi];
                ref.read(misePlaybackProvider.notifier).seek(p.time);
                ref.read(selectionControllerProvider.notifier).selectOne(
                    SelectedObject(
                        id: p.id,
                        type: SelectionType.pathPoint,
                        index: pi));
              },
              child: Tooltip(
                message:
                    'Точка маршрута ${_fmt(path.points[pi].time)} — клик: переход и выделение',
                child: KeyDiamond(
                  size: 17,
                  kind: 'actor',
                  fill: path.points[pi].pauseAfter > 0 ? Colors.orange : color,
                ),
              ),
            ),
          ),
    ];
  }
}
