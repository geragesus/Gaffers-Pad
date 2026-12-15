import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/project/camera_point.dart';
import '../../models/project/shot.dart';
import '../../models/geometry/point3d.dart';
import '../../models/scene_objects/camera.dart';
import '../../services/camera_path.dart';
import '../../services/light_delta_service.dart';
import '../../services/mise_playback.dart';
import '../../services/scene_controller.dart';
import '../../services/shot_controller.dart';
import '../../theme/app_theme.dart';

/// Свойства кадра (Шаг 2): номер, крупность, описание, тайминг на таймлайне
/// мизансцены, формат. Правки — через ShotController.updateShot (undo-able).
class ShotPropertiesPanel extends ConsumerStatefulWidget {
  final String shotId;

  const ShotPropertiesPanel({super.key, required this.shotId});

  @override
  ConsumerState<ShotPropertiesPanel> createState() => _ShotPropertiesPanelState();
}

class _ShotPropertiesPanelState extends ConsumerState<ShotPropertiesPanel> {
  late final TextEditingController _numberCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _startCtrl;
  late final TextEditingController _durationCtrl;
  late final TextEditingController _camXC;
  late final TextEditingController _camYC;
  late final TextEditingController _camZC;
  late final TextEditingController _yawC;
  late final TextEditingController _tiltC;
  late final TextEditingController _focalC;
  late final TextEditingController _apertureC;
  late final TextEditingController _shutterC;
  late final TextEditingController _isoC;
  String? _syncedId;
  String? _syncedCamId;

  @override
  void initState() {
    super.initState();
    _numberCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _startCtrl = TextEditingController();
    _durationCtrl = TextEditingController();
    _camXC = TextEditingController();
    _camYC = TextEditingController();
    _camZC = TextEditingController();
    _yawC = TextEditingController();
    _tiltC = TextEditingController();
    _focalC = TextEditingController();
    _apertureC = TextEditingController();
    _shutterC = TextEditingController();
    _isoC = TextEditingController();
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _descCtrl.dispose();
    _startCtrl.dispose();
    _durationCtrl.dispose();
    _camXC.dispose();
    _camYC.dispose();
    _camZC.dispose();
    _yawC.dispose();
    _tiltC.dispose();
    _focalC.dispose();
    _apertureC.dispose();
    _shutterC.dispose();
    _isoC.dispose();
    super.dispose();
  }

  void _sync(Shot shot) {
    if (_syncedId == shot.id &&
        _numberCtrl.text == shot.number &&
        _descCtrl.text == shot.description) {
      return;
    }
    _syncedId = shot.id;
    _numberCtrl.text = shot.number;
    _descCtrl.text = shot.description;
    _startCtrl.text = shot.miseStart.toStringAsFixed(1);
    _durationCtrl.text = shot.durationSeconds.toStringAsFixed(1);
    final cam = shot.sceneState.cameras.firstOrNull;
    final camKey = cam == null
        ? 'none'
        : '${cam.id}|${cam.position.x}|${cam.position.y}|${cam.position.z}|${cam.rotation}|${cam.tilt}|${cam.focalLength}';
    if (_syncedCamId != camKey) {
      _syncedCamId = camKey;
      if (cam != null) {
        _camXC.text = cam.position.x.toStringAsFixed(2);
        _camYC.text = cam.position.y.toStringAsFixed(2);
        _camZC.text = cam.position.z.toStringAsFixed(2);
        _yawC.text = cam.rotation.toStringAsFixed(0);
        _tiltC.text = cam.tilt.toStringAsFixed(0);
        _focalC.text = cam.focalLength.toStringAsFixed(0);
        _apertureC.text = cam.aperture.toStringAsFixed(1);
        _shutterC.text = cam.shutterAngle.toStringAsFixed(0);
        _isoC.text = cam.iso.toString();
      }
    }
  }

  double _num(TextEditingController c, double fallback) =>
      double.tryParse(c.text.replaceAll(',', '.')) ?? fallback;

  void _applyCamera(Shot shot) {
    final cam = shot.sceneState.cameras.firstOrNull;
    if (cam == null) return;
    final updated = cam.copyWith(
      position: Point3D(
        _num(_camXC, cam.position.x),
        _num(_camYC, cam.position.y),
        _num(_camZC, cam.position.z),
      ),
      rotation: _num(_yawC, cam.rotation),
      tilt: _num(_tiltC, cam.tilt),
      focalLength: _num(_focalC, cam.focalLength).clamp(8, 300),
      aperture: _num(_apertureC, cam.aperture).clamp(0.7, 22),
      shutterAngle: _num(_shutterC, cam.shutterAngle).clamp(10, 360),
      iso: _num(_isoC, cam.iso.toDouble()).round().clamp(50, 102400),
    );
    ref.read(shotControllerProvider.notifier).updateShot(
          shot.id,
          (s) => s.copyWith(
            sceneState: s.sceneState.copyWith(
              cameras: [
                for (final c in s.sceneState.cameras)
                  c.id == cam.id ? updated : c,
              ],
            ),
          ),
        );
  }

  void _applyMeta(Shot shot) {
    final number = _numberCtrl.text.trim().isEmpty
        ? shot.number
        : _numberCtrl.text.trim();
    final start =
        double.tryParse(_startCtrl.text.replaceAll(',', '.')) ?? shot.miseStart;
    final dur = double.tryParse(_durationCtrl.text.replaceAll(',', '.')) ??
        shot.durationSeconds;
    ref.read(shotControllerProvider.notifier).updateShot(
          shot.id,
          (s) => s.copyWith(
            number: number,
            description: _descCtrl.text,
            miseStart: start.clamp(0, 3600),
            durationSeconds: dur.clamp(0.5, 600),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    Shot? shot;
    for (final scene in structure.scenes) {
      for (final s in scene.shots) {
        if (s.id == widget.shotId) shot = s;
      }
    }
    if (shot == null) return const SizedBox.shrink();
    _sync(shot);
    final current = shot;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Кадр',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        _field('Номер', _numberCtrl, () => _applyMeta(current)),
        const SizedBox(height: 8),
        DropdownButtonFormField<ShotType>(
          value: current.type,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Крупность',
            labelStyle:
                TextStyle(fontSize: 11, color: AppTheme.textDisabled),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFF1A1A1A),
          ),
          items: [
            for (final t in ShotType.values)
              DropdownMenuItem(value: t, child: Text(t.labelRu)),
          ],
          onChanged: (v) {
            if (v == null) return;
            ref
                .read(shotControllerProvider.notifier)
                .updateShot(current.id, (s) => s.copyWith(type: v));
          },
        ),
        const SizedBox(height: 8),
        _field('Описание', _descCtrl, () => _applyMeta(current), lines: 3),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: _numField(
                  'Начало, с', _startCtrl, () => _applyMeta(current))),
          const SizedBox(width: 8),
          Expanded(
              child: _numField(
                  'Длительность, с', _durationCtrl, () => _applyMeta(current))),
        ]),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: current.format,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Формат',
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
            DropdownMenuItem(value: '16:9', child: Text('16:9')),
            DropdownMenuItem(value: '2.39:1', child: Text('2.39:1')),
            DropdownMenuItem(value: '1.85:1', child: Text('1.85:1')),
            DropdownMenuItem(value: '4:3', child: Text('4:3')),
            DropdownMenuItem(value: '9:16', child: Text('9:16')),
            DropdownMenuItem(value: '1:1', child: Text('1:1')),
          ],
          onChanged: (v) {
            if (v == null) return;
            ref
                .read(shotControllerProvider.notifier)
                .updateShot(current.id, (s) => s.copyWith(format: v));
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('shot-fmt-custom-${current.id}-${current.format}'),
          initialValue: current.format,
          style: const TextStyle(fontSize: 12.5),
          decoration: const InputDecoration(
            labelText: 'Свой формат (2.39:1 или 2.0)',
            labelStyle:
                TextStyle(fontSize: 11, color: AppTheme.textDisabled),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(),
          ),
          onFieldSubmitted: (v) {
            final t = v.trim();
            if (t.isEmpty) return;
            final stored =
                t.contains(':') ? t : '${double.tryParse(t) ?? 16}:1';
            ref
                .read(shotControllerProvider.notifier)
                .updateShot(current.id, (s) => s.copyWith(format: stored));
          },
        ),
        const SizedBox(height: 16),
        const Text('Способ съёмки',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: current.support,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Способ',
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
            DropdownMenuItem(value: shotSupportTripod, child: Text('Штатив')),
            DropdownMenuItem(value: shotSupportHandheld, child: Text('С рук')),
            DropdownMenuItem(
                value: shotSupportStabilizer, child: Text('Стабилизатор')),
            DropdownMenuItem(value: shotSupportSlider, child: Text('Слайдер')),
            DropdownMenuItem(value: shotSupportDolly, child: Text('Тележка')),
            DropdownMenuItem(value: shotSupportCrane, child: Text('Кран')),
          ],
          onChanged: (v) {
            if (v == null) return;
            ref
                .read(shotControllerProvider.notifier)
                .updateShot(current.id, (s) => s.copyWith(support: v));
          },
        ),
        if (current.support == shotSupportSlider) ...[
          const SizedBox(height: 8),
          TextField(
            controller: TextEditingController(
                text: current.sliderLength.toStringAsFixed(1)),
            onSubmitted: (v) {
              final parsed =
                  double.tryParse(v.replaceAll(',', '.')) ?? current.sliderLength;
              ref.read(shotControllerProvider.notifier).updateShot(
                  current.id,
                  (s) => s.copyWith(
                      sliderLength: parsed.clamp(0.2, 20).toDouble()));
            },
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Длина слайдера, м',
              labelStyle:
                  TextStyle(fontSize: 11, color: AppTheme.textDisabled),
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(),
            ),
          ),
        ],
        if (current.support == shotSupportCrane) ...[
          const SizedBox(height: 8),
          TextField(
            controller: TextEditingController(
                text: current.craneMaxHeight.toStringAsFixed(1)),
            onSubmitted: (v) {
              final parsed = double.tryParse(v.replaceAll(',', '.')) ??
                  current.craneMaxHeight;
              ref.read(shotControllerProvider.notifier).updateShot(
                  current.id,
                  (s) => s.copyWith(
                      craneMaxHeight: parsed.clamp(1, 30).toDouble()));
            },
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Макс. высота крана, м',
              labelStyle:
                  TextStyle(fontSize: 11, color: AppTheme.textDisabled),
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              border: OutlineInputBorder(),
            ),
          ),
        ],
        Builder(builder: (ctx) {
          final warnings = validateCameraSupport(
            current.cameraPoints,
            current.support,
            sliderLength: current.sliderLength,
            craneMaxHeight: current.craneMaxHeight,
          );
          if (warnings.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    const Icon(Icons.warning_amber,
                        size: 15, color: Color(0xFFFFD54F)),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(w,
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFFFFD54F)))),
                  ]),
                ),
            ],
          );
        }),
        const SizedBox(height: 16),
        const Text('Точки камеры',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: () {
            final cam = current.sceneState.cameras.firstOrNull ??
                ref.read(sceneControllerProvider).cameras.firstOrNull;
            final t = (ref.read(misePlaybackProvider).time -
                    current.miseStart)
                .clamp(0.0, 3600.0);
            final point = CameraPoint(
              id: const Uuid().v4(),
              time: t,
              x: cam?.position.x ?? 2.5,
              y: cam?.position.y ?? 3.5,
              height: cam?.position.z ?? 1.55,
              yaw: cam?.rotation ?? 180,
              tilt: cam?.tilt ?? 0,
              focalLength: cam?.focalLength ?? 35,
            );
            ref.read(shotControllerProvider.notifier).updateShot(
                  current.id,
                  (s) {
                    final pts = [...s.cameraPoints, point]
                      ..sort((a, b) => a.time.compareTo(b.time));
                    return s.copyWith(cameraPoints: pts);
                  },
                );
          },
          icon: const Icon(Icons.add_location_alt_outlined, size: 16),
          label: const Text('Добавить точку в текущий момент'),
        ),
        const SizedBox(height: 6),
        if (current.cameraPoints.isEmpty)
          const Text('Точек нет: камера статична по камере кадра.',
              style: TextStyle(fontSize: 12, color: AppTheme.textDisabled))
        else
          for (var i = 0; i < current.cameraPoints.length; i++)
            _pointRow(current, i),
        const SizedBox(height: 16),
        const Text('Камера кадра',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (current.sceneState.cameras.isEmpty)
          OutlinedButton(
            onPressed: () {
              final live = ref.read(sceneControllerProvider);
              final cam = live.cameras.firstOrNull ??
                  Camera(
                    id: 'cam-${current.id}',
                    name: 'Камера кадра',
                    position: const Point3D(2.5, 3.5, 1.55),
                    rotation: 180,
                    focalLength: 35,
                  );
              ref.read(shotControllerProvider.notifier).updateShot(
                    current.id,
                    (s) => s.copyWith(
                      sceneState:
                          s.sceneState.copyWith(cameras: [cam]),
                    ),
                  );
            },
            child: const Text('Взять камеру из сцены'),
          )
        else ...[
          Builder(builder: (ctx) {
            final cam = current.sceneState.cameras.first;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'H ${cam.fieldOfView.toStringAsFixed(1)}° · V ${cam.verticalFieldOfView.toStringAsFixed(1)}° · D ${cam.diagonalFieldOfView.toStringAsFixed(1)}°',
                    style: const TextStyle(
                        fontSize: 12, color: AppTheme.primaryBright)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _numField(
                          'X, м', _camXC, () => _applyCamera(current))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField(
                          'Y, м', _camYC, () => _applyCamera(current))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField('Высота, м', _camZC,
                          () => _applyCamera(current))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _numField('Поворот, °', _yawC,
                          () => _applyCamera(current))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField('Наклон вниз, °', _tiltC,
                          () => _applyCamera(current))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _numField('Фокусное, мм', _focalC,
                          () => _applyCamera(current))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField(
                          'Диафрагма, f/', _apertureC, () => _applyCamera(current))),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                      child: _numField('Выдержка, угол °', _shutterC,
                          () => _applyCamera(current))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField(
                          'ISO', _isoC, () => _applyCamera(current))),
                ]),
                const SizedBox(height: 8),
                DropdownButtonFormField<SensorSize>(
                  value: cam.sensorSize,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Сенсор',
                    labelStyle: TextStyle(
                        fontSize: 11, color: AppTheme.textDisabled),
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    border: OutlineInputBorder(),
                    filled: true,
                    fillColor: Color(0xFF1A1A1A),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: SensorSize.fullFrame,
                        child: Text('Полный кадр 36×24')),
                    DropdownMenuItem(
                        value: SensorSize.super35,
                        child: Text('Super 35')),
                    DropdownMenuItem(
                        value: SensorSize.apsc, child: Text('APS-C')),
                    DropdownMenuItem(
                        value: SensorSize.mft, child: Text('MFT')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    ref.read(shotControllerProvider.notifier).updateShot(
                          current.id,
                          (s) => s.copyWith(
                            sceneState: s.sceneState.copyWith(cameras: [
                              for (final c in s.sceneState.cameras)
                                c.id == cam.id
                                    ? c.copyWith(sensorSize: v)
                                    : c,
                            ]),
                          ),
                        );
                  },
                ),
              ],
            );
          }),
        ],
        _lightSection(current, structure),
      ],
    );
  }

  /// Свет кадра (Фаза 4, шаг 12): дельта от базовой схемы, сравнение,
  /// копирование между кадрами, сброс и перебазирование. Все действия —
  /// через ShotController, одним шагом undo каждое.
  Widget _lightSection(Shot shot, ProjectStructure structure) {
    final delta = shot.lightingOverride;
    final counts = lightDeltaCounts(delta);
    final hasDelta = !lightDeltaIsEmpty(delta);
    final isCurrent = structure.currentShotId == shot.id;
    final others = <({SceneItem scene, Shot shot})>[
      for (final sc in structure.scenes)
        for (final s in sc.shots)
          if (s.id != shot.id) (scene: sc, shot: s),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('Свет кадра',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(
          hasDelta
              ? 'Отличий от базовой схемы: добавлено ${counts.added}, '
                  'изменено ${counts.changed}, удалено ${counts.removed}.'
              : 'Кадр использует базовую схему.',
          style: const TextStyle(fontSize: 12, color: AppTheme.textDisabled),
        ),
        if (isCurrent)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text(
                'Правки живой сцены попадут в дельту кадра при переключении кадра.',
                style:
                    TextStyle(fontSize: 11, color: AppTheme.textDisabled)),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: hasDelta ? () => _showLightCompare(shot, structure) : null,
              icon: const Icon(Icons.compare_arrows_outlined, size: 15),
              label: const Text('Сравнить с базой'),
            ),
            PopupMenuButton<String>(
              enabled: others.isNotEmpty,
              tooltip: 'Копировать свет из кадра',
              itemBuilder: (_) => [
                for (final o in others)
                  PopupMenuItem(
                    value: o.shot.id,
                    child: Text('Кадр ${o.shot.number} — ${o.scene.name}'),
                  ),
              ],
              onSelected: (fromId) => ref
                  .read(shotControllerProvider.notifier)
                  .copyLightingToShot(fromId, shot.id),
              child: const Chip(
                avatar: Icon(Icons.copy_all_outlined, size: 15),
                label: Text('Копировать свет из кадра…'),
              ),
            ),
            OutlinedButton.icon(
              onPressed: hasDelta ? () => _confirmLightReset(shot) : null,
              icon: const Icon(Icons.restart_alt_outlined, size: 15),
              label: const Text('Сбросить к базовой схеме'),
            ),
            OutlinedButton.icon(
              onPressed: () => _confirmLightRebase(shot),
              icon: const Icon(Icons.bookmark_add_outlined, size: 15),
              label: const Text('Текущую схему — в базовую'),
            ),
          ],
        ),
      ],
    );
  }

  void _showLightCompare(Shot shot, ProjectStructure structure) {
    final lines = describeLightDelta(
        structure.baseLightingFixtures, shot.lightingOverride);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Свет кадра ${shot.number} — отличия от базы'),
        content: SizedBox(
          width: 460,
          child: lines.isEmpty
              ? const Text('Отличий нет: кадр использует базовую схему.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $line'),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Понятно')),
        ],
      ),
    );
  }

  Future<void> _confirmLightReset(Shot shot) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Сбросить свет кадра ${shot.number}?'),
        content: const Text(
            'Это действие отменит Ctrl+Z. Схема кадра станет базовой.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Сбросить')),
        ],
      ),
    );
    if (ok == true) {
      ref.read(shotControllerProvider.notifier).resetShotLightingToBase(shot.id);
    }
  }

  Future<void> _confirmLightRebase(Shot shot) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сделать схему этого кадра базовой?'),
        content: const Text(
            'Дельты всех кадров будут пересчитаны от новой базы, '
            'снимки кадров не изменятся. Отмена — одним Ctrl+Z.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Сделать базовой')),
        ],
      ),
    );
    if (ok == true) {
      ref.read(shotControllerProvider.notifier).setBaseLightingFromShot(shot.id);
    }
  }

  Widget _pointRow(Shot shot, int index) {
    final point = shot.cameraPoints[index];
    final hasNext = index < shot.cameraPoints.length - 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Text('${index + 1}',
                style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            flex: 2,
            child: TextFormField(
              key: ValueKey('${point.id}-${point.time}'),
              initialValue: point.time.toStringAsFixed(1),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                labelText: 'Время кадра, с',
                labelStyle:
                    TextStyle(fontSize: 11, color: AppTheme.textDisabled),
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                border: OutlineInputBorder(),
              ),
              onFieldSubmitted: (v) {
                final parsed =
                    double.tryParse(v.replaceAll(',', '.')) ?? point.time;
                ref.read(shotControllerProvider.notifier).updateShot(
                      shot.id,
                      (s) {
                        final pts = [
                          for (final e in s.cameraPoints)
                            e.id == point.id
                                ? e.copyWith(time: parsed.clamp(0, 3600).toDouble())
                                : e,
                        ]..sort((a, b) => a.time.compareTo(b.time));
                        return s.copyWith(cameraPoints: pts);
                      },
                    );
              },
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              value: point.segmentMode,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Отрезок',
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
                    value: camSegmentSmooth,
                    child: Text('Плавно сквозь точки')),
                DropdownMenuItem(
                    value: camSegmentLinear, child: Text('Линейно')),
                DropdownMenuItem(
                    value: camSegmentEaseEnds,
                    child: Text('С замедлением на концах')),
              ],
              onChanged: !hasNext
                  ? null
                  : (v) {
                      if (v == null) return;
                      ref.read(shotControllerProvider.notifier).updateShot(
                            shot.id,
                            (s) => s.copyWith(cameraPoints: [
                              for (final e in s.cameraPoints)
                                e.id == point.id
                                    ? e.copyWith(segmentMode: v)
                                    : e,
                            ]),
                          );
                    },
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 17),
            tooltip: 'Удалить точку',
            onPressed: () {
              ref.read(shotControllerProvider.notifier).updateShot(
                    shot.id,
                    (s) => s.copyWith(cameraPoints: [
                      for (final e in s.cameraPoints)
                        if (e.id != point.id) e,
                    ]),
                  );
            },
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController ctrl, VoidCallback apply,
      {int lines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: lines,
      onSubmitted: (_) => apply(),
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

  Widget _numField(
      String label, TextEditingController ctrl, VoidCallback apply) {
    return _field(label, ctrl, apply);
  }
}
