import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/light_key.dart';
import '../../models/scene_objects/fixture.dart';
import '../../services/mise_playback.dart';
import '../../services/shot_controller.dart';
import '../../services/color_profile_service.dart';
import '../../services/electrical_service.dart';
import '../../services/gel_service.dart';
import '../../services/auto_keyframe_service.dart';
import '../../services/catalog_service.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../widgets/color_profile_selector.dart';

/// Конвертирует цветовую температуру в цвет RGB (аппроксимация Тейта).
Color colorTemperatureToColor(int kelvin) {
  final t = kelvin.clamp(1000, 40000).toDouble();
  double r, g, b;

  // Red
  if (t <= 6600) {
    r = 255;
  } else {
    r = (329.698727446 * math.pow((t / 100) - 60, -0.1332047592)).clamp(0, 255);
  }

  // Green
  if (t <= 6600) {
    g = (99.4708025861 * math.log(t / 100) - 161.1195681661).clamp(0, 255);
  } else {
    g = (288.1221695283 * math.pow((t / 100) - 60, -0.0755148492))
        .clamp(0, 255);
  }

  // Blue
  if (t >= 6600) {
    b = 255;
  } else if (t <= 1900) {
    b = 0;
  } else {
    b = (138.5177312231 * math.log(t / 100 - 10) - 305.0447927307)
        .clamp(0, 255);
  }

  return Color.fromRGBO(r.round(), g.round(), b.round(), 1.0);
}

/// Панель свойств осветительного прибора с полным редактированием.
class FixturePropertiesPanel extends ConsumerStatefulWidget {
  final int fixtureIndex;
  const FixturePropertiesPanel({super.key, required this.fixtureIndex});

  @override
  ConsumerState<FixturePropertiesPanel> createState() =>
      _FixturePropertiesPanelState();
}

class _FixturePropertiesPanelState
    extends ConsumerState<FixturePropertiesPanel> {
  late TextEditingController _xCtrl;
  late TextEditingController _yCtrl;
  late TextEditingController _zCtrl;
  late TextEditingController _lumensCtrl;
  late TextEditingController _beamCtrl;
  late TextEditingController _fieldCtrl;
  late TextEditingController _cctCtrl;

  Fixture? _lastFixture;
  Map<String, double>? _rigPreview;
  ColorProfile _selectedProfile = ColorProfile.sRGB;
  final ColorProfileService _colorProfileService = const ColorProfileService();

  @override
  void initState() {
    super.initState();
    _xCtrl = TextEditingController();
    _yCtrl = TextEditingController();
    _zCtrl = TextEditingController();
    _lumensCtrl = TextEditingController();
    _beamCtrl = TextEditingController();
    _fieldCtrl = TextEditingController();
    _cctCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    _zCtrl.dispose();
    _lumensCtrl.dispose();
    _beamCtrl.dispose();
    _fieldCtrl.dispose();
    _cctCtrl.dispose();
    super.dispose();
  }

  void _sync(Fixture f) {
    if (_lastFixture == f) return;
    _lastFixture = f;
    _rigPreview = null;
    _xCtrl.text = f.position.x.toStringAsFixed(2);
    _yCtrl.text = f.position.y.toStringAsFixed(2);
    _zCtrl.text = f.position.z.toStringAsFixed(2);
    _lumensCtrl.text = f.photometricData.lumens.toStringAsFixed(0);
    _beamCtrl.text = f.photometricData.beamAngle.toStringAsFixed(1);
    _fieldCtrl.text = f.photometricData.fieldAngle.toStringAsFixed(1);
    _cctCtrl.text = f.photometricData.colorTemperature.toString();
  }

  void _applyPosition(Fixture current) {
    final x = double.tryParse(_xCtrl.text) ?? current.position.x;
    final y = double.tryParse(_yCtrl.text) ?? current.position.y;
    final z =
        (double.tryParse(_zCtrl.text) ?? current.position.z).clamp(0.0, 20.0);
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update((s) => s.updateFixtureAt(
        widget.fixtureIndex,
        current.copyWith(
            position: current.position.copyWith(x: x, y: y, z: z))));

    // Auto-keyframe for changed positions
    final autoKeyframe = ref.read(autoKeyframeServiceProvider);
    if ((current.position.x - x).abs() > 0.01) {
      autoKeyframe.onPropertyChanged(current.id, 'position.x', x);
    }
    if ((current.position.y - y).abs() > 0.01) {
      autoKeyframe.onPropertyChanged(current.id, 'position.y', y);
    }
    if ((current.position.z - z).abs() > 0.01) {
      autoKeyframe.onPropertyChanged(current.id, 'position.z', z);
    }
  }

  void _applyPhotometrics(Fixture current) {
    final lumens =
        double.tryParse(_lumensCtrl.text) ?? current.photometricData.lumens;
    final beam =
        (double.tryParse(_beamCtrl.text) ?? current.photometricData.beamAngle)
            .clamp(0.5, 180.0);
    final field =
        (double.tryParse(_fieldCtrl.text) ?? current.photometricData.fieldAngle)
            .clamp(beam, 180.0);
    final cct =
        int.tryParse(_cctCtrl.text) ?? current.photometricData.colorTemperature;
    final updated = current.copyWith(
      photometricData: current.photometricData.copyWith(
        lumens: lumens,
        beamAngle: beam,
        fieldAngle: field,
        colorTemperature: cct.clamp(1000, 40000),
      ),
    );
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateFixtureAt(widget.fixtureIndex, updated));

    // Auto-keyframe for changed photometrics
    final autoKeyframe = ref.read(autoKeyframeServiceProvider);
    if ((current.photometricData.lumens - lumens).abs() > 1) {
      autoKeyframe.onPropertyChanged(current.id, 'lumens', lumens);
    }
    if ((current.photometricData.beamAngle - beam).abs() > 0.5) {
      autoKeyframe.onPropertyChanged(current.id, 'beamAngle', beam);
    }
    if ((current.photometricData.fieldAngle - field).abs() > 0.5) {
      autoKeyframe.onPropertyChanged(current.id, 'fieldAngle', field);
    }
    if ((current.photometricData.colorTemperature - cct).abs() > 50) {
      autoKeyframe.onPropertyChanged(
          current.id, 'colorTemperature', cct.toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.fixtureIndex >= scene.fixtures.length) {
      return const SizedBox.shrink();
    }
    final fixture = scene.fixtures[widget.fixtureIndex];
    _sync(fixture);

    final cctColor =
        colorTemperatureToColor(fixture.photometricData.colorTemperature);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Заголовок ──────────────────────────────────────────────────
        Row(children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: cctColor.withValues(alpha: 0.8),
              border: Border.all(color: const Color(0xFF38332A), width: 1),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(fixture.model,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis),
          ),
        ]),
        if (fixture.manufacturer.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 20),
            child: Text(fixture.manufacturer,
                style: const TextStyle(fontSize: 10, color: Colors.white38)),
          ),
        const SizedBox(height: 12),

        // ── Позиция ────────────────────────────────────────────────────
        _sectionLabel('ТРАНСФОРМАЦИЯ'),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: _numField('X', _xCtrl,
                  onDone: () => _applyPosition(fixture))),
          const SizedBox(width: 4),
          Expanded(
              child: _numField('Y', _yCtrl,
                  onDone: () => _applyPosition(fixture))),
          const SizedBox(width: 4),
          Expanded(
              child: _numField('Z', _zCtrl,
                  onDone: () => _applyPosition(fixture))),
        ]),
        const SizedBox(height: 8),

        // ── Поворот с ползунком ────────────────────────────────────────
        _DialSliderRow(
          label: 'Поворот',
          value: fixture.rotation,
          min: 0,
          max: 360,
          suffix: '°',
          onChangeStart: (_) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
          },
          onChanged: (v) {
            ref.read(sceneControllerProvider.notifier).update((s) =>
                s.updateFixtureAt(
                    widget.fixtureIndex, fixture.copyWith(rotation: v)));
            ref
                .read(autoKeyframeServiceProvider)
                .onPropertyChanged(fixture.id, 'rotation', v);
          },
        ),
        const SizedBox(height: 4),

        // ── Наклон с ползунком ─────────────────────────────────────────
        _DialSliderRow(
          label: 'Наклон',
          value: fixture.tilt,
          min: -90,
          max: 90,
          suffix: '°',
          onChangeStart: (_) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
          },
          onChanged: (v) {
            ref.read(sceneControllerProvider.notifier).update((s) =>
                s.updateFixtureAt(
                    widget.fixtureIndex, fixture.copyWith(tilt: v)));
            ref
                .read(autoKeyframeServiceProvider)
                .onPropertyChanged(fixture.id, 'tilt', v);
          },
        ),
        const SizedBox(height: 12),

        // ── Мощность ───────────────────────────────────────────────────
        _DialSliderRow(
          label: 'Мощность',
          value: fixture.power * 100,
          min: 0,
          max: 100,
          suffix: '%',
          divisions: 100,
          onChangeStart: (_) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
          },
          onChanged: (v) {
            ref.read(sceneControllerProvider.notifier).update((s) =>
                s.updateFixtureAt(
                    widget.fixtureIndex, fixture.copyWith(power: v / 100)));
            ref
                .read(autoKeyframeServiceProvider)
                .onPropertyChanged(fixture.id, 'power', v / 100);
          },
        ),
        const Divider(height: 20, color: Colors.white10),

        // ── Фотометрика (редактируемая) ────────────────────────────────
        _sectionLabel('ФОТОМЕТРИКА'),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: _numField('Люмены', _lumensCtrl,
                  onDone: () => _applyPhotometrics(fixture))),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: _numField('Угол пучка °', _beamCtrl,
                  onDone: () => _applyPhotometrics(fixture))),
          const SizedBox(width: 4),
          Expanded(
              child: _numField('Угол поля °', _fieldCtrl,
                  onDone: () => _applyPhotometrics(fixture))),
        ]),
        const SizedBox(height: 6),
        // Цветовая температура с индикатором
        Row(children: [
          Expanded(
              child: _numField('Цвет. темп. K', _cctCtrl,
                  onDone: () => _applyPhotometrics(fixture))),
          const SizedBox(width: 6),
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cctColor,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF38332A)),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          _cctLabel(fixture.photometricData.colorTemperature),
          style: const TextStyle(fontSize: 10, color: Colors.white38),
        ),
        const SizedBox(height: 8),

        // ── Тень (приоритет выбора теневых источников в 3D) ───────────
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title:
              const Text('Отбрасывать тень', style: TextStyle(fontSize: 12)),
          subtitle: const Text(
              'В 3D тень дают немногие приборы: сначала разрешённые здесь, '
              'ближайшие к камере и мощные',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          value: fixture.castShadow,
          onChanged: (v) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                  (s) => s.updateFixtureAt(
                      widget.fixtureIndex, fixture.copyWith(castShadow: v)),
                );
          },
        ),

        // ── Gel ────────────────────────────────────────────────────────
        _GelColorPreview(
          fixture: fixture,
          selectedProfile: _selectedProfile,
          colorProfileService: _colorProfileService,
          onProfileChanged: (p) => setState(() => _selectedProfile = p),
        ),

        // ── Фаза ───────────────────────────────────────────────────────
        const Divider(height: 20, color: Colors.white10),
        _sectionLabel('ЭЛЕКТРОПИТАНИЕ'),
        const SizedBox(height: 6),
        _PhaseAssignmentRow(fixtureId: fixture.id),
        const SizedBox(height: 12),
        _ShotLightKeysSection(fixtureId: fixture.id),
        const SizedBox(height: 12),

        // ── Удалить ────────────────────────────────────────────────────
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              // Индекс из панели может устареть — разрешаем по id прибора.
              final resolvedIndex =
                  before.fixtures.indexWhere((f) => f.id == fixture.id);
              if (resolvedIndex < 0) return;
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.removeFixtureAt(resolvedIndex));
              ref
                  .read(selectionControllerProvider.notifier)
                  .clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 14),
            label: const Text('Удалить прибор', style: TextStyle(fontSize: 11)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
              minimumSize: const Size.fromHeight(32),
            ),
          ),
        ),
        _rigSection(fixture),
      ],
    );
  }

  /// Слайдеры рига модели каталога (Фаза C): предпросмотр локально,
  /// запись в сцену — по отпуску ползунка одним шагом undo.
  Widget _rigSection(Fixture fixture) {
    final stem = fixture.catalogStem;
    if (stem == null) return const SizedBox.shrink();
    final entries = ref.watch(catalogEntriesProvider).valueOrNull ?? const [];
    final entry = entries.where((e) => e.stem == stem).firstOrNull;
    if (entry == null || entry.rigProps.isEmpty) {
      return const SizedBox.shrink();
    }
    final preview = _rigPreview ?? fixture.rigParams;
    String labelRu(String prop) => switch (prop) {
          'tilt_deg' => 'Наклон',
          'pan_deg' => 'Панорама',
          'door_deg' => 'Дверцы',
          'focus_deg' => 'Фокус',
          'zoom_deg' => 'Зум',
          _ => prop.replaceAll('_deg', '').replaceAll('_', ' '),
        };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        _sectionLabel('РИГ МОДЕЛИ'),
        const SizedBox(height: 6),
        for (final e in entry.rigProps.entries)
          _DialSliderRow(
            label: labelRu(e.key),
            value: (preview[e.key] ?? e.value.def)
                .clamp(e.value.min, e.value.max),
            min: e.value.min,
            max: e.value.max,
            suffix: '°',
            onChanged: (v) =>
                setState(() => _rigPreview = {...preview, e.key: v}),
            onChangeEnd: (v) {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref.read(sceneControllerProvider.notifier).update(
                    (s) => s.updateFixtureAt(
                      widget.fixtureIndex,
                      fixture.copyWith(
                          rigParams: {...fixture.rigParams, e.key: v}),
                    ),
                  );
              setState(() => _rigPreview = null);
            },
          ),
      ],
    );
  }

  String _cctLabel(int k) {
    if (k < 2700) return 'Тёплый свет (свеча)';
    if (k < 3200) return 'Тёплый белый (вольфрам)';
    if (k < 4000) return 'Нейтральный белый';
    if (k < 5000) return 'Дневной белый (флуоресцент)';
    if (k < 6000) return 'Дневной свет (5600K стандарт)';
    if (k < 7000) return 'Облачное небо';
    return 'Голубое небо / HMI';
  }

  Widget _numField(String label, TextEditingController ctrl,
          {VoidCallback? onDone}) =>
      TextFormField(
        controller: ctrl,
        onFieldSubmitted: (_) => onDone?.call(),
        onEditingComplete: () => onDone?.call(),
        onTapOutside: (_) => onDone?.call(),
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        style: const TextStyle(fontSize: 12),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 10, color: Colors.white54),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        ),
      );

  Widget _sectionLabel(String text) => Text(text,
      style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white38,
          letterSpacing: 1.1));
}

/// Строка-ползунок с подписью и числовым значением справа.
class _DialSliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String suffix;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;

  const _DialSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.suffix,
    this.divisions,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 58,
          child: Text(label,
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ),
        Expanded(
          child: SliderTheme(
            data: const SliderThemeData(
              trackHeight: 3,
              thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: Color(0xFFFFB300),
              inactiveTrackColor: Colors.white12,
              thumbColor: Color(0xFFFFB300),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChangeStart: onChangeStart,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${value.toStringAsFixed(value.abs() < 10 ? 1 : 0)}$suffix',
            style: const TextStyle(
                fontSize: 11, color: Colors.white70, fontFamily: 'monospace'),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}

// ── Gel preview ────────────────────────────────────────────────────────────

class _GelColorPreview extends ConsumerWidget {
  final Fixture fixture;
  final ColorProfile selectedProfile;
  final ColorProfileService colorProfileService;
  final ValueChanged<ColorProfile> onProfileChanged;

  const _GelColorPreview({
    required this.fixture,
    required this.selectedProfile,
    required this.colorProfileService,
    required this.onProfileChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (fixture.gelId == null) return const SizedBox.shrink();
    final gelEntry = ref.read(gelServiceProvider).findById(fixture.gelId!);
    if (gelEntry == null) return const SizedBox.shrink();

    final convertedColor = colorProfileService.convertCIEToProfile(
        gelEntry.cieColor, selectedProfile);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 16, color: Colors.white10),
        const Text('ЦВЕТ ГЕЛЯ',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white38,
                letterSpacing: 1.1)),
        const SizedBox(height: 6),
        Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: convertedColor,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF38332A)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(gelEntry.name,
                  style: const TextStyle(fontSize: 11),
                  overflow: TextOverflow.ellipsis),
              Text(
                  'CIE x=${gelEntry.cieColor.x.toStringAsFixed(3)} y=${gelEntry.cieColor.y.toStringAsFixed(3)}',
                  style: const TextStyle(fontSize: 10, color: Colors.white38)),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        ColorProfileSelector(
            selectedProfile: selectedProfile,
            onChanged: onProfileChanged,
            service: colorProfileService),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ── Phase row ──────────────────────────────────────────────────────────────

class _PhaseAssignmentRow extends ConsumerWidget {
  final String fixtureId;
  const _PhaseAssignmentRow({required this.fixtureId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(electricalServiceProvider);
    final assignments = ref.watch(phaseAssignmentsProvider);
    final currentPhase = assignments[fixtureId] ?? ElectricalPhase.l1;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const Text('Фаза',
            style: TextStyle(fontSize: 11, color: Colors.white54)),
        SegmentedButton<ElectricalPhase>(
          segments: ElectricalPhase.values
              .map((phase) => ButtonSegment<ElectricalPhase>(
                    value: phase,
                    label: Text(phase.name.toUpperCase(),
                        style: const TextStyle(fontSize: 10)),
                  ))
              .toList(),
          selected: {currentPhase},
          onSelectionChanged: (set) {
            if (set.isNotEmpty) service.assignPhase(fixtureId, set.first);
          },
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
        ),
      ],
    );
  }
}

/// Ключи анимации света этого прибора внутри текущего кадра (R8 §10):
/// добавить ключ на ползунок времени (локальное время кадра), список ключей
/// с удалением. Базовая мощность остаётся ползунком «Мощность» выше; ключи
/// задают анимацию поверх неё внутри кадра. Одна запись undo на операцию —
/// её делает shotController.updateShot.
class _ShotLightKeysSection extends ConsumerWidget {
  final String fixtureId;
  const _ShotLightKeysSection({required this.fixtureId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shot = ref.watch(shotControllerProvider).currentShot;
    if (shot == null) return const SizedBox.shrink();
    final keys = shot.lightKeys
        .where((k) => k.fixtureId == fixtureId)
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    final playbackTime = ref.watch(misePlaybackProvider).time;
    final localT = (playbackTime - shot.miseStart)
        .clamp(0.0, shot.durationSeconds)
        .toDouble();
    final scene = ref.watch(sceneControllerProvider);
    final fixture =
        scene.fixtures.where((f) => f.id == fixtureId).firstOrNull;

    void applyKeys(List<LightKey> next) {
      ref.read(shotControllerProvider.notifier).updateShot(
            shot.id,
            (s) => s.copyWith(lightKeys: next),
          );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('КЛЮЧИ СВЕТА В КАДРЕ (R8)',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: Colors.white38,
                letterSpacing: 1.1)),
        const SizedBox(height: 4),
        Text(
          'Ползунок сейчас: ${localT.toStringAsFixed(2)} с локально. '
          'Ключ фиксирует текущую мощность прибора (${((fixture?.power ?? 1) * 100).round()}%).',
          style: const TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: fixture == null
              ? null
              : () {
                  final rest = shot.lightKeys
                      .where((k) =>
                          !(k.fixtureId == fixtureId &&
                              (k.time - localT).abs() < 1e-6))
                      .toList();
                  applyKeys([
                    ...rest,
                    LightKey(
                      fixtureId: fixtureId,
                      time: localT,
                      power: fixture.power,
                      colorTemperature:
                          fixture.photometricData.colorTemperature.round(),
                    ),
                  ]);
                },
          icon: const Icon(Icons.add, size: 14),
          label: const Text('Добавить ключ на ползунок',
              style: TextStyle(fontSize: 11)),
        ),
        for (final k in keys)
          Row(children: [
            Expanded(
              child: Text(
                '${k.time.toStringAsFixed(2)} с — ${(k.power * 100).round()}%'
                '${k.colorTemperature != null ? ', ${k.colorTemperature}K' : ''}',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
            IconButton(
              tooltip: 'Удалить ключ',
              icon: const Icon(Icons.delete_outline, size: 16),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: () => applyKeys(
                  shot.lightKeys.where((e) => e != k).toList()),
            ),
          ]),
        if (keys.isEmpty)
          const Text('Ключей нет — прибор держит мощность ползунка выше.',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
      ],
    );
  }
}
