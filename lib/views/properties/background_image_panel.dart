import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/background_image_service.dart';
import '../../services/scene_controller.dart';
import '../../services/undo_manager.dart';

/// Панель управления фоновым изображением.
///
/// Реализует требования 4.3–4.5:
/// - Масштаб (ширина в метрах)
/// - Позиция (X, Y)
/// - Прозрачность
class BackgroundImagePanel extends ConsumerStatefulWidget {
  const BackgroundImagePanel({super.key});

  @override
  ConsumerState<BackgroundImagePanel> createState() =>
      _BackgroundImagePanelState();
}

class _BackgroundImagePanelState extends ConsumerState<BackgroundImagePanel> {
  late TextEditingController _scaleCtrl;
  late TextEditingController _xCtrl;
  late TextEditingController _yCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = TextEditingController();
    _xCtrl = TextEditingController();
    _yCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    _xCtrl.dispose();
    _yCtrl.dispose();
    super.dispose();
  }

  void _applyChanges() {
    final scene = ref.read(sceneControllerProvider);
    final scale =
        (double.tryParse(_scaleCtrl.text) ?? scene.backgroundImageScale)
            .clamp(0.1, 1000.0);
    final x = double.tryParse(_xCtrl.text) ?? scene.backgroundImageOffsetX;
    final y = double.tryParse(_yCtrl.text) ?? scene.backgroundImageOffsetY;

    ref.read(undoManagerProvider.notifier).recordAction(scene);
    ref.read(sceneControllerProvider.notifier).update(
          (s) => s.copyWith(
            backgroundImageScale: scale,
            backgroundImageOffsetX: x,
            backgroundImageOffsetY: y,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    final hasImage = scene.backgroundImagePath != null;

    // Синхронизируем поля
    if (!_scaleCtrl.text.isNotEmpty ||
        double.tryParse(_scaleCtrl.text) != scene.backgroundImageScale) {
      _scaleCtrl.text = scene.backgroundImageScale.toStringAsFixed(2);
    }
    if (!_xCtrl.text.isNotEmpty ||
        double.tryParse(_xCtrl.text) != scene.backgroundImageOffsetX) {
      _xCtrl.text = scene.backgroundImageOffsetX.toStringAsFixed(2);
    }
    if (!_yCtrl.text.isNotEmpty ||
        double.tryParse(_yCtrl.text) != scene.backgroundImageOffsetY) {
      _yCtrl.text = scene.backgroundImageOffsetY.toStringAsFixed(2);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Фоновое изображение',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        if (!hasImage) ...[
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () =>
                  ref.read(backgroundImageServiceProvider).importImage(),
              icon: const Icon(Icons.image_outlined, size: 16),
              label: const Text('Импортировать изображение'),
            ),
          ),
        ] else ...[
          // Путь к файлу
          Text(
            scene.backgroundImagePath!.split(RegExp(r'[/\\]')).last,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 12),

          // Масштаб
          _Field('Ширина', _scaleCtrl, (_) => _applyChanges(), 'м'),
          const SizedBox(height: 8),

          // Позиция
          Row(children: [
            Expanded(child: _Field('X', _xCtrl, (_) => _applyChanges(), 'м')),
            const SizedBox(width: 8),
            Expanded(child: _Field('Y', _yCtrl, (_) => _applyChanges(), 'м')),
          ]),
          const SizedBox(height: 12),

          // Прозрачность
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Прозрачность', style: TextStyle(fontSize: 12)),
              Text(
                '${(scene.backgroundImageOpacity * 100).round()}%',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
            ],
          ),
          Slider(
            value: scene.backgroundImageOpacity,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChangeStart: (_) => ref
                .read(undoManagerProvider.notifier)
                .recordAction(ref.read(sceneControllerProvider)),
            onChanged: (v) => ref
                .read(sceneControllerProvider.notifier)
                .update((s) => s.copyWith(backgroundImageOpacity: v)),
          ),
          const SizedBox(height: 8),

          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    ref.read(backgroundImageServiceProvider).importImage(),
                icon: const Icon(Icons.swap_horiz, size: 14),
                label: const Text('Заменить', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () =>
                    ref.read(backgroundImageServiceProvider).removeImage(),
                icon: const Icon(Icons.delete_outline, size: 14),
                label: const Text('Удалить', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: const BorderSide(color: Colors.redAccent),
                ),
              ),
            ),
          ]),
        ],
      ],
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final TextEditingController ctrl;
  final ValueChanged<String> onSubmit;
  final String suffix;
  const _Field(this.label, this.ctrl, this.onSubmit, this.suffix);

  @override
  Widget build(BuildContext context) => TextField(
        controller: ctrl,
        onSubmitted: onSubmit,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        style: const TextStyle(fontSize: 12),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
          suffixText: suffix,
          suffixStyle: const TextStyle(fontSize: 11, color: Colors.white38),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          border: const OutlineInputBorder(),
        ),
      );
}
