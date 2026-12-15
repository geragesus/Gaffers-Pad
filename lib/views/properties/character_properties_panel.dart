import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/cards.dart';
import '../../models/scene_objects/character_record.dart';
import '../../services/catalog_service.dart';
import '../../services/project_serializer.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/shot_controller.dart';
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
                            ? const Color(0xFFFFB454)
                            : const Color(0xFF38332A),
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
        _CharacterCardSection(characterId: character.id),
        _WardrobeSection(characterId: character.id),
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

/// Карточка персонажа для нейросети (Фаза B аниматика): описание, манера речи,
/// референс-картинки (копируются в cards/ рядом с файлом проекта).
class _CharacterCardSection extends ConsumerStatefulWidget {
  final String characterId;

  const _CharacterCardSection({required this.characterId});

  @override
  ConsumerState<_CharacterCardSection> createState() =>
      _CharacterCardSectionState();
}

class _CharacterCardSectionState extends ConsumerState<_CharacterCardSection> {
  final _nnCtrl = TextEditingController();
  final _speechCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String? _cardId;

  @override
  void dispose() {
    _nnCtrl.dispose();
    _speechCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  String? get _projectPath => ref.read(projectServiceProvider).currentFilePath;

  bool _refExists(String stored) {
    if (!stored.startsWith('cards/')) return File(stored).existsSync();
    final projectPath = _projectPath;
    if (projectPath == null) return true;
    final dir = File(projectPath).parent.path;
    return File('$dir${Platform.pathSeparator}$stored').existsSync();
  }

  Future<void> _addReference(CharacterCard card) async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Референс-картинка персонажа',
      type: FileType.image,
      allowMultiple: false,
    );
    final source = picked?.files.firstOrNull?.path;
    if (source == null || !mounted) return;
    var stored = source;
    final projectPath = _projectPath;
    if (projectPath != null) {
      try {
        final projectDir = File(projectPath).parent;
        final cardsDir = Directory(
            '${projectDir.path}${Platform.pathSeparator}cards');
        await cardsDir.create(recursive: true);
        final base = source.split(RegExp(r'[\\/]')).last;
        final dest = File('${cardsDir.path}${Platform.pathSeparator}$base');
        if (!await dest.exists()) await File(source).copy(dest.path);
        stored = 'cards/$base';
      } catch (_) {
        // Не удалось скопировать — храним исходный путь как есть.
      }
    }
    if (!mounted) return;
    ref.read(shotControllerProvider.notifier).updateCharacterCard(
          card.id,
          (c) => c.copyWith(referenceImages: [...c.referenceImages, stored]),
        );
  }

  Widget _field(String label, TextEditingController ctrl,
      void Function(String) onCommit,
      {int lines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        maxLines: lines,
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(
          labelText: label,
          labelStyle:
              const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          border: const OutlineInputBorder(),
          filled: true,
          fillColor: const Color(0xFF1A1A1A),
        ),
        onSubmitted: onCommit,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    final card = structure.characterCards
        .where((c) => c.characterRecordId == widget.characterId)
        .firstOrNull;
    if (card != null && _cardId != card.id) {
      _cardId = card.id;
      _nnCtrl.text = card.nnDescription;
      _speechCtrl.text = card.speechManner;
      _notesCtrl.text = card.notes;
    }
    final ctrl = ref.read(shotControllerProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('Карточка для нейросети',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        if (card == null)
          OutlinedButton.icon(
            onPressed: () =>
                ctrl.createCharacterCardFromRecord(widget.characterId),
            icon: const Icon(Icons.add_card_outlined, size: 15),
            label: const Text('Создать карточку персонажа'),
          )
        else ...[
          _field('Описание для нейросети', _nnCtrl,
              (v) => ctrl.updateCharacterCard(card.id, (c) => c.copyWith(nnDescription: v)),
              lines: 3),
          _field('Манера речи и голос', _speechCtrl,
              (v) => ctrl.updateCharacterCard(card.id, (c) => c.copyWith(speechManner: v))),
          _field('Заметки', _notesCtrl,
              (v) => ctrl.updateCharacterCard(card.id, (c) => c.copyWith(notes: v)),
              lines: 2),
          for (final path in card.referenceImages)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                const Icon(Icons.image_outlined, size: 15),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(path.split('/').last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12)),
                ),
                if (!_refExists(path))
                  const Text('файл не найден',
                      style:
                          TextStyle(fontSize: 11, color: Color(0xFFFFAB91))),
              ]),
            ),
          OutlinedButton.icon(
            onPressed: () => _addReference(card),
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 15),
            label: const Text('Добавить референс…'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => ctrl.deleteCharacterCard(card.id),
            icon: const Icon(Icons.delete_outline, size: 15),
            label: const Text('Удалить карточку'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          ),
        ],
      ],
    );
  }
}

/// Гардероб актёра из каталога пака (Фаза F): вещи надеваются на модель
/// в 3D (экспорт actors[].wardrobe). Правки — через общую undo-историю.
class _WardrobeSection extends ConsumerWidget {
  final String characterId;

  const _WardrobeSection({required this.characterId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = ref.watch(sceneControllerProvider);
    final record =
        scene.characters.where((c) => c.id == characterId).firstOrNull;
    final actorId = record?.actorId;
    if (actorId == null) return const SizedBox.shrink();
    final ai = scene.actors.indexWhere((a) => a.id == actorId);
    if (ai < 0) return const SizedBox.shrink();
    final actor = scene.actors[ai];
    final entries = ref.watch(catalogEntriesProvider).valueOrNull ?? const [];
    final wardrobeEntries =
        entries.where((e) => e.category == 'wardrobe').toList();
    final nameOf = {
      for (final e in entries) e.stem: e.displayName,
    };

    void commit(List<String> stems) {
      final before = ref.read(sceneControllerProvider);
      ref.read(undoManagerProvider.notifier).recordAction(before);
      ref.read(sceneControllerProvider.notifier).update(
            (s) => s.updateActorAt(
                ai, actor.copyWith(wardrobeStems: stems)),
          );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('ГАРДЕРОБ',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.1,
                color: AppTheme.textSecondary)),
        const SizedBox(height: 6),
        if (actor.wardrobeStems.isEmpty)
          const Text('Вещей нет — актёр в базовой модели.',
              style: TextStyle(fontSize: 12, color: AppTheme.textDisabled))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final stem in actor.wardrobeStems)
                InputChip(
                  label: Text(nameOf[stem] ?? stem,
                      style: const TextStyle(fontSize: 11)),
                  onDeleted: () => commit(
                      actor.wardrobeStems.where((s) => s != stem).toList()),
                ),
            ],
          ),
        if (wardrobeEntries.isNotEmpty) ...[
          const SizedBox(height: 6),
          PopupMenuButton<String>(
            tooltip: 'Добавить вещь гардероба',
            onSelected: (stem) =>
                commit([...actor.wardrobeStems, stem]),
            itemBuilder: (_) => [
              for (final e in wardrobeEntries)
                if (!actor.wardrobeStems.contains(e.stem))
                  PopupMenuItem(value: e.stem, child: Text(e.displayName)),
            ],
            child: const Chip(
              avatar: Icon(Icons.checkroom_outlined, size: 15),
              label: Text('Добавить вещь…'),
            ),
          ),
        ],
      ],
    );
  }
}
