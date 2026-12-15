import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/animation/keyframe.dart';
import '../../models/animation/timeline_annotation.dart';
import '../../models/scene_state.dart';
import '../../services/animation_engine.dart';
import '../../services/scene_controller.dart';
import '../../theme/app_theme.dart';

// ── Constants ──────────────────────────────────────────────────────────────
const double _kTrackHeight = 22.0;
const double _kGroupHeaderH = 28.0;
const double _kHeaderWidth = 220.0;
const double _kRulerHeight = 26.0;
const double _kMinZoom = 20.0;
const double _kMaxZoom = 4000.0;

// ── UI State ───────────────────────────────────────────────────────────────
class TimelineUiState {
  final double pixelsPerSecond;
  final double scrollOffsetSeconds;
  final Set<String> selectedKfKeys; // "trackIdx:kfIdx"
  final Set<String> collapsedGroups; // objectId
  final bool expanded;
  final List<TimelineAnnotation> annotations;

  const TimelineUiState({
    this.pixelsPerSecond = 100.0,
    this.scrollOffsetSeconds = 0.0,
    this.selectedKfKeys = const {},
    this.collapsedGroups = const {},
    this.expanded = true,
    this.annotations = const [],
  });

  TimelineUiState copyWith({
    double? pixelsPerSecond,
    double? scrollOffsetSeconds,
    Set<String>? selectedKfKeys,
    Set<String>? collapsedGroups,
    bool? expanded,
    List<TimelineAnnotation>? annotations,
  }) =>
      TimelineUiState(
        pixelsPerSecond: pixelsPerSecond ?? this.pixelsPerSecond,
        scrollOffsetSeconds: scrollOffsetSeconds ?? this.scrollOffsetSeconds,
        selectedKfKeys: selectedKfKeys ?? this.selectedKfKeys,
        collapsedGroups: collapsedGroups ?? this.collapsedGroups,
        expanded: expanded ?? this.expanded,
        annotations: annotations ?? this.annotations,
      );
}

class TimelineUiController extends StateNotifier<TimelineUiState> {
  TimelineUiController() : super(const TimelineUiState());

  void setZoom(double v) =>
      state = state.copyWith(pixelsPerSecond: v.clamp(_kMinZoom, _kMaxZoom));
  void zoomIn() => setZoom(state.pixelsPerSecond * 1.3);
  void zoomOut() => setZoom(state.pixelsPerSecond / 1.3);

  void setScroll(double s) =>
      state = state.copyWith(scrollOffsetSeconds: s.clamp(0.0, 7200.0));
  void scroll(double d) => setScroll(state.scrollOffsetSeconds + d);

  void toggleGroup(String objectId) {
    final s = Set<String>.from(state.collapsedGroups);
    if (s.contains(objectId))
      s.remove(objectId);
    else
      s.add(objectId);
    state = state.copyWith(collapsedGroups: s);
  }

  void selectKf(String key, {bool additive = false}) {
    final s = additive ? Set<String>.from(state.selectedKfKeys) : <String>{};
    if (s.contains(key))
      s.remove(key);
    else
      s.add(key);
    state = state.copyWith(selectedKfKeys: s);
  }

  void deselectAll() => state = state.copyWith(selectedKfKeys: {});

  void addAnnotation(TimelineAnnotation a) =>
      state = state.copyWith(annotations: [...state.annotations, a]);
  void updateAnnotation(TimelineAnnotation a) => state = state.copyWith(
      annotations: state.annotations.map((x) => x.id == a.id ? a : x).toList());
  void removeAnnotation(String id) => state = state.copyWith(
      annotations: state.annotations.where((a) => a.id != id).toList());

  void toggleExpanded() => state = state.copyWith(expanded: !state.expanded);
}

final timelineUiProvider =
    StateNotifierProvider<TimelineUiController, TimelineUiState>(
  (ref) => TimelineUiController(),
);

// ── Helper: resolve display name from scene ────────────────────────────────
String _objectName(SceneState scene, String objectId) {
  for (final f in scene.fixtures) {
    if (f.id == objectId)
      return '${f.manufacturer.isNotEmpty ? f.manufacturer[0] + ". " : ""}${f.model}';
  }
  for (final c in scene.cameras) {
    if (c.id == objectId) return c.name;
  }
  for (final a in scene.actors) {
    if (a.id == objectId) return a.name;
  }
  return objectId.length > 12 ? '${objectId.substring(0, 12)}…' : objectId;
}

String _objectIcon(SceneState scene, String objectId) {
  for (final f in scene.fixtures) {
    if (f.id == objectId) return '💡';
  }
  for (final c in scene.cameras) {
    if (c.id == objectId) return '🎥';
  }
  for (final a in scene.actors) {
    if (a.id == objectId) return '👤';
  }
  return '◆';
}

String _propLabel(String property) {
  const m = {
    'power': 'Мощность',
    'rotation': 'Поворот',
    'tilt': 'Наклон',
    'position.x': 'X позиция',
    'position.y': 'Y позиция',
    'position.z': 'Высота Z',
    'pan': 'Pan',
    'headTilt': 'Head Tilt',
    'zoomAngle': 'Zoom',
    'focalLength': 'Фокус мм',
    'aperture': 'Диафрагма',
    'height': 'Рост',
  };
  return m[property] ?? property;
}

// ── Build ordered row list for display ────────────────────────────────────
class _Row {
  final bool isGroup;
  final String objectId;
  final int? trackIdx;
  final String? property;
  _Row.group(this.objectId)
      : isGroup = true,
        trackIdx = null,
        property = null;
  _Row.track(this.objectId, this.trackIdx, this.property) : isGroup = false;
}

List<_Row> _buildRows(SceneAnimation animation, TimelineUiState ui) {
  // Group tracks by objectId in order of first appearance
  final order = <String>[];
  final byObj = <String, List<int>>{};
  for (var i = 0; i < animation.tracks.length; i++) {
    final t = animation.tracks[i];
    if (!byObj.containsKey(t.objectId)) {
      order.add(t.objectId);
      byObj[t.objectId] = [];
    }
    byObj[t.objectId]!.add(i);
  }

  final rows = <_Row>[];
  for (final oid in order) {
    rows.add(_Row.group(oid));
    if (!ui.collapsedGroups.contains(oid)) {
      for (final ti in byObj[oid]!) {
        rows.add(_Row.track(oid, ti, animation.tracks[ti].property));
      }
    }
  }
  return rows;
}

// ── Main widget ────────────────────────────────────────────────────────────
class TimelineWidget extends ConsumerStatefulWidget {
  const TimelineWidget({super.key});

  @override
  ConsumerState<TimelineWidget> createState() => _TimelineWidgetState();
}

class _TimelineWidgetState extends ConsumerState<TimelineWidget>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      if (_lastTick == Duration.zero) {
        _lastTick = elapsed;
        return;
      }
      final delta = (elapsed - _lastTick).inMicroseconds / 1e6;
      _lastTick = elapsed;
      if (mounted) ref.read(animationEngineProvider.notifier).tick(delta);
    })
      ..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(timelineUiProvider);
    if (!ui.expanded)
      return _CollapsedBar(
          onExpand: () =>
              ref.read(timelineUiProvider.notifier).toggleExpanded());
    return const _ExpandedTimeline();
  }
}

// ── Collapsed bar ──────────────────────────────────────────────────────────
class _CollapsedBar extends ConsumerWidget {
  final VoidCallback onExpand;
  const _CollapsedBar({required this.onExpand});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pb = ref.watch(animationEngineProvider);
    final an = ref.watch(sceneAnimationProvider);
    return GestureDetector(
      onTap: onExpand,
      child: Container(
        height: 28,
        color: const Color(0xFF252525),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          const Icon(Icons.expand_less,
              size: 14, color: AppTheme.textSecondary),
          const SizedBox(width: 6),
          const Text('Timeline',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          const Spacer(),
          Text(_tc(pb.currentTime, an.fps),
              style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: AppTheme.textSecondary)),
        ]),
      ),
    );
  }
}

// ── Expanded timeline ──────────────────────────────────────────────────────
class _ExpandedTimeline extends ConsumerStatefulWidget {
  const _ExpandedTimeline();

  @override
  ConsumerState<_ExpandedTimeline> createState() => _ExpandedTimelineState();
}

class _ExpandedTimelineState extends ConsumerState<_ExpandedTimeline> {
  double _hScrollSec = 0.0;
  final FocusNode node = FocusNode();
  // Vertical scroll controllers (synced left ↔ right)
  final ScrollController _leftScroll = ScrollController();
  final ScrollController _rightScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Sync both scroll controllers
    _leftScroll.addListener(() {
      if (_rightScroll.hasClients &&
          _rightScroll.offset != _leftScroll.offset) {
        _rightScroll.jumpTo(_leftScroll.offset);
      }
    });
    _rightScroll.addListener(() {
      if (_leftScroll.hasClients && _leftScroll.offset != _rightScroll.offset) {
        _leftScroll.jumpTo(_rightScroll.offset);
      }
    });
  }

  @override
  void dispose() {
    node.dispose();
    _leftScroll.dispose();
    _rightScroll.dispose();
    super.dispose();
  }

  double _timeToX(double t, double pps) => (t - _hScrollSec) * pps;
  double _xToTime(double x, double pps) => x / pps + _hScrollSec;

  /// Handle Delete key: remove selected keyframes or selected tracks.
  void _handleDelete(SceneAnimation an, TimelineUiState ui) {
    if (ui.selectedKfKeys.isEmpty) return;

    // Parse "trackIdx:kfIdx" keys, group by trackIdx
    final toDelete = <int, Set<int>>{};
    for (final key in ui.selectedKfKeys) {
      final parts = key.split(':');
      if (parts.length != 2) continue;
      final ti = int.tryParse(parts[0]);
      final ki = int.tryParse(parts[1]);
      if (ti == null || ki == null) continue;
      toDelete.putIfAbsent(ti, () => {}).add(ki);
    }

    var updated = an;
    // Process in reverse track order to keep indices valid
    for (final ti in toDelete.keys.toList()..sort((a, b) => b.compareTo(a))) {
      if (ti >= updated.tracks.length) continue;
      final track = updated.tracks[ti];
      // Remove keyframes in reverse index order
      var newKfs = List<Keyframe>.from(track.keyframes);
      final kfIndices = toDelete[ti]!.toList()..sort((a, b) => b.compareTo(a));
      for (final ki in kfIndices) {
        if (ki < newKfs.length) newKfs.removeAt(ki);
      }
      final newTracks = List<AnimationTrack>.from(updated.tracks)
        ..[ti] = track.copyWith(keyframes: newKfs);
      updated = updated.copyWith(tracks: newTracks);
    }

    ref.read(sceneAnimationProvider.notifier).state = updated;
    ref.read(timelineUiProvider.notifier).deselectAll();
  }

  @override
  Widget build(BuildContext context) {
    final pb = ref.watch(animationEngineProvider);
    final an = ref.watch(sceneAnimationProvider);
    final ui = ref.watch(timelineUiProvider);
    final scene = ref.watch(sceneControllerProvider);

    _hScrollSec = ui.scrollOffsetSeconds;

    final rows = _buildRows(an, ui);
    final innerH = _kRulerHeight +
        rows.fold<double>(
            0, (s, r) => s + (r.isGroup ? _kGroupHeaderH : _kTrackHeight));
    final panelH = (innerH + 44).clamp(80.0, 380.0);

    return Focus(
      autofocus: false,
      canRequestFocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.delete) {
          _handleDelete(an, ui);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).requestFocus(node),
        child: Container(
          height: panelH,
          color: const Color(0xFF1A1A1A),
          child: Column(children: [
            _TransportBar(pb: pb, an: an, ui: ui, scene: scene),
            Expanded(
                child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left panel: object/property headers
                SizedBox(
                  width: _kHeaderWidth,
                  child: _buildHeaderPanel(rows, an, ui, scene),
                ),
                Container(width: 1, color: const Color(0xFF404040)),
                // Right: ruler + track content
                Expanded(
                    child: _buildTrackPanel(rows, pb, an, ui, scene, innerH)),
              ],
            )),
          ]),
        ),
      ),
    );
  }

  // ── Left header panel ────────────────────────────────────────────────────
  Widget _buildHeaderPanel(List<_Row> rows, SceneAnimation an,
      TimelineUiState ui, SceneState scene) {
    return Column(children: [
      // ruler spacer
      Container(
        height: _kRulerHeight,
        color: const Color(0xFF2A2A2A),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 8),
        child: const Text('Объект / свойство',
            style: TextStyle(
                fontSize: 9, color: AppTheme.textDisabled, letterSpacing: 0.8)),
      ),
      for (final row in rows)
        row.isGroup
            ? _GroupHeader(
                objectId: row.objectId,
                scene: scene,
                animation: an,
                collapsed: ui.collapsedGroups.contains(row.objectId),
                onToggle: () => ref
                    .read(timelineUiProvider.notifier)
                    .toggleGroup(row.objectId),
                onAddKeyframe: () => _addKfAtPlayhead(row.objectId, an),
              )
            : _TrackHeaderRow(
                objectId: row.objectId,
                trackIdx: row.trackIdx!,
                property: row.property!,
                animation: an,
                onDelete: () {
                  ref.read(sceneAnimationProvider.notifier).state =
                      an.removeTrackAt(row.trackIdx!);
                },
              ),
    ]);
  }

  // ── Right track panel ────────────────────────────────────────────────────
  Widget _buildTrackPanel(List<_Row> rows, PlaybackState pb, SceneAnimation an,
      TimelineUiState ui, SceneState scene, double innerH) {
    return Listener(
      onPointerSignal: (ev) {
        if (ev is PointerScrollEvent) {
          if (HardwareKeyboard.instance.isControlPressed) {
            final f = ev.scrollDelta.dy > 0 ? 0.85 : 1.18;
            ref
                .read(timelineUiProvider.notifier)
                .setZoom(ui.pixelsPerSecond * f);
          } else {
            ref
                .read(timelineUiProvider.notifier)
                .scroll(ev.scrollDelta.dy / ui.pixelsPerSecond);
          }
        }
      },
      child: LayoutBuilder(builder: (ctx, bc) {
        final w = bc.maxWidth;
        final h = bc.maxHeight;
        final pps = ui.pixelsPerSecond;

        return GestureDetector(
          onTapDown: (d) {
            if (d.localPosition.dy <= _kRulerHeight) {
              final t = _xToTime(d.localPosition.dx, pps).clamp(0.0, 99999.0);
              ref.read(animationEngineProvider.notifier).seekTo(t);
              // Auto-expand timeline if playhead beyond current duration
              if (t > an.duration - 0.1) {
                ref.read(sceneAnimationProvider.notifier).state =
                    an.copyWith(duration: math.max(an.duration, t + 10.0));
              }
            } else {
              ref.read(timelineUiProvider.notifier).deselectAll();
            }
          },
          onHorizontalDragUpdate: (d) {
            if (d.localPosition.dy <= _kRulerHeight + 4) {
              final t = _xToTime(d.localPosition.dx, pps).clamp(0.0, 99999.0);
              ref.read(animationEngineProvider.notifier).seekTo(t);
              if (t > an.duration - 0.1) {
                ref.read(sceneAnimationProvider.notifier).state =
                    an.copyWith(duration: math.max(an.duration, t + 10.0));
              }
            }
          },
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                // Background painter
                Positioned.fill(
                    child: CustomPaint(
                  painter: _AreaPainter(rows: rows, pb: pb, an: an, ui: ui),
                )),
                // Keyframe diamonds
                ..._buildKfWidgets(rows, an, ui, pps, w),
                // Annotation markers
                ..._buildMarkers(ui, pps, w),
                // Playhead
                _playhead(pb, pps, h, w),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _playhead(PlaybackState pb, double pps, double h, double w) {
    final x = _timeToX(pb.currentTime, pps);
    if (x < 0 || x > w + 2) return const SizedBox.shrink();
    return Positioned(
      left: x - 1,
      top: 0,
      width: 2,
      height: h,
      child: IgnorePointer(child: Container(color: AppTheme.playhead)),
    );
  }

  // ── Keyframe widgets ─────────────────────────────────────────────────────
  List<Widget> _buildKfWidgets(List<_Row> rows, SceneAnimation an,
      TimelineUiState ui, double pps, double w) {
    final result = <Widget>[];
    double yOffset = _kRulerHeight;

    for (final row in rows) {
      final rowH = row.isGroup ? _kGroupHeaderH : _kTrackHeight;
      if (!row.isGroup) {
        final ti = row.trackIdx!;
        final track = an.tracks[ti];
        for (var ki = 0; ki < track.keyframes.length; ki++) {
          final kf = track.keyframes[ki];
          final x = _timeToX(kf.time, pps);
          if (x < -10 || x > w + 10) {
            continue;
          }
          final key = '$ti:$ki';
          final isSelected = ui.selectedKfKeys.contains(key);
          final cy = yOffset + rowH / 2;
          final tIdx = ti;
          final kIdx = ki;
          result.add(Positioned(
            left: x - 7,
            top: cy - 7,
            width: 14,
            height: 14,
            child: GestureDetector(
              onTapDown: (_) {
                final add = HardwareKeyboard.instance.isShiftPressed;
                ref
                    .read(timelineUiProvider.notifier)
                    .selectKf(key, additive: add);
              },
              onLongPress: () => _showKfMenu(tIdx, kIdx, kf, an),
              onHorizontalDragUpdate: (d) =>
                  _dragKf(tIdx, kIdx, x + d.delta.dx, pps, an),
              child: CustomPaint(
                painter: _DiamondPainter(
                    isSelected: isSelected, interp: kf.interpolation),
              ),
            ),
          ));
        }
      }
      yOffset += rowH;
    }
    return result;
  }

  // ── Annotation markers ───────────────────────────────────────────────────
  List<Widget> _buildMarkers(TimelineUiState ui, double pps, double w) {
    return ui.annotations.map((ann) {
      final x = _timeToX(ann.time, pps);
      if (x < 0 || x > w) return const SizedBox.shrink();
      return Positioned(
        left: x - 6,
        top: 2,
        width: 12,
        height: 18,
        child: GestureDetector(
          onTap: () => _editAnnotation(ann),
          onLongPress: () =>
              ref.read(timelineUiProvider.notifier).removeAnnotation(ann.id),
          child: Tooltip(
            message: ann.text,
            child: CustomPaint(
                painter: _MarkerPainter(color: Color(ann.colorValue))),
          ),
        ),
      );
    }).toList();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  void _addKfAtPlayhead(String objectId, SceneAnimation an) {
    final time = ref.read(animationEngineProvider).currentTime;
    var updated = an;
    for (var ti = 0; ti < an.tracks.length; ti++) {
      if (an.tracks[ti].objectId != objectId) continue;
      final track = an.tracks[ti];
      final value = track.keyframes.isEmpty ? 0.0 : track.keyframes.last.value;
      final newTrack = track.addKeyframe(Keyframe(time: time, value: value));
      final newTracks = List<AnimationTrack>.from(updated.tracks)
        ..[ti] = newTrack;
      updated = updated.copyWith(tracks: newTracks);
    }
    ref.read(sceneAnimationProvider.notifier).state = updated;
  }

  void _dragKf(int ti, int ki, double newX, double pps, SceneAnimation an) {
    final track = an.tracks[ti];
    if (ki >= track.keyframes.length) return;
    final newTime = _xToTime(newX, pps).clamp(0.0, an.duration);
    final newKfs = List<Keyframe>.from(track.keyframes)
      ..[ki] = track.keyframes[ki].copyWith(time: newTime);
    newKfs.sort((a, b) => a.time.compareTo(b.time));
    final newTracks = List<AnimationTrack>.from(an.tracks)
      ..[ti] = track.copyWith(keyframes: newKfs);
    ref.read(sceneAnimationProvider.notifier).state =
        an.copyWith(tracks: newTracks);
  }

  void _showKfMenu(int ti, int ki, Keyframe kf, SceneAnimation an) {
    showDialog<void>(
      context: context,
      builder: (ctx) => _KfDialog(
        keyframe: kf,
        onSave: (updated) {
          final track = an.tracks[ti];
          final newKfs = List<Keyframe>.from(track.keyframes)..[ki] = updated;
          newKfs.sort((a, b) => a.time.compareTo(b.time));
          final newTracks = List<AnimationTrack>.from(an.tracks)
            ..[ti] = track.copyWith(keyframes: newKfs);
          ref.read(sceneAnimationProvider.notifier).state =
              an.copyWith(tracks: newTracks);
        },
        onDelete: () {
          final newTracks = List<AnimationTrack>.from(an.tracks)
            ..[ti] = an.tracks[ti].removeKeyframeAt(ki);
          ref.read(sceneAnimationProvider.notifier).state =
              an.copyWith(tracks: newTracks);
        },
      ),
    );
  }

  void _editAnnotation(TimelineAnnotation ann) {
    final ctrl = TextEditingController(text: ann.text);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit marker'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref
                  .read(timelineUiProvider.notifier)
                  .updateAnnotation(ann.copyWith(text: ctrl.text));
            },
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}

// ── Area CustomPainter ─────────────────────────────────────────────────────
class _AreaPainter extends CustomPainter {
  final List<_Row> rows;
  final PlaybackState pb;
  final SceneAnimation an;
  final TimelineUiState ui;

  const _AreaPainter(
      {required this.rows,
      required this.pb,
      required this.an,
      required this.ui});

  double _tX(double t) => (t - ui.scrollOffsetSeconds) * ui.pixelsPerSecond;

  @override
  void paint(Canvas canvas, Size size) {
    // Background
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = const Color(0xFF1E1E1E));

    _paintRuler(canvas, size);
    _paintTrackBg(canvas, size);
    _paintKfLines(canvas, size);
    _paintPlayheadLine(canvas, size);
  }

  void _paintRuler(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, _kRulerHeight),
        Paint()..color = const Color(0xFF252525));

    final pps = ui.pixelsPerSecond;
    final scroll = ui.scrollOffsetSeconds;

    // Adaptive interval: at least 50px between labels
    const candidates = [
      0.05,
      0.1,
      0.25,
      0.5,
      1.0,
      2.0,
      5.0,
      10.0,
      30.0,
      60.0,
      300.0,
      600.0
    ];
    double labelInt = 1.0;
    for (final c in candidates) {
      if (c * pps >= 60) {
        labelInt = c;
        break;
      }
    }
    final tickInt = labelInt / 5;

    final tp = TextPainter(textDirection: TextDirection.ltr);
    var t = (scroll / tickInt).floor() * tickInt;
    while (t <= scroll + size.width / pps + tickInt) {
      final x = (t - scroll) * pps;
      if (x >= -1 && x <= size.width + 1) {
        final isMajor = (t % labelInt).abs() < tickInt * 0.4;
        final tickH = isMajor ? _kRulerHeight * 0.55 : _kRulerHeight * 0.3;
        canvas.drawLine(
          Offset(x, _kRulerHeight - tickH),
          Offset(x, _kRulerHeight),
          Paint()
            ..color =
                isMajor ? const Color(0xFF888888) : const Color(0xFF505050)
            ..strokeWidth = isMajor ? 1.0 : 0.5,
        );
        if (isMajor) {
          final label = _fmtTime(t, labelInt);
          tp.text = TextSpan(
              text: label,
              style: const TextStyle(
                  fontSize: 10,
                  color: Color(0xFFAAAAAA),
                  fontFamily: 'monospace'));
          tp.layout();
          // Draw label as long as it starts within visible area
          if (x >= -tp.width && x <= size.width) {
            tp.paint(canvas, Offset(x + 3, (_kRulerHeight - tp.height) / 2));
          }
        }
      }
      t += tickInt;
    }

    canvas.drawLine(
        Offset(0, _kRulerHeight),
        Offset(size.width, _kRulerHeight),
        Paint()
          ..color = const Color(0xFF404040)
          ..strokeWidth = 1);
  }

  String _fmtTime(double t, double interval) {
    if (interval >= 60) {
      final m = (t / 60).floor();
      final s = (t % 60).floor();
      return '${m}m${s.toString().padLeft(2, '0')}s';
    } else if (interval >= 1) {
      return '${t.round()}s';
    } else {
      return '${t.toStringAsFixed(interval >= 0.1 ? 1 : 2)}s';
    }
  }

  void _paintTrackBg(Canvas canvas, Size size) {
    double y = _kRulerHeight;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final h = row.isGroup ? _kGroupHeaderH : _kTrackHeight;
      canvas.drawRect(
          Rect.fromLTWH(0, y, size.width, h),
          Paint()
            ..color = row.isGroup
                ? const Color(0xFF1A1A1A)
                : (i.isEven
                    ? const Color(0xFF212121)
                    : const Color(0xFF1E1E1E)));
      canvas.drawLine(
          Offset(0, y + h - 0.5),
          Offset(size.width, y + h - 0.5),
          Paint()
            ..color = const Color(0xFF2A2A2A)
            ..strokeWidth = 0.5);
      y += h;
    }
  }

  void _paintKfLines(Canvas canvas, Size size) {
    double y = _kRulerHeight;
    for (final row in rows) {
      final h = row.isGroup ? _kGroupHeaderH : _kTrackHeight;
      if (!row.isGroup) {
        final ti = row.trackIdx!;
        final track = an.tracks[ti];
        if (track.keyframes.length > 1) {
          final lp = Paint()
            ..color = const Color(0xFF4A7FA8).withValues(alpha: 0.6)
            ..strokeWidth = 1.0;
          final cy = y + h / 2;
          for (var ki = 0; ki < track.keyframes.length - 1; ki++) {
            final x1 = _tX(track.keyframes[ki].time);
            final x2 = _tX(track.keyframes[ki + 1].time);
            canvas.drawLine(Offset(x1, cy), Offset(x2, cy), lp);
          }
        }
      }
      y += h;
    }
  }

  void _paintPlayheadLine(Canvas canvas, Size size) {
    final x = _tX(pb.currentTime);
    if (x < 0 || x > size.width) return;
    // Shadow
    canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = AppTheme.playhead.withValues(alpha: 0.2)
          ..strokeWidth = 5);
    // Line
    canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = AppTheme.playhead
          ..strokeWidth = 1.5);
    // Triangle head
    final tri = Path()
      ..moveTo(x - 6, 0)
      ..lineTo(x + 6, 0)
      ..lineTo(x + 6, _kRulerHeight * 0.45)
      ..lineTo(x, _kRulerHeight)
      ..lineTo(x - 6, _kRulerHeight * 0.45)
      ..close();
    canvas.drawPath(tri, Paint()..color = AppTheme.playhead);
  }

  @override
  bool shouldRepaint(_AreaPainter old) =>
      old.pb.currentTime != pb.currentTime ||
      old.an != an ||
      old.ui.pixelsPerSecond != ui.pixelsPerSecond ||
      old.ui.scrollOffsetSeconds != ui.scrollOffsetSeconds ||
      old.rows.length != rows.length;
}

// ── Group header row ───────────────────────────────────────────────────────
class _GroupHeader extends StatelessWidget {
  final String objectId;
  final SceneState scene;
  final SceneAnimation animation;
  final bool collapsed;
  final VoidCallback onToggle;
  final VoidCallback onAddKeyframe;

  const _GroupHeader({
    required this.objectId,
    required this.scene,
    required this.animation,
    required this.collapsed,
    required this.onToggle,
    required this.onAddKeyframe,
  });

  @override
  Widget build(BuildContext context) {
    final name = _objectName(scene, objectId);
    final icon = _objectIcon(scene, objectId);
    final trackCount =
        animation.tracks.where((t) => t.objectId == objectId).length;

    return Container(
      height: _kGroupHeaderH,
      color: const Color(0xFF1A1A1A),
      child: Row(children: [
        // Expand/collapse triangle
        GestureDetector(
          onTap: onToggle,
          child: SizedBox(
            width: 20,
            height: _kGroupHeaderH,
            child: Icon(
              collapsed ? Icons.chevron_right : Icons.expand_more,
              size: 14,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
        Text(icon, style: const TextStyle(fontSize: 13)),
        const SizedBox(width: 4),
        Expanded(
          child: Text(name,
              style: const TextStyle(
                  fontSize: 11,
                  color: AppTheme.textPrimary,
                  fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis),
        ),
        // Track count badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: const Color(0xFF2A3A4A),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text('$trackCount',
              style:
                  const TextStyle(fontSize: 9, color: AppTheme.textSecondary)),
        ),
        // Add KF button (adds to all tracks of this object)
        Tooltip(
          message: 'Add keyframe at playhead',
          child: InkWell(
            onTap: onAddKeyframe,
            child: const SizedBox(
                width: 22,
                height: _kGroupHeaderH,
                child: Icon(Icons.diamond,
                    size: 12, color: AppTheme.textDisabled)),
          ),
        ),
        const SizedBox(width: 2),
      ]),
    );
  }
}

// ── Track property row header ──────────────────────────────────────────────
class _TrackHeaderRow extends StatelessWidget {
  final String objectId;
  final int trackIdx;
  final String property;
  final SceneAnimation animation;
  final VoidCallback onDelete;

  const _TrackHeaderRow({
    required this.objectId,
    required this.trackIdx,
    required this.property,
    required this.animation,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final track = animation.tracks[trackIdx];
    final kfCount = track.keyframes.length;

    return Container(
      height: _kTrackHeight,
      decoration: BoxDecoration(
        color:
            trackIdx.isEven ? const Color(0xFF222222) : const Color(0xFF1F1F1F),
        border: const Border(
            bottom: BorderSide(color: Color(0xFF2A2A2A), width: 0.5)),
      ),
      child: Row(children: [
        const SizedBox(width: 24), // indent under group
        Icon(_propIcon(property), size: 10, color: _propColor(property)),
        const SizedBox(width: 4),
        Expanded(
          child: Text(_propLabel(property),
              style:
                  const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
              overflow: TextOverflow.ellipsis),
        ),
        // KF count badge
        if (kfCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            margin: const EdgeInsets.only(right: 2),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text('$kfCount',
                style: const TextStyle(fontSize: 9, color: AppTheme.primary)),
          ),
        // Delete track
        Tooltip(
          message: 'Remove track',
          child: InkWell(
            onTap: onDelete,
            child: const SizedBox(
                width: 20,
                height: _kTrackHeight,
                child:
                    Icon(Icons.close, size: 10, color: AppTheme.textDisabled)),
          ),
        ),
        const SizedBox(width: 2),
      ]),
    );
  }

  IconData _propIcon(String p) {
    if (p.contains('power')) return Icons.lightbulb_outline;
    if (p.contains('position')) return Icons.open_with;
    if (p.contains('rotation')) return Icons.rotate_right;
    if (p.contains('tilt') || p.contains('pan')) return Icons.tune;
    if (p.contains('focal') || p.contains('aperture'))
      return Icons.camera_alt_outlined;
    return Icons.show_chart;
  }

  Color _propColor(String p) {
    if (p.contains('power')) return const Color(0xFFFFD54F);
    if (p.contains('position')) return AppTheme.primary;
    if (p.contains('rotation') || p.contains('pan') || p.contains('tilt'))
      return AppTheme.secondary;
    if (p.contains('focal') || p.contains('aperture'))
      return const Color(0xFFFFB300);
    return AppTheme.textSecondary;
  }
}

// ── Transport bar ──────────────────────────────────────────────────────────
class _TransportBar extends ConsumerWidget {
  final PlaybackState pb;
  final SceneAnimation an;
  final TimelineUiState ui;
  final SceneState scene;

  const _TransportBar({
    required this.pb,
    required this.an,
    required this.ui,
    required this.scene,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Find all keyframe times across all tracks for jump-to-kf
    final allKfTimes = <double>[];
    for (final t in an.tracks) {
      for (final kf in t.keyframes) {
        if (!allKfTimes.contains(kf.time)) allKfTimes.add(kf.time);
      }
    }
    allKfTimes.sort();

    final prevKf = allKfTimes.lastWhereOrNull((t) => t < pb.currentTime - 0.01);
    final nextKf =
        allKfTimes.firstWhereOrNull((t) => t > pb.currentTime + 0.01);

    return Container(
      height: 40,
      color: const Color(0xFF252525),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(children: [
        // Collapse
        _TBtn(
            icon: Icons.expand_more,
            tooltip: 'Collapse timeline',
            onPressed: () =>
                ref.read(timelineUiProvider.notifier).toggleExpanded()),
        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 4)),

        // ── Transport ──
        _TBtn(
            icon: Icons.skip_previous,
            tooltip: 'To start (Home)',
            onPressed: () => ref.read(animationEngineProvider.notifier).stop()),
        _TBtn(
          icon: Icons.arrow_back_ios_new,
          tooltip: 'Previous keyframe (J)',
          onPressed: prevKf != null
              ? () => ref.read(animationEngineProvider.notifier).seekTo(prevKf)
              : null,
        ),
        _TBtn(
          icon: pb.isPlaying ? Icons.pause : Icons.play_arrow,
          tooltip: pb.isPlaying ? 'Pause (Space)' : 'Play (Space)',
          color: pb.isPlaying ? AppTheme.primary : null,
          onPressed: () {
            if (pb.isPlaying)
              ref.read(animationEngineProvider.notifier).pause();
            else
              ref.read(animationEngineProvider.notifier).play();
          },
        ),
        _TBtn(
          icon: Icons.arrow_forward_ios,
          tooltip: 'Next keyframe (K)',
          onPressed: nextKf != null
              ? () => ref.read(animationEngineProvider.notifier).seekTo(nextKf)
              : null,
        ),
        _TBtn(
            icon: Icons.skip_next,
            tooltip: 'To end',
            onPressed: () =>
                ref.read(animationEngineProvider.notifier).seekTo(an.duration)),

        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 4)),

        // Timecode display (clickable to type)
        GestureDetector(
          onTap: () => _gotoTime(context, ref, an),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF111111),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: const Color(0xFF404040)),
            ),
            child: Text(_tc(pb.currentTime, an.fps),
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: Color(0xFFFF8A00),
                  fontWeight: FontWeight.w600,
                )),
          ),
        ),
        const SizedBox(width: 4),
        Text('/ ${_tc(an.duration, an.fps)}',
            style: const TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: AppTheme.textDisabled)),

        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 6)),

        // Loop
        _TToggle(
            icon: Icons.repeat,
            tooltip: 'Loop (L)',
            active: pb.loop,
            onPressed: () =>
                ref.read(animationEngineProvider.notifier).setLoop(!pb.loop)),

        const SizedBox(width: 6),

        // Speed (compact)
        _SpeedPicker(
            speed: pb.playbackSpeed,
            onChanged: (v) =>
                ref.read(animationEngineProvider.notifier).setSpeed(v)),

        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 4)),

        // FPS
        _FpsPicker(
            fps: an.fps,
            onChanged: (fps) {
              ref.read(sceneAnimationProvider.notifier).state =
                  an.copyWith(fps: fps);
            }),

        const Spacer(),

        // Add track
        _TBtn(
            icon: Icons.add,
            tooltip: 'Add animation track',
            onPressed: () => _showAddTrack(context, ref, an, scene)),

        // Add marker
        _TBtn(
            icon: Icons.bookmark_add,
            tooltip: 'Add marker',
            onPressed: () => _addMarker(context, ref, pb.currentTime)),

        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 4)),

        // Zoom controls
        _TBtn(
            icon: Icons.zoom_out,
            tooltip: 'Zoom out (-)',
            onPressed: () => ref.read(timelineUiProvider.notifier).zoomOut()),
        SizedBox(
          width: 64,
          height: 24,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              activeTrackColor: AppTheme.primary,
              inactiveTrackColor: const Color(0xFF404040),
              thumbColor: AppTheme.primary,
            ),
            child: Slider(
              value: ui.pixelsPerSecond.clamp(_kMinZoom, _kMaxZoom),
              min: _kMinZoom,
              max: _kMaxZoom,
              onChanged: (v) =>
                  ref.read(timelineUiProvider.notifier).setZoom(v),
            ),
          ),
        ),
        _TBtn(
            icon: Icons.zoom_in,
            tooltip: 'Zoom in (+)',
            onPressed: () => ref.read(timelineUiProvider.notifier).zoomIn()),

        Container(
            width: 1,
            height: 20,
            color: const Color(0xFF404040),
            margin: const EdgeInsets.symmetric(horizontal: 4)),

        // Duration (click to edit)
        GestureDetector(
          onTap: () => _editDuration(context, ref, an),
          child: Tooltip(
            message: 'Edit total duration',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF111111),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: const Color(0xFF404040)),
              ),
              child: Text('${an.duration.toStringAsFixed(1)}s',
                  style: const TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: AppTheme.textSecondary)),
            ),
          ),
        ),
      ]),
    );
  }

  void _gotoTime(BuildContext context, WidgetRef ref, SceneAnimation an) {
    final ctrl = TextEditingController(
        text: ref.read(animationEngineProvider).currentTime.toStringAsFixed(2));
    showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Go to time'),
              content: TextField(
                  controller: ctrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Seconds'),
                  autofocus: true),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      final t = double.tryParse(ctrl.text);
                      if (t != null)
                        ref.read(animationEngineProvider.notifier).seekTo(t);
                    },
                    child: const Text('Go')),
              ],
            ));
  }

  void _editDuration(BuildContext context, WidgetRef ref, SceneAnimation an) {
    final ctrl = TextEditingController(text: an.duration.toStringAsFixed(1));
    showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: const Text('Animation duration'),
              content: TextField(
                  controller: ctrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Seconds'),
                  autofocus: true),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      final d = double.tryParse(ctrl.text);
                      if (d != null && d > 0) {
                        ref.read(sceneAnimationProvider.notifier).state =
                            an.copyWith(duration: d);
                      }
                    },
                    child: const Text('OK')),
              ],
            ));
  }

  void _showAddTrack(
      BuildContext ctx, WidgetRef ref, SceneAnimation an, SceneState scene) {
    showDialog<void>(
        context: ctx,
        builder: (_) => _AddTrackDialog(
              scene: scene,
              onAdd: (objectId, property) {
                final track =
                    AnimationTrack(objectId: objectId, property: property);
                ref.read(sceneAnimationProvider.notifier).state =
                    an.addTrack(track);
              },
            ));
  }

  void _addMarker(BuildContext ctx, WidgetRef ref, double time) {
    final ctrl = TextEditingController();
    int colorValue = 0xFFFFEB3B;
    showDialog<void>(
        context: ctx,
        builder: (c) => StatefulBuilder(
              builder: (c, setState) => AlertDialog(
                title: const Text('Add marker'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(
                      controller: ctrl,
                      decoration:
                          const InputDecoration(labelText: 'Marker text'),
                      autofocus: true),
                  const SizedBox(height: 8),
                  Wrap(
                      spacing: 8,
                      children: const [
                        0xFFFFC845,
                        0xFFE0655A,
                        0xFF8FA876,
                        0xFF7DD8C8,
                        0xFF9B8EC4
                      ]
                          .map((c) => GestureDetector(
                                onTap: () => setState(() => colorValue = c),
                                child: Container(
                                    width: 22,
                                    height: 22,
                                    decoration: BoxDecoration(
                                        color: Color(c),
                                        shape: BoxShape.circle,
                                        border: colorValue == c
                                            ? Border.all(
                                                color: Colors.white, width: 2)
                                            : null)),
                              ))
                          .toList()),
                ]),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Cancel')),
                  ElevatedButton(
                      onPressed: () {
                        Navigator.pop(c);
                        ref
                            .read(timelineUiProvider.notifier)
                            .addAnnotation(TimelineAnnotation(
                              id: DateTime.now()
                                  .millisecondsSinceEpoch
                                  .toString(),
                              time: time,
                              text: ctrl.text,
                              colorValue: colorValue,
                            ));
                      },
                      child: const Text('Add')),
                ],
              ),
            ));
  }
}

// ── Add Track dialog ───────────────────────────────────────────────────────
class _AddTrackDialog extends ConsumerStatefulWidget {
  final SceneState scene;
  final void Function(String objectId, String property) onAdd;
  const _AddTrackDialog({required this.scene, required this.onAdd});

  @override
  ConsumerState<_AddTrackDialog> createState() => _AddTrackDialogState();
}

class _AddTrackDialogState extends ConsumerState<_AddTrackDialog> {
  String? _objId, _objType;
  String _prop = 'power';

  static const _fxProps = [
    'power',
    'rotation',
    'tilt',
    'position.x',
    'position.y',
    'position.z',
    'pan',
    'headTilt',
    'zoomAngle'
  ];
  static const _camProps = [
    'rotation',
    'focalLength',
    'aperture',
    'position.x',
    'position.y',
    'position.z'
  ];
  static const _actProps = ['rotation', 'height', 'position.x', 'position.y'];

  List<String> get _props {
    if (_objType == 'camera') return _camProps;
    if (_objType == 'actor') return _actProps;
    return _fxProps;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scene;
    final objs = <_ObjItem>[
      for (final f in s.fixtures) _ObjItem(f.id, '💡 ${f.model}', 'fixture'),
      for (final c in s.cameras) _ObjItem(c.id, '🎥 ${c.name}', 'camera'),
      for (final a in s.actors) _ObjItem(a.id, '👤 ${a.name}', 'actor'),
    ];

    return AlertDialog(
      title: const Text('Add animation track'),
      content: SizedBox(
          width: 340,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (objs.isEmpty)
              const Text('No objects on canvas.',
                  style: TextStyle(color: AppTheme.textSecondary))
            else
              DropdownButtonFormField<String>(
                hint: const Text('Select object'),
                value: _objId,
                decoration: const InputDecoration(labelText: 'Object'),
                dropdownColor: AppTheme.dialogBackground,
                items: objs
                    .map((o) => DropdownMenuItem(
                        value: o.id,
                        child: Text(o.label, overflow: TextOverflow.ellipsis)))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  final obj = objs.firstWhere((o) => o.id == v);
                  setState(() {
                    _objId = v;
                    _objType = obj.type;
                    _prop = _props.first;
                  });
                },
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _props.contains(_prop) ? _prop : _props.first,
              decoration: const InputDecoration(labelText: 'Property'),
              dropdownColor: AppTheme.dialogBackground,
              items: _props
                  .map((p) =>
                      DropdownMenuItem(value: p, child: Text(_propLabel(p))))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _prop = v);
              },
            ),
          ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _objId == null
              ? null
              : () {
                  Navigator.pop(context);
                  widget.onAdd(_objId!, _prop);
                },
          child: const Text('Add'),
        ),
      ],
    );
  }
}

class _ObjItem {
  final String id, label, type;
  const _ObjItem(this.id, this.label, this.type);
}

// ── Keyframe edit dialog ───────────────────────────────────────────────────
class _KfDialog extends StatefulWidget {
  final Keyframe keyframe;
  final void Function(Keyframe) onSave;
  final VoidCallback onDelete;
  const _KfDialog(
      {required this.keyframe, required this.onSave, required this.onDelete});

  @override
  State<_KfDialog> createState() => _KfDialogState();
}

class _KfDialogState extends State<_KfDialog> {
  late final TextEditingController _tCtrl, _vCtrl;
  late InterpolationType _interp;

  @override
  void initState() {
    super.initState();
    _tCtrl =
        TextEditingController(text: widget.keyframe.time.toStringAsFixed(3));
    _vCtrl =
        TextEditingController(text: widget.keyframe.value.toStringAsFixed(3));
    _interp = widget.keyframe.interpolation;
  }

  @override
  void dispose() {
    _tCtrl.dispose();
    _vCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Keyframe'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
              child: TextField(
                  controller: _tCtrl,
                  decoration: const InputDecoration(labelText: 'Time (s)'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true))),
          const SizedBox(width: 8),
          Expanded(
              child: TextField(
                  controller: _vCtrl,
                  decoration: const InputDecoration(labelText: 'Value'),
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true, signed: true))),
        ]),
        const SizedBox(height: 12),
        DropdownButtonFormField<InterpolationType>(
          value: _interp,
          decoration: const InputDecoration(labelText: 'Easing'),
          dropdownColor: AppTheme.dialogBackground,
          items: InterpolationType.values
              .map((t) =>
                  DropdownMenuItem(value: t, child: Text(_easingLabel(t))))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _interp = v);
          },
        ),
        const SizedBox(height: 12),
        // Easing preview
        SizedBox(
            height: 56,
            child: CustomPaint(
              painter: _EasingPreview(interp: _interp),
              child: const SizedBox.expand(),
            )),
      ]),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            widget.onDelete();
          },
          style: TextButton.styleFrom(foregroundColor: AppTheme.error),
          child: const Text('Delete'),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final t = double.tryParse(_tCtrl.text);
            final v = double.tryParse(_vCtrl.text);
            if (t != null && v != null) {
              Navigator.pop(context);
              widget.onSave(widget.keyframe
                  .copyWith(time: t, value: v, interpolation: _interp));
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }

  String _easingLabel(InterpolationType t) {
    switch (t) {
      case InterpolationType.linear:
        return 'Linear';
      case InterpolationType.easeIn:
        return 'Ease In';
      case InterpolationType.easeOut:
        return 'Ease Out';
      case InterpolationType.easeInOut:
        return 'Ease In/Out';
      case InterpolationType.step:
        return 'Hold (step)';
    }
  }
}

class _EasingPreview extends CustomPainter {
  final InterpolationType interp;
  const _EasingPreview({required this.interp});

  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawRect(Rect.fromLTWH(0, 0, s.width, s.height),
        Paint()..color = const Color(0xFF1A1A1A));
    final path = Path();
    for (var i = 0; i <= 60; i++) {
      final t = i / 60.0;
      final et = _ease(t);
      final x = t * s.width;
      final y = s.height - et * (s.height - 8) - 4;
      if (i == 0)
        path.moveTo(x, y);
      else
        path.lineTo(x, y);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = AppTheme.primary
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke);
    for (final pt in [Offset(0, s.height - 4), Offset(s.width, 4)]) {
      canvas.drawCircle(pt, 3, Paint()..color = AppTheme.primary);
    }
  }

  double _ease(double t) {
    switch (interp) {
      case InterpolationType.linear:
        return t;
      case InterpolationType.easeIn:
        return t * t;
      case InterpolationType.easeOut:
        return 1 - (1 - t) * (1 - t);
      case InterpolationType.easeInOut:
        return t < 0.5 ? 2 * t * t : 1 - math.pow(-2 * t + 2, 2) / 2;
      case InterpolationType.step:
        return t < 1.0 ? 0.0 : 1.0;
    }
  }

  @override
  bool shouldRepaint(_EasingPreview old) => old.interp != interp;
}

// ── Diamond painter ────────────────────────────────────────────────────────
class _DiamondPainter extends CustomPainter {
  final bool isSelected;
  final InterpolationType interp;
  const _DiamondPainter({required this.isSelected, required this.interp});

  @override
  void paint(Canvas canvas, Size s) {
    final cx = s.width / 2, cy = s.height / 2, r = s.width / 2 - 1;
    final path = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r, cy)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r, cy)
      ..close();
    canvas.drawPath(path,
        Paint()..color = isSelected ? AppTheme.primary : _kfColor(interp));
    if (isSelected) {
      canvas.drawPath(
          path,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    }
  }

  Color _kfColor(InterpolationType t) {
    switch (t) {
      case InterpolationType.step:
        return const Color(0xFFFF7043);
      case InterpolationType.linear:
        return const Color(0xFFBDBDBD);
      default:
        return const Color(0xFF7CB3D8);
    }
  }

  @override
  bool shouldRepaint(_DiamondPainter old) =>
      old.isSelected != isSelected || old.interp != interp;
}

// ── Marker painter ─────────────────────────────────────────────────────────
class _MarkerPainter extends CustomPainter {
  final Color color;
  const _MarkerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size s) {
    final p = Path()
      ..moveTo(s.width / 2, s.height)
      ..lineTo(0, s.height * 0.4)
      ..lineTo(0, 0)
      ..lineTo(s.width, 0)
      ..lineTo(s.width, s.height * 0.4)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
    canvas.drawPath(
        p,
        Paint()
          ..color = Colors.black26
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5);
  }

  @override
  bool shouldRepaint(_MarkerPainter old) => old.color != color;
}

// ── Small reusable widgets ─────────────────────────────────────────────────
class _TBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;

  const _TBtn(
      {required this.icon, required this.onPressed, this.tooltip, this.color});

  @override
  Widget build(BuildContext context) {
    final btn = InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
          width: 26,
          height: 26,
          child: Icon(icon,
              size: 16,
              color: onPressed == null
                  ? AppTheme.textDisabled
                  : (color ?? AppTheme.textSecondary))),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: btn) : btn;
  }
}

class _TToggle extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onPressed;
  final String? tooltip;

  const _TToggle(
      {required this.icon,
      required this.active,
      required this.onPressed,
      this.tooltip});

  @override
  Widget build(BuildContext context) {
    final btn = InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(3),
      child: Container(
        width: 26,
        height: 24,
        decoration: BoxDecoration(
          color: active
              ? AppTheme.primary.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
          border: active
              ? Border.all(color: AppTheme.primary.withValues(alpha: 0.4))
              : null,
        ),
        child: Icon(icon,
            size: 15,
            color: active ? AppTheme.primary : AppTheme.textSecondary),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: btn) : btn;
  }
}

class _SpeedPicker extends StatelessWidget {
  final double speed;
  final void Function(double) onChanged;
  const _SpeedPicker({required this.speed, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Playback speed',
      child: DropdownButton<double>(
        value:
            [0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0].contains(speed) ? speed : 1.0,
        underline: const SizedBox(),
        isDense: true,
        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        dropdownColor: AppTheme.surface,
        items: [0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0]
            .map((s) => DropdownMenuItem(
                value: s, child: Text(s == 1.0 ? '1×' : '${s}×')))
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

class _FpsPicker extends StatelessWidget {
  final double fps;
  final void Function(double) onChanged;
  const _FpsPicker({required this.fps, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final valid = [12.0, 24.0, 25.0, 30.0, 60.0];
    return Tooltip(
      message: 'Frame rate',
      child: DropdownButton<double>(
        value: valid.contains(fps) ? fps : 24.0,
        underline: const SizedBox(),
        isDense: true,
        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        dropdownColor: AppTheme.surface,
        items: valid
            .map((f) =>
                DropdownMenuItem(value: f, child: Text('${f.toInt()} fps')))
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

// ── Timecode formatter ────────────────────────────────────────────────────
String _tc(double seconds, double fps) {
  final fi = fps.round().clamp(1, 9999);
  final totalF = (seconds * fi).round();
  final fpMin = fi * 60;
  final m = totalF ~/ fpMin;
  final s = (totalF % fpMin) ~/ fi;
  final f = totalF % fi;
  return '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')}:'
      '${f.toString().padLeft(2, '0')}';
}

// ── Extension for null-safe list search ───────────────────────────────────
extension _ListX<T> on List<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }

  T? lastWhereOrNull(bool Function(T) test) {
    T? result;
    for (final e in this) {
      if (test(e)) result = e;
    }
    return result;
  }
}
