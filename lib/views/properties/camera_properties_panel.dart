import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/camera.dart';
import '../../models/scene_objects/lens.dart';
import '../../services/auto_keyframe_service.dart';
import '../../services/lens_service.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';

/// Панель свойств камеры с выбором объектива, поворотом и параметрами съёмки.
///
/// Реализует требования 6.1–6.7, 37.1–37.5, 41.1, 41.2.
class CameraPropertiesPanel extends ConsumerStatefulWidget {
  final int cameraIndex;

  const CameraPropertiesPanel({super.key, required this.cameraIndex});

  @override
  ConsumerState<CameraPropertiesPanel> createState() =>
      _CameraPropertiesPanelState();
}

class _CameraPropertiesPanelState extends ConsumerState<CameraPropertiesPanel> {
  late TextEditingController _nameCtrl;
  late TextEditingController _xCtrl;
  late TextEditingController _yCtrl;
  late TextEditingController _rotCtrl;
  late TextEditingController _focalCtrl;
  late TextEditingController _apertureCtrl;
  late TextEditingController _isoCtrl;

  Camera? _lastCamera;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _xCtrl = TextEditingController();
    _yCtrl = TextEditingController();
    _rotCtrl = TextEditingController();
    _focalCtrl = TextEditingController();
    _apertureCtrl = TextEditingController();
    _isoCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _xCtrl.dispose();
    _yCtrl.dispose();
    _rotCtrl.dispose();
    _focalCtrl.dispose();
    _apertureCtrl.dispose();
    _isoCtrl.dispose();
    super.dispose();
  }

  void _syncFrom(Camera c) {
    if (_lastCamera == c) return;
    _lastCamera = c;
    _nameCtrl.text = c.name;
    _xCtrl.text = c.position.x.toStringAsFixed(2);
    _yCtrl.text = c.position.y.toStringAsFixed(2);
    _rotCtrl.text = c.rotation.toStringAsFixed(1);
    _focalCtrl.text = c.focalLength.toStringAsFixed(1);
    _apertureCtrl.text = c.aperture.toStringAsFixed(1);
    _isoCtrl.text = c.iso.toString();
  }

  void _apply(Camera current) {
    final x = double.tryParse(_xCtrl.text) ?? current.position.x;
    final y = double.tryParse(_yCtrl.text) ?? current.position.y;
    final rot = (double.tryParse(_rotCtrl.text) ?? current.rotation) % 360;
    final fl = (double.tryParse(_focalCtrl.text) ?? current.focalLength)
        .clamp(8.0, 1000.0);
    final ap = (double.tryParse(_apertureCtrl.text) ?? current.aperture)
        .clamp(0.7, 64.0);
    final iso = int.tryParse(_isoCtrl.text) ?? current.iso;
    final name =
        _nameCtrl.text.trim().isEmpty ? current.name : _nameCtrl.text.trim();

    final updated = current.copyWith(
      name: name,
      position: current.position.copyWith(x: x, y: y),
      rotation: rot,
      focalLength: fl,
      aperture: ap,
      iso: iso,
    );

    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateCameraAt(widget.cameraIndex, updated));

    // Auto-keyframe for changed properties - проверяем старые vs новые значения
    final autoKeyframe = ref.read(autoKeyframeServiceProvider);
    if ((current.position.x - x).abs() > 0.01) {
      autoKeyframe.onPropertyChanged(current.id, 'position.x', x);
    }
    if ((current.position.y - y).abs() > 0.01) {
      autoKeyframe.onPropertyChanged(current.id, 'position.y', y);
    }
    if ((current.rotation - rot).abs() > 0.1) {
      autoKeyframe.onPropertyChanged(current.id, 'rotation', rot);
    }
    if ((current.focalLength - fl).abs() > 0.1) {
      autoKeyframe.onPropertyChanged(current.id, 'focalLength', fl);
    }
    if ((current.aperture - ap).abs() > 0.1) {
      autoKeyframe.onPropertyChanged(current.id, 'aperture', ap);
    }
  }

  void _setLens(Camera current, Lens? lens) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update((s) => s.updateCameraAt(
          widget.cameraIndex,
          current.copyWith(
            lens: lens,
            lensId: lens?.id,
            clearLens: lens == null,
          ),
        ));
  }

  void _setSensorSize(Camera current, SensorSize size) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update((s) => s.updateCameraAt(
        widget.cameraIndex, current.copyWith(sensorSize: size)));
  }

  void _setShutterAngle(Camera current, double angle) {
    ref.read(sceneControllerProvider.notifier).update((s) => s.updateCameraAt(
        widget.cameraIndex, current.copyWith(shutterAngle: angle)));
  }

  /// Рассчитывает глубину резкости по формуле DoF.
  Map<String, double> _calcDoF(Camera c, double focusDist) {
    final f = c.effectiveFocalLength / 1000.0; // мм → м
    final n = c.effectiveAperture;
    final coc = c.sensorSize.circleOfConfusion / 1000.0; // мм → м
    final s = focusDist;

    final hyperfocal = f * f / (n * coc) + f;
    final near = s * (hyperfocal - f) / (hyperfocal + s - 2 * f);
    final far = s * (hyperfocal - f) / (hyperfocal - s);

    return {
      'near': near.clamp(0.0, double.infinity),
      'far': far < 0 ? double.infinity : far,
      'dof':
          far < 0 ? double.infinity : (far - near).clamp(0.0, double.infinity),
      'hyperfocal': hyperfocal,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.cameraIndex >= scene.cameras.length)
      return const SizedBox.shrink();
    final camera = scene.cameras[widget.cameraIndex];
    _syncFrom(camera);

    final lensAsync = ref.watch(lensLibraryProvider);
    const focusDist = 3.0; // фокусное расстояние для расчёта DoF
    final dof = _calcDoF(camera, focusDist);

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Заголовок ──────────────────────────────────────────────────
          Row(children: [
            const Icon(Icons.camera_alt, size: 15, color: Color(0xFFA5D6A7)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(camera.name,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
          const SizedBox(height: 12),

          // ── Имя ────────────────────────────────────────────────────────
          _buildField('Имя', _nameCtrl, onDone: () => _apply(camera)),
          const SizedBox(height: 8),

          // ── Позиция ────────────────────────────────────────────────────
          _sectionLabel('ТРАНСФОРМАЦИЯ'),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
                child:
                    _buildField('X (м)', _xCtrl, onDone: () => _apply(camera))),
            const SizedBox(width: 6),
            Expanded(
                child:
                    _buildField('Y (м)', _yCtrl, onDone: () => _apply(camera))),
          ]),
          const SizedBox(height: 6),
          // Поворот с ползунком
          _sectionLabel('Поворот'),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: Slider(
                value: camera.rotation,
                min: 0,
                max: 360,
                divisions: 360,
                onChangeStart: (_) {
                  final before = ref.read(sceneControllerProvider);
                  ref.read(undoManagerProvider.notifier).recordAction(before);
                },
                onChanged: (v) {
                  _rotCtrl.text = v.toStringAsFixed(1);
                  ref.read(sceneControllerProvider.notifier).update((s) =>
                      s.updateCameraAt(
                          widget.cameraIndex, camera.copyWith(rotation: v)));
                  ref
                      .read(autoKeyframeServiceProvider)
                      .onPropertyChanged(camera.id, 'rotation', v);
                },
              ),
            ),
            SizedBox(
              width: 56,
              child: _buildField('°', _rotCtrl, onDone: () => _apply(camera)),
            ),
          ]),

          // ── Объектив ────────────────────────────────────────────────────
          const SizedBox(height: 8),
          _sectionLabel('ОБЪЕКТИВ'),
          const SizedBox(height: 6),
          lensAsync.when(
            data: (lenses) => _buildLensSelector(camera, lenses),
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => _buildLensSelector(camera, []),
          ),

          // ── Если нет объектива — ручные параметры ─────────────────────
          if (camera.lens == null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: _buildField('Фокусное (мм)', _focalCtrl,
                      onDone: () => _apply(camera))),
              const SizedBox(width: 6),
              Expanded(
                  child: _buildField('Диафрагма', _apertureCtrl,
                      prefix: 'f/', onDone: () => _apply(camera))),
            ]),
          ] else ...[
            // Показываем параметры выбранного объектива (только чтение)
            const SizedBox(height: 6),
            _infoRow('Фокусное', _lensLabel(camera.lens!)),
            _infoRow(
                'Диафрагма', 'T${camera.lens!.maxAperture.toStringAsFixed(1)}'),
            _infoRow('Вес', '${camera.lens!.weight.toStringAsFixed(1)} кг'),
            _infoRow('Мин. дистанция',
                '${camera.lens!.minFocusDistance.toStringAsFixed(2)} м'),
            if (camera.lens!.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(camera.lens!.description,
                    style: const TextStyle(
                        fontSize: 10, color: Colors.white38, height: 1.4)),
              ),
          ],

          // ── Сенсор ─────────────────────────────────────────────────────
          const SizedBox(height: 8),
          _sectionLabel('СЕНСОР'),
          const SizedBox(height: 6),
          DropdownButtonFormField<SensorSize>(
            value: camera.sensorSize,
            isExpanded: true,
            decoration: _inputDecoration('Формат сенсора'),
            style: const TextStyle(fontSize: 12, color: Colors.white),
            items: SensorSize.values
                .map((s) =>
                    DropdownMenuItem(value: s, child: Text(s.displayName)))
                .toList(),
            onChanged: (v) {
              if (v != null) _setSensorSize(camera, v);
            },
          ),

          // ── Параметры съёмки ───────────────────────────────────────────
          const SizedBox(height: 8),
          _sectionLabel('ПАРАМЕТРЫ СЪЁМКИ'),
          const SizedBox(height: 6),
          _buildField('ISO', _isoCtrl, onDone: () => _apply(camera)),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Угол затвора',
                style: TextStyle(fontSize: 11, color: Colors.white54)),
            Text('${camera.shutterAngle.round()}°',
                style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ]),
          Slider(
            value: camera.shutterAngle.clamp(45.0, 360.0),
            min: 45,
            max: 360,
            divisions: 63,
            label: '${camera.shutterAngle.round()}°',
            onChangeStart: (_) {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
            },
            onChanged: (v) => _setShutterAngle(camera, v),
          ),

          // ── Рассчитанные параметры ─────────────────────────────────────
          const SizedBox(height: 8),
          _sectionLabel('РАСЧЁТНЫЕ ПАРАМЕТРЫ'),
          const SizedBox(height: 6),
          _infoRow(
              'Угол обзора (H)', '${camera.fieldOfView.toStringAsFixed(1)}°'),
          _infoRow('Эфф. фокусное',
              '${camera.effectiveFocalLength.toStringAsFixed(1)} мм'),
          _infoRow('Эфф. диафрагма',
              'f/${camera.effectiveAperture.toStringAsFixed(1)}'),
          const SizedBox(height: 4),
          // DoF при фокусировке на 3 м
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1A),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF38332A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Глубина резкости (фокус 3 м)',
                    style: TextStyle(fontSize: 10, color: Colors.white38)),
                const SizedBox(height: 6),
                _dofRow('Ближняя граница', dof['near']!),
                _dofRow('Дальняя граница', dof['far']!),
                _dofRow('Глубина резкости', dof['dof']!),
                _dofRow('Гиперфокальное', dof['hyperfocal']!),
              ],
            ),
          ),

          // ── Удалить ────────────────────────────────────────────────────
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                final before = ref.read(sceneControllerProvider);
                ref.read(undoManagerProvider.notifier).recordAction(before);
                ref
                    .read(sceneControllerProvider.notifier)
                    .update((s) => s.removeCameraAt(widget.cameraIndex));
                ref
                    .read(selectionControllerProvider.notifier)
                    .clearSelection();
              },
              icon: const Icon(Icons.delete_outline, size: 14),
              label:
                  const Text('Удалить камеру', style: TextStyle(fontSize: 11)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.redAccent,
                side: const BorderSide(color: Colors.redAccent),
                minimumSize: const Size.fromHeight(32),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLensSelector(Camera camera, List<Lens> lenses) {
    final groups = <String, List<Lens>>{};
    for (final l in lenses) {
      groups.putIfAbsent(l.manufacturer, () => []).add(l);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String?>(
          value: camera.lensId,
          isExpanded: true,
          decoration: _inputDecoration('Выбрать объектив'),
          style: const TextStyle(fontSize: 12, color: Colors.white),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Ручные настройки',
                  style: TextStyle(color: Colors.white54)),
            ),
            ...lenses.map((l) => DropdownMenuItem<String?>(
                  value: l.id,
                  child: Text(
                    '${l.manufacturer} ${l.name}',
                    overflow: TextOverflow.ellipsis,
                  ),
                )),
          ],
          onChanged: (id) {
            final lens =
                id == null ? null : lenses.firstWhere((l) => l.id == id);
            _setLens(camera, lens);
          },
        ),
        if (lenses.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Библиотека объективов не загружена',
                style: TextStyle(fontSize: 10, color: Colors.white38)),
          ),
      ],
    );
  }

  String _lensLabel(Lens l) {
    if (l.isZoom)
      return '${l.focalLengthMin!.round()}–${l.focalLengthMax!.round()} мм';
    return '${l.focalLength!.round()} мм';
  }

  Widget _buildField(String label, TextEditingController ctrl,
      {VoidCallback? onDone, String? prefix}) {
    return TextFormField(
      controller: ctrl,
      onFieldSubmitted: (_) => onDone?.call(),
      onEditingComplete: () => onDone?.call(),
      onTapOutside: (_) => onDone?.call(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 12),
      decoration: _inputDecoration(label, prefix: prefix),
    );
  }

  Widget _sectionLabel(String text) => Text(text,
      style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white38,
          letterSpacing: 1.1));

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 11, color: Colors.white54)),
            Text(value,
                style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
      );

  Widget _dofRow(String label, double value) {
    final str =
        value == double.infinity ? '∞' : '${value.toStringAsFixed(2)} м';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 10, color: Colors.white38)),
          Text(str,
              style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white70,
                  fontFamily: 'monospace')),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String label, {String? prefix}) =>
      InputDecoration(
        labelText: label,
        prefixText: prefix,
        labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: const Color(0xFF1A1A1A),
      );
}
