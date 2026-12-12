import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/shot.dart';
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
  String? _syncedId;

  @override
  void initState() {
    super.initState();
    _numberCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _startCtrl = TextEditingController();
    _durationCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _descCtrl.dispose();
    _startCtrl.dispose();
    _durationCtrl.dispose();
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
            DropdownMenuItem(value: '4:3', child: Text('4:3')),
            DropdownMenuItem(value: '2.39:1', child: Text('2.39:1')),
            DropdownMenuItem(value: '1:1', child: Text('1:1')),
            DropdownMenuItem(value: '9:16', child: Text('9:16')),
          ],
          onChanged: (v) {
            if (v == null) return;
            ref
                .read(shotControllerProvider.notifier)
                .updateShot(current.id, (s) => s.copyWith(format: v));
          },
        ),
      ],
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
