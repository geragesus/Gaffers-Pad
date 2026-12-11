import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/geometry/dimensions.dart';
import '../../models/scene_objects/furniture.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

/// Панель свойств мебели (Этап 2): подпись, размеры (растягивание числами),
/// высота, поворот, блокировка, удаление.
class FurniturePropertiesPanel extends ConsumerStatefulWidget {
  final int furnitureIndex;

  const FurniturePropertiesPanel({super.key, required this.furnitureIndex});

  @override
  ConsumerState<FurniturePropertiesPanel> createState() =>
      _FurniturePropertiesPanelState();
}

class _FurniturePropertiesPanelState
    extends ConsumerState<FurniturePropertiesPanel> {
  late TextEditingController _nameCtrl;
  late TextEditingController _widthCtrl;
  late TextEditingController _depthCtrl;
  late TextEditingController _heightCtrl;
  Furniture? _lastItem;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _widthCtrl = TextEditingController();
    _depthCtrl = TextEditingController();
    _heightCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _widthCtrl.dispose();
    _depthCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  void _sync(Furniture item) {
    if (_lastItem != null &&
        _lastItem!.id == item.id &&
        _lastItem!.name == item.name &&
        _lastItem!.size == item.size &&
        _lastItem!.objectHeight == item.objectHeight) {
      return;
    }
    _lastItem = item;
    _nameCtrl.text = item.name;
    _widthCtrl.text = item.size.width.toStringAsFixed(2);
    _depthCtrl.text = item.size.height.toStringAsFixed(2);
    _heightCtrl.text = item.objectHeight.toStringAsFixed(2);
  }

  void _apply(Furniture current) {
    final w =
        (double.tryParse(_widthCtrl.text) ?? current.size.width).clamp(0.05, 50.0);
    final d = (double.tryParse(_depthCtrl.text) ?? current.size.height)
        .clamp(0.05, 50.0);
    final h =
        (double.tryParse(_heightCtrl.text) ?? current.objectHeight).clamp(0.0, 10.0);
    final name = _nameCtrl.text.trim().isEmpty ? current.name : _nameCtrl.text.trim();
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.updateFurnitureAt(
            widget.furnitureIndex,
            current.copyWith(
              name: name,
              size: Dimensions(w, d),
              objectHeight: h,
            ),
          ),
        );
  }

  void _applyRotation(Furniture current, double deg) {
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.updateFurnitureAt(
              widget.furnitureIndex, current.copyWith(rotation: deg)),
        );
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.furnitureIndex >= scene.furniture.length) {
      return const SizedBox.shrink();
    }
    final item = scene.furniture[widget.furnitureIndex];
    _sync(item);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Мебель',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        TextField(
          controller: _nameCtrl,
          onSubmitted: (_) => _apply(item),
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Подпись',
            labelStyle: TextStyle(fontSize: 11, color: AppTheme.textDisabled),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: _numField('Ширина', _widthCtrl, () => _apply(item))),
          const SizedBox(width: 8),
          Expanded(
              child: _numField('Глубина', _depthCtrl, () => _apply(item))),
        ]),
        const SizedBox(height: 8),
        _numField('Высота', _heightCtrl, () => _apply(item)),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Поворот',
                style:
                    TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
            Text('${item.rotation.toStringAsFixed(0)}°',
                style: const TextStyle(fontSize: 12)),
          ],
        ),
        Slider(
          value: item.rotation % 360,
          min: 0,
          max: 360,
          divisions: 72,
          onChangeStart: (_) => ref
              .read(undoManagerProvider.notifier)
              .recordAction(ref.read(sceneControllerProvider)),
          onChanged: (v) => _applyRotation(item, v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Заблокировать', style: TextStyle(fontSize: 12)),
          subtitle: const Text('Не перетаскивается на плане',
              style: TextStyle(fontSize: 11, color: AppTheme.textDisabled)),
          value: item.locked,
          onChanged: (v) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                  (s) => s.updateFurnitureAt(
                      widget.furnitureIndex, item.copyWith(locked: v)),
                );
          },
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.removeFurnitureAt(widget.furnitureIndex));
              ref.read(selectionControllerProvider.notifier).clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить'),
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
        labelStyle: const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        suffixText: 'м',
        suffixStyle:
            const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      ),
    );
  }
}
