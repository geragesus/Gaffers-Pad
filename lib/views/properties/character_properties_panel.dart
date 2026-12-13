import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/character_record.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';

/// Панель свойств персонажа (R5, C1): внешность на базе единой модели.
/// Цвета — пресеты-свотчи; рост и пол синхронизируются со связанным актёром.
class CharacterPropertiesPanel extends ConsumerStatefulWidget {
  final String characterId;

  const CharacterPropertiesPanel({super.key, required this.characterId});

  @override
  ConsumerState<CharacterPropertiesPanel> createState() =>
      _CharacterPropertiesPanelState();
}

class _CharacterPropertiesPanelState
    extends ConsumerState<CharacterPropertiesPanel> {
  late final TextEditingController _nameCtrl;
  String? _syncedId;

  static const _skinPalette = [
    0xFFF1C27D, 0xFFE0AC69, 0xFFC68642, 0xFF8D5524, 0xFF6B4423, 0xFFFFDBAC,
  ];
  static const _hairPalette = [
    0xFF1A1A1A, 0xFF4A3423, 0xFF8B5A2B, 0xFFD9B380, 0xFFB0B0B0, 0xFF8B0000,
  ];
  static const _clothPalette = [
    0xFF3355AA, 0xFFAA3333, 0xFF33AA55, 0xFF333333, 0xFFEEEEEE, 0xFFAA8833,
    0xFF7733AA, 0xFFAA7733,
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _update(CharacterRecord Function(CharacterRecord) transform,
      {bool record = true}) {
    final scene = ref.read(sceneControllerProvider);
    final idx = scene.characters.indexWhere((c) => c.id == widget.characterId);
    if (idx < 0) return;
    if (record) {
      ref.read(undoManagerProvider.notifier).recordAction(scene);
    }
    ref.read(sceneControllerProvider.notifier).update((s) {
      final updatedChar = transform(s.characters[idx]);
      var next = s.upsertCharacter(updatedChar);
      final actorId = updatedChar.actorId;
      if (actorId != null) {
        final ai = next.actors.indexWhere((a) => a.id == actorId);
        if (ai >= 0) {
          next = next.updateActorAt(
            ai,
            next.actors[ai].copyWith(
              height: updatedChar.height,
              modelVariant: updatedChar.gender,
            ),
          );
        }
      }
      return next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    final character =
        scene.characters.where((c) => c.id == widget.characterId).firstOrNull;
    if (character == null) return const SizedBox.shrink();
    if (_syncedId != character.id) {
      _syncedId = character.id;
      _nameCtrl.text = character.name;
    }

    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        );

    Widget colorRow(String label, int current, List<int> palette,
        void Function(int) onPick) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            SizedBox(
                width: 62,
                child: Text(label,
                    style: const TextStyle(
                        fontSize: 12, color: AppTheme.textDisabled))),
            for (final argb in palette)
              InkWell(
                onTap: () => onPick(argb),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 24,
                  height: 24,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: Color(argb),
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: current == argb
                            ? Colors.white
                            : Colors.white24,
                        width: current == argb ? 2.4 : 1),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Персонаж',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        TextField(
          controller: _nameCtrl,
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) {
              _update((c) => c.copyWith(name: v.trim()));
            }
          },
          style: const TextStyle(fontSize: 12),
          decoration: deco('Имя'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: character.gender,
          isDense: true,
          decoration: deco('Пол'),
          items: const [
            DropdownMenuItem(value: 'f', child: Text('Женщина')),
            DropdownMenuItem(value: 'm', child: Text('Мужчина')),
          ],
          onChanged: (v) {
            if (v != null) _update((c) => c.copyWith(gender: v));
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: character.ageGroup,
          isDense: true,
          decoration: deco('Возраст'),
          items: const [
            DropdownMenuItem(value: 'child', child: Text('Ребёнок')),
            DropdownMenuItem(value: 'teen', child: Text('Подросток')),
            DropdownMenuItem(value: 'adult', child: Text('Взрослый')),
            DropdownMenuItem(value: 'elderly', child: Text('Пожилой')),
          ],
          onChanged: (v) {
            if (v != null) _update((c) => c.copyWith(ageGroup: v));
          },
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: character.build,
          isDense: true,
          decoration: deco('Телосложение'),
          items: const [
            DropdownMenuItem(value: 'slim', child: Text('Худощавое')),
            DropdownMenuItem(value: 'normal', child: Text('Обычное')),
            DropdownMenuItem(value: 'muscular', child: Text('Спортивное')),
            DropdownMenuItem(value: 'full', child: Text('Полное')),
          ],
          onChanged: (v) {
            if (v != null) _update((c) => c.copyWith(build: v));
          },
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Рост',
                style:
                    TextStyle(fontSize: 12, color: AppTheme.textDisabled)),
            Text('${character.height.toStringAsFixed(2)} м',
                style: const TextStyle(fontSize: 12)),
          ],
        ),
        Slider(
          value: character.height.clamp(0.6, 2.2),
          min: 0.6,
          max: 2.2,
          divisions: 80,
          onChangeStart: (_) => ref
              .read(undoManagerProvider.notifier)
              .recordAction(ref.read(sceneControllerProvider)),
          onChanged: (v) => _update((c) => c.copyWith(height: v),
              record: false),
        ),
        colorRow('Кожа', character.skinColor, _skinPalette,
            (v) => _update((c) => c.copyWith(skinColor: v))),
        colorRow('Волосы', character.hairColor, _hairPalette,
            (v) => _update((c) => c.copyWith(hairColor: v))),
        colorRow('Верх', character.topColor, _clothPalette,
            (v) => _update((c) => c.copyWith(topColor: v))),
        colorRow('Низ', character.bottomColor, _clothPalette,
            (v) => _update((c) => c.copyWith(bottomColor: v))),
        colorRow('Обувь', character.shoeColor, _clothPalette,
            (v) => _update((c) => c.copyWith(shoeColor: v))),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          value: character.actorId ?? '',
          isDense: true,
          decoration: deco('Актёр в сцене'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Не связан')),
            for (final a in scene.actors)
              DropdownMenuItem(value: a.id, child: Text(a.name)),
          ],
          onChanged: (v) {
            if (v == null) return;
            final before = ref.read(sceneControllerProvider);
            ref.read(undoManagerProvider.notifier).recordAction(before);
            ref.read(sceneControllerProvider.notifier).update((s) {
              var next = s.upsertCharacter(character.copyWith(
                actorId: v.isEmpty ? null : v,
                clearActorId: v.isEmpty,
              ));
              final ai = next.actors.indexWhere((a) => a.id == v);
              if (ai >= 0) {
                next = next.updateActorAt(
                  ai,
                  next.actors[ai].copyWith(
                    characterId: character.id,
                    modelVariant: character.gender,
                    height: character.height,
                    name: next.actors[ai].name.isEmpty
                        ? character.name
                        : next.actors[ai].name,
                  ),
                );
              }
              return next;
            });
          },
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref.read(sceneControllerProvider.notifier).update((s) {
                var next = s.removeCharacter(character.id);
                next = next.copyWith(actors: [
                  for (final a in next.actors)
                    a.characterId == character.id
                        ? a.copyWith(clearCharacterId: true)
                        : a,
                ]);
                return next;
              });
              ref.read(selectionControllerProvider.notifier).clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить персонажа'),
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
