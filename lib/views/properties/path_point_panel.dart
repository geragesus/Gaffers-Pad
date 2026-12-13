import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/actor_path.dart';
import '../../models/scene_objects/actor_pose.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

/// Свойства точки маршрута актёра (Этап 4): позиция, время, пауза, поворот.
class PathPointPropertiesPanel extends ConsumerStatefulWidget {
  final String actorId;
  final String pointId;

  const PathPointPropertiesPanel({
    super.key,
    required this.actorId,
    required this.pointId,
  });

  @override
  ConsumerState<PathPointPropertiesPanel> createState() =>
      _PathPointPropertiesPanelState();
}

class _PathPointPropertiesPanelState
    extends ConsumerState<PathPointPropertiesPanel> {
  late final TextEditingController _xCtrl;
  late final TextEditingController _yCtrl;
  late final TextEditingController _timeCtrl;
  String? _syncedPointId;
  int? _syncedKey;

  @override
  void initState() {
    super.initState();
    _xCtrl = TextEditingController();
    _yCtrl = TextEditingController();
    _timeCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  void _applyPoints(List<PathPoint> pts, {required bool retime}) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.upsertActorPath(ActorPath(
            actorId: widget.actorId,
            points: retime ? retimePoints(pts) : pts,
          )),
        );
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    final path = scene.pathForActor(widget.actorId);
    if (path == null) return const SizedBox.shrink();
    final idx = path.points.indexWhere((p) => p.id == widget.pointId);
    if (idx < 0) return const SizedBox.shrink();
    final point = path.points[idx];

    final syncKey = Object.hash(point.x, point.y, point.time);
    if (_syncedPointId != point.id || _syncedKey != syncKey) {
      _syncedPointId = point.id;
      _syncedKey = syncKey;
      _xCtrl.text = point.x.toStringAsFixed(2);
      _yCtrl.text = point.y.toStringAsFixed(2);
      _timeCtrl.text = point.time.toStringAsFixed(2);
    }

    final actorName = scene.actors
        .firstWhere((a) => a.id == widget.actorId,
            orElse: () => scene.actors.first)
        .name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Точка маршрута: $actorName',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: _numField('X, м', _xCtrl, () {
            final v = double.tryParse(_xCtrl.text.replaceAll(',', '.'));
            if (v == null) return;
            _applyPoints(
                [for (final p in path.points) if (p.id == point.id) p.copyWith(x: v) else p],
                retime: true);
          })),
          const SizedBox(width: 8),
          Expanded(
              child: _numField('Y, м', _yCtrl, () {
            final v = double.tryParse(_yCtrl.text.replaceAll(',', '.'));
            if (v == null) return;
            _applyPoints(
                [for (final p in path.points) if (p.id == point.id) p.copyWith(y: v) else p],
                retime: true);
          })),
        ]),
        const SizedBox(height: 8),
        _numField('Время прибытия, с', _timeCtrl, () {
          final v = double.tryParse(_timeCtrl.text.replaceAll(',', '.'));
          if (v == null) return;
          final delta = v - point.time;
          if (delta == 0) return;
          // Сдвигаем эту и последующие точки на ту же дельту (паузы сохраняются).
          var past = false;
          final pts = <PathPoint>[];
          for (final p in path.points) {
            if (p.id == point.id) past = true;
            pts.add(past
                ? p.copyWith(time: (p.time + delta).clamp(0.0, 3600.0))
                : p);
          }
          _applyPoints(pts, retime: false);
        }),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Пауза после точки',
                style:
                    TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
            Text('${point.pauseAfter.toStringAsFixed(1)} с',
                style: const TextStyle(fontSize: 12)),
          ],
        ),
        Slider(
          value: point.pauseAfter.clamp(0, 10),
          min: 0,
          max: 10,
          divisions: 20,
          onChangeStart: (_) => ref
              .read(undoManagerProvider.notifier)
              .recordAction(ref.read(sceneControllerProvider)),
          onChanged: (v) {
            ref.read(sceneControllerProvider.notifier).update((s) =>
                s.upsertActorPath(ActorPath(
                  actorId: widget.actorId,
                  points: retimePoints([
                    for (final p in path.points)
                      if (p.id == point.id) p.copyWith(pauseAfter: v) else p,
                  ]),
                )));
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title:
              const Text('Направление взгляда задано', style: TextStyle(fontSize: 12)),
          subtitle: const Text('Выключено — смотрит по ходу движения',
              style: TextStyle(fontSize: 11, color: AppTheme.textDisabled)),
          value: point.rotation != null,
          onChanged: (v) {
            final rot = v
                ? (sampleActorPath(path, point.time)?.rotation ?? 0)
                : null;
            _applyPoints([
              for (final p in path.points)
                if (p.id == point.id)
                  v
                      ? p.copyWith(rotation: normalizeDeg(rot!))
                      : p.copyWith(clearRotation: true)
                else
                  p,
            ], retime: false);
          },
        ),
        // Слайдер поворота всегда виден: движение ползунка задаёт явный поворот точки.
        Builder(builder: (ctx) {
          final effective = point.rotation ??
              sampleActorPath(path, point.time)?.rotation ??
              0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Поворот взгляда',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textDisabled)),
                  Text('${normalizeDeg(effective).toStringAsFixed(0)}°',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: normalizeDeg(effective),
                min: 0,
                max: 360,
                divisions: 72,
                onChangeStart: (_) => ref
                    .read(undoManagerProvider.notifier)
                    .recordAction(ref.read(sceneControllerProvider)),
                onChanged: (v) {
                  ref.read(sceneControllerProvider.notifier).update((s) =>
                      s.upsertActorPath(ActorPath(
                        actorId: widget.actorId,
                        points: [
                          for (final p in path.points)
                            if (p.id == point.id)
                              p.copyWith(rotation: normalizeDeg(v))
                            else
                              p,
                        ],
                      )));
                },
              ),
            ],
          );
        }),
        // Поза точки (R6): пресеты и ползунки суставов.
        const SizedBox(height: 12),
        const Text('Поза',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (label, preset) in [
              ('Стоит', 'neutral'),
              ('Сидит', 'sit'),
              ('Лежит', 'lie'),
              ('Указывает', 'point'),
              ('Держит', 'hold'),
            ])
              OutlinedButton(
                onPressed: () {
                  ref
                      .read(undoManagerProvider.notifier)
                      .recordAction(ref.read(sceneControllerProvider));
                  _applyPoints([
                    for (final p in path.points)
                      p.id == point.id
                          ? p.copyWith(
                              pose: ActorPose.preset(preset),
                              clearPose: preset == 'neutral')
                          : p,
                  ], retime: false);
                },
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
                child: Text(label, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(builder: (ctx) {
          final pose = point.pose ?? ActorPose.neutral;
          void setField(ActorPose Function(ActorPose) apply) {
            final nextPose = apply(pose).clamped();
            ref.read(sceneControllerProvider.notifier).update((s) =>
                s.upsertActorPath(ActorPath(
                  actorId: widget.actorId,
                  points: [
                    for (final p in path.points)
                      p.id == point.id
                          ? p.copyWith(
                              pose: nextPose.isNeutral ? null : nextPose,
                              clearPose: nextPose.isNeutral)
                          : p,
                  ],
                )));
          }

          Widget jointRow(String label, double value, double min, double max,
              ActorPose Function(ActorPose, double) setter) {
            return Row(
              children: [
                SizedBox(
                    width: 56,
                    child: Text(label,
                        style: const TextStyle(
                            fontSize: 11, color: AppTheme.textDisabled))),
                Expanded(
                  child: Slider(
                    value: value.clamp(min, max),
                    min: min,
                    max: max,
                    divisions: ((max - min) / 5).round().clamp(4, 72),
                    onChangeStart: (_) => ref
                        .read(undoManagerProvider.notifier)
                        .recordAction(ref.read(sceneControllerProvider)),
                    onChanged: (v) => setField((p) => setter(p, v)),
                  ),
                ),
                SizedBox(
                    width: 36,
                    child: Text('${value.round()}°',
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 11))),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              jointRow('Плечо L', pose.shoulderL, -60, 170,
                  (p, v) => p.copyWith(shoulderL: v)),
              jointRow('Плечо R', pose.shoulderR, -60, 170,
                  (p, v) => p.copyWith(shoulderR: v)),
              jointRow('Локоть L', pose.elbowL, 0, 145,
                  (p, v) => p.copyWith(elbowL: v)),
              jointRow('Локоть R', pose.elbowR, 0, 145,
                  (p, v) => p.copyWith(elbowR: v)),
              jointRow('Бедро L', pose.hipL, -30, 120,
                  (p, v) => p.copyWith(hipL: v)),
              jointRow('Бедро R', pose.hipR, -30, 120,
                  (p, v) => p.copyWith(hipR: v)),
              jointRow('Колено L', pose.kneeL, 0, 140,
                  (p, v) => p.copyWith(kneeL: v)),
              jointRow('Колено R', pose.kneeR, 0, 140,
                  (p, v) => p.copyWith(kneeR: v)),
              jointRow('Голова ↕', pose.headPitch, -35, 45,
                  (p, v) => p.copyWith(headPitch: v)),
              jointRow('Голова ↔', pose.headYaw, -70, 70,
                  (p, v) => p.copyWith(headYaw: v)),
              jointRow('Торс', pose.torsoPitch, -20, 45,
                  (p, v) => p.copyWith(torsoPitch: v)),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () {
                      ref
                          .read(undoManagerProvider.notifier)
                          .recordAction(ref.read(sceneControllerProvider));
                      setField((p) => p.mirrored());
                    },
                    icon: const Icon(Icons.flip_camera_ios_outlined, size: 15),
                    label: const Text('Зеркало',
                        style: TextStyle(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () {
                      ref
                          .read(undoManagerProvider.notifier)
                          .recordAction(ref.read(sceneControllerProvider));
                      _applyPoints([
                        for (final p in path.points)
                          p.id == point.id ? p.copyWith(clearPose: true) : p,
                      ], retime: false);
                    },
                    child: const Text('Сброс позы',
                        style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          );
        }),
        const SizedBox(height: 8),
        // Кривая отрезка к следующей точке и его скорость (R3).
        DropdownButtonFormField<String>(
          value: point.segmentMode,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Кривая отрезка дальше',
            labelStyle:
                TextStyle(fontSize: 11, color: AppTheme.textDisabled),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFF1A1A1A),
          ),
          items: const [
            DropdownMenuItem(
                value: actorSegmentSmooth,
                child: Text('Плавно сквозь точки')),
            DropdownMenuItem(
                value: actorSegmentLinear, child: Text('Линейно')),
            DropdownMenuItem(
                value: actorSegmentEaseEnds,
                child: Text('С замедлением на концах')),
          ],
          onChanged: idx >= path.points.length - 1
              ? null
              : (v) {
                  if (v == null) return;
                  _applyPoints([
                    for (final p in path.points)
                      p.id == point.id ? p.copyWith(segmentMode: v) : p,
                  ], retime: false);
                },
        ),
        if (idx < path.points.length - 1) ...[
          const SizedBox(height: 8),
          Text(
              'Скорость отрезка: ${segmentSpeed(path.points, idx).toStringAsFixed(2)} м/с',
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 6),
          TextFormField(
            key: ValueKey(
                '${point.id}-speed-${segmentSpeed(path.points, idx)}'),
            initialValue: segmentSpeed(path.points, idx).toStringAsFixed(2),
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Задать скорость, м/с',
              suffixText: 'м/с',
              labelStyle:
                  TextStyle(fontSize: 11, color: AppTheme.textDisabled),
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(),
            ),
            onFieldSubmitted: (v) {
              final speed = double.tryParse(v.replaceAll(',', '.')) ?? 0;
              if (speed <= 0) return;
              _applyPoints(setSegmentSpeed(path.points, idx, speed),
                  retime: false);
            },
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref.read(sceneControllerProvider.notifier).setState(
                    deleteSelectedObjects(before, [
                      SelectedObject(
                          id: point.id,
                          type: SelectionType.pathPoint,
                          index: idx),
                    ]),
                  );
              ref.read(selectionControllerProvider.notifier).clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить точку'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }

  Widget _numField(String label, TextEditingController ctrl, VoidCallback apply) {
    return TextField(
      controller: ctrl,
      onSubmitted: (_) => apply(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 12),
      decoration: InputDecoration(
        labelText: label,
        labelStyle:
            const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      ),
    );
  }
}
