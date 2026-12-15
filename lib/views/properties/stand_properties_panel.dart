/// Панель свойств стойки: высота, тип, каталог и параметры рига
/// (height_mm/legs_deg) для моделей пака. Правки — через общую undo-историю;
/// слайдеры рига коммитятся по отпуску ползунка одним шагом.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/stand.dart';
import '../../services/catalog_service.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

class StandPropertiesPanel extends ConsumerStatefulWidget {
  final int standIndex;

  const StandPropertiesPanel({super.key, required this.standIndex});

  @override
  ConsumerState<StandPropertiesPanel> createState() =>
      _StandPropertiesPanelState();
}

class _StandPropertiesPanelState extends ConsumerState<StandPropertiesPanel> {
  Stand? _lastStand;
  Map<String, double>? _rigPreview;

  void _sync(Stand stand) {
    if (_lastStand == stand) return;
    _lastStand = stand;
    _rigPreview = null;
  }

  Text _sectionLabel(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.1,
          color: AppTheme.textSecondary,
        ),
      );

  String _propLabel(String prop) => switch (prop) {
        'height_mm' => 'Высота по ригу',
        'legs_deg' => 'Раскрытие ног',
        _ => prop.replaceAll('_deg', '').replaceAll('_', ' '),
      };

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.standIndex < 0 || widget.standIndex >= scene.stands.length) {
      return const SizedBox.shrink();
    }
    final stand = scene.stands[widget.standIndex];
    _sync(stand);

    final entries = ref.watch(catalogEntriesProvider).valueOrNull ?? const [];
    final entry = entries.where((e) => e.stem == stand.catalogStem).firstOrNull;
    final rigProps = entry?.rigProps ?? const <String, RigPropDef>{};
    final preview = _rigPreview ?? stand.rigParams;

    void commit(Stand Function(Stand) mutator) {
      final before = ref.read(sceneControllerProvider);
      ref.read(undoManagerProvider.notifier).recordAction(before);
      ref.read(sceneControllerProvider.notifier).update(
            (s) => s.updateStandAt(widget.standIndex, mutator(stand)),
          );
    }

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(
          entry != null ? entry.displayName : 'Стойка (${stand.type})',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          'Тип: ${stand.type}'
          '${entry?.maxHeightMm != null ? ' · до ${(entry!.maxHeightMm! / 1000).toStringAsFixed(1)} м' : ''}'
          '${entry?.loadKg != null ? ' · нагрузка до ${entry!.loadKg} кг' : ''}',
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        const SizedBox(height: 14),
        _sectionLabel('ВЫСОТА'),
        Slider(
          value: stand.currentHeight.clamp(stand.minHeight, stand.maxHeight),
          min: stand.minHeight,
          max: stand.maxHeight > stand.minHeight
              ? stand.maxHeight
              : stand.minHeight + 0.1,
          label: '${stand.currentHeight.toStringAsFixed(2)} м',
          onChanged: (_) {},
          onChangeEnd: (v) {
            final rigParams = rigProps.containsKey('height_mm')
                ? {...stand.rigParams, 'height_mm': v * 1000}
                : stand.rigParams;
            commit((s) =>
                s.copyWith(currentHeight: v, rigParams: rigParams));
          },
        ),
        Text('${stand.currentHeight.toStringAsFixed(2)} м',
            style: const TextStyle(
                fontSize: 12, color: AppTheme.textSecondary)),
        if (rigProps.isNotEmpty) ...[
          const SizedBox(height: 12),
          _sectionLabel('РИГ МОДЕЛИ'),
          const SizedBox(height: 6),
          for (final e in rigProps.entries)
            if (e.key != 'height_mm')
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_propLabel(e.key),
                      style: const TextStyle(fontSize: 12)),
                  Slider(
                    value: (preview[e.key] ?? e.value.def)
                        .clamp(e.value.min, e.value.max),
                    min: e.value.min,
                    max: e.value.max > e.value.min
                        ? e.value.max
                        : e.value.min + 0.1,
                    label:
                        '${(preview[e.key] ?? e.value.def).toStringAsFixed(0)}°',
                    onChanged: (v) => setState(
                        () => _rigPreview = {...preview, e.key: v}),
                    onChangeEnd: (v) {
                      commit((s) => s.copyWith(
                          rigParams: {...s.rigParams, e.key: v}));
                      setState(() => _rigPreview = null);
                    },
                  ),
                ],
              ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref.read(sceneControllerProvider.notifier).update(
                    (s) => s.removeStandAt(widget.standIndex),
                  );
              ref.read(selectionControllerProvider.notifier).clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить стойку'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }
}
