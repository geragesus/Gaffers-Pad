import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/actor.dart';
import '../../services/auto_keyframe_service.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';

/// Панель свойств актёра.
class ActorPropertiesPanel extends ConsumerStatefulWidget {
  final int actorIndex;
  const ActorPropertiesPanel({super.key, required this.actorIndex});

  @override
  ConsumerState<ActorPropertiesPanel> createState() =>
      _ActorPropertiesPanelState();
}

class _ActorPropertiesPanelState extends ConsumerState<ActorPropertiesPanel> {
  late TextEditingController _nameCtrl;
  late TextEditingController _xCtrl;
  late TextEditingController _yCtrl;
  late TextEditingController _heightCtrl;
  Actor? _last;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _xCtrl = TextEditingController();
    _yCtrl = TextEditingController();
    _heightCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _xCtrl.dispose();
    _yCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  void _sync(Actor a) {
    if (_last == a) return;
    _last = a;
    _nameCtrl.text = a.name;
    _xCtrl.text = a.position.x.toStringAsFixed(2);
    _yCtrl.text = a.position.y.toStringAsFixed(2);
    _heightCtrl.text = a.height.toStringAsFixed(2);
  }

  void _apply(Actor current) {
    final x = double.tryParse(_xCtrl.text) ?? current.position.x;
    final y = double.tryParse(_yCtrl.text) ?? current.position.y;
    final h =
        (double.tryParse(_heightCtrl.text) ?? current.height).clamp(0.3, 3.0);
    final name =
        _nameCtrl.text.trim().isEmpty ? current.name : _nameCtrl.text.trim();
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    ref.read(sceneControllerProvider.notifier).update((s) => s.updateActorAt(
        widget.actorIndex,
        current.copyWith(name: name, position: Point(x, y), height: h)));
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.actorIndex >= scene.actors.length) {
      return const SizedBox.shrink();
    }
    final actor = scene.actors[widget.actorIndex];
    _sync(actor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.person, size: 15, color: Color(0xFFA8E6D5)),
          const SizedBox(width: 6),
          Expanded(
              child: Text(actor.name,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 12),
        _field('Имя', _nameCtrl, onDone: () => _apply(actor)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _field('X (м)', _xCtrl, onDone: () => _apply(actor))),
          const SizedBox(width: 6),
          Expanded(child: _field('Y (м)', _yCtrl, onDone: () => _apply(actor))),
        ]),
        const SizedBox(height: 8),
        _field('Рост (м)', _heightCtrl, onDone: () => _apply(actor)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: actor.modelVariant == 'f' ? 'f' : 'm',
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Модель в 3D',
            labelStyle: TextStyle(fontSize: 11, color: Colors.white54),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFF1A1A1A),
          ),
          items: const [
            DropdownMenuItem(value: 'm', child: Text('Мужчина', style: TextStyle(fontSize: 12))),
            DropdownMenuItem(value: 'f', child: Text('Женщина', style: TextStyle(fontSize: 12))),
          ],
          onChanged: (v) {
            if (v == null) return;
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update(
                  (s) => s.updateActorAt(widget.actorIndex,
                      actor.copyWith(modelVariant: v)),
                );
          },
        ),
        const SizedBox(height: 8),
        // Связь с персонажем (R5, C1)
        DropdownButtonFormField<String>(
          value: actor.characterId ?? '',
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'Персонаж',
            labelStyle: TextStyle(fontSize: 11, color: Colors.white54),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Color(0xFF1A1A1A),
          ),
          items: [
            const DropdownMenuItem(
                value: '', child: Text('Без персонажа', style: TextStyle(fontSize: 12))),
            for (final ch in ref.watch(sceneControllerProvider).characters)
              DropdownMenuItem(
                  value: ch.id,
                  child: Text(ch.name, style: const TextStyle(fontSize: 12))),
          ],
          onChanged: (v) {
            if (v == null) return;
            final before = ref.read(sceneControllerProvider);
            final character = before.characters
                .where((ch) => ch.id == v)
                .firstOrNull;
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update((s) {
              var next = s.updateActorAt(
                widget.actorIndex,
                actor.copyWith(
                  characterId: v.isEmpty ? null : v,
                  clearCharacterId: v.isEmpty,
                  modelVariant: character?.gender ?? actor.modelVariant,
                  height: character?.height ?? actor.height,
                ),
              );
              if (character != null) {
                next = next.upsertCharacter(
                    character.copyWith(actorId: actor.id));
              }
              return next;
            });
          },
        ),
        const SizedBox(height: 8),
        // Поворот с ползунком
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Направление',
              style: TextStyle(fontSize: 11, color: Colors.white54)),
          Text('${actor.rotation.round()}°',
              style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]),
        Slider(
          value: actor.rotation,
          min: 0,
          max: 360,
          divisions: 360,
          onChangeStart: (_) {
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
          },
          onChanged: (v) {
            ref.read(sceneControllerProvider.notifier).update((s) => s
                .updateActorAt(widget.actorIndex, actor.copyWith(rotation: v)));
            ref
                .read(autoKeyframeServiceProvider)
                .onPropertyChanged(actor.id, 'rotation', v);
          },
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.removeActorAt(widget.actorIndex));
              ref
                  .read(selectionControllerProvider.notifier)
                  .clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 14),
            label: const Text('Удалить актёра', style: TextStyle(fontSize: 11)),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
              minimumSize: const Size.fromHeight(32),
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(String label, TextEditingController ctrl,
          {VoidCallback? onDone}) =>
      TextFormField(
        controller: ctrl,
        onFieldSubmitted: (_) => onDone?.call(),
        onEditingComplete: () => onDone?.call(),
        onTapOutside: (_) => onDone?.call(),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(fontSize: 12),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        ),
      );
}
