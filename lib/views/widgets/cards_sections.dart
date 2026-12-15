/// Секции карточек локаций и реквизита (Фаза B аниматика) для левой панели
/// раздела «Локация»: создание/правка/удаление одним шагом undo на операцию,
/// референс-картинки копируются в cards/ рядом с файлом проекта.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/project_serializer.dart';
import '../../services/shot_controller.dart';
import '../../theme/app_theme.dart';

InputDecoration _deco(String label) => InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 11, color: AppTheme.textDisabled),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      border: const OutlineInputBorder(),
      filled: true,
      fillColor: const Color(0xFF1A1A1A),
    );

Future<String?> _pickAndCopyReference(WidgetRef ref) async {
  final picked = await FilePicker.platform.pickFiles(
    dialogTitle: 'Референс-картинка',
    type: FileType.image,
    allowMultiple: false,
  );
  final source = picked?.files.firstOrNull?.path;
  if (source == null) return null;
  final projectPath = ref.read(projectServiceProvider).currentFilePath;
  if (projectPath == null) return source;
  try {
    final projectDir = File(projectPath).parent;
    final cardsDir =
        Directory('${projectDir.path}${Platform.pathSeparator}cards');
    await cardsDir.create(recursive: true);
    final base = source.split(RegExp(r'[\\/]')).last;
    final dest = File('${cardsDir.path}${Platform.pathSeparator}$base');
    if (!await dest.exists()) await File(source).copy(dest.path);
    return 'cards/$base';
  } catch (_) {
    return source;
  }
}

final _refExistsCache = <String, bool>{};

bool _refExists(WidgetRef ref, String stored) {
  final cached = _refExistsCache[stored];
  if (cached != null) return cached;
  final bool result;
  if (!stored.startsWith('cards/')) {
    result = File(stored).existsSync();
  } else {
    final projectPath = ref.read(projectServiceProvider).currentFilePath;
    if (projectPath == null) {
      result = true;
    } else {
      final dir = File(projectPath).parent.path;
      result = File('$dir${Platform.pathSeparator}$stored').existsSync();
    }
  }
  _refExistsCache[stored] = result;
  return result;
}

Widget _refRow(WidgetRef ref, String stored) {
  final missing = !_refExists(ref, stored);
  return Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(children: [
      const Icon(Icons.image_outlined, size: 15),
      const SizedBox(width: 6),
      Expanded(
        child: Text(stored.split('/').last,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12)),
      ),
      if (missing)
        const Text('файл не найден',
            style: TextStyle(fontSize: 11, color: Color(0xFFFFAB91))),
    ]),
  );
}

/// Карточки локаций: список, выбор, правка полей, референсы.
class LocationCardsSection extends ConsumerStatefulWidget {
  const LocationCardsSection({super.key});

  @override
  ConsumerState<LocationCardsSection> createState() =>
      _LocationCardsSectionState();
}

class _LocationCardsSectionState extends ConsumerState<LocationCardsSection> {
  String? _selectedId;
  final _descCtrl = TextEditingController();
  final _moodCtrl = TextEditingController();
  final _timeCtrl = TextEditingController();

  @override
  void dispose() {
    _descCtrl.dispose();
    _moodCtrl.dispose();
    _timeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    final cards = structure.locationCards;
    final ctrl = ref.read(shotControllerProvider.notifier);
    final selected = cards.where((c) => c.id == _selectedId).firstOrNull ??
        cards.firstOrNull;
    if (selected != null && _selectedId != selected.id) {
      _selectedId = selected.id;
      _descCtrl.text = selected.description;
      _moodCtrl.text = selected.lightingMood;
      _timeCtrl.text = '${selected.interiorExterior} ${selected.timeOfDay}'
          .trim();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Карточки локаций',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        for (final card in cards)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.landscape_outlined,
              size: 16,
              color: card.id == selected?.id ? null : AppTheme.textDisabled,
            ),
            title: Text(card.name.trim().isEmpty ? '(без названия)' : card.name,
                style: const TextStyle(fontSize: 12.5)),
            selected: card.id == selected?.id,
            onTap: () => setState(() => _selectedId = card.id),
          ),
        OutlinedButton.icon(
          onPressed: () {
            final id = ctrl.createLocationCard(
                name: 'Локация ${cards.length + 1}');
            setState(() => _selectedId = id);
          },
          icon: const Icon(Icons.add_location_alt_outlined, size: 15),
          label: const Text('Новая карточка локации'),
        ),
        if (selected != null) ...[
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey('loc-name-${selected.id}'),
            initialValue: selected.name,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Название'),
            onFieldSubmitted: (v) => ctrl.updateLocationCard(
                selected.id, (c) => c.copyWith(name: v)),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _descCtrl,
            maxLines: 3,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Описание'),
            onSubmitted: (v) => ctrl.updateLocationCard(
                selected.id, (c) => c.copyWith(description: v)),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _timeCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Интерьер/экстерьер и время суток'),
            onSubmitted: (v) {
              final parts = v.trim().split(RegExp(r'\s+'));
              ctrl.updateLocationCard(
                selected.id,
                (c) => c.copyWith(
                  interiorExterior: parts.isNotEmpty ? parts.first : '',
                  timeOfDay:
                      parts.length > 1 ? parts.sublist(1).join(' ') : '',
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _moodCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Настроение света'),
            onSubmitted: (v) => ctrl.updateLocationCard(
                selected.id, (c) => c.copyWith(lightingMood: v)),
          ),
          const SizedBox(height: 6),
          for (final path in selected.referenceImages) _refRow(ref, path),
          OutlinedButton.icon(
            onPressed: () async {
              final stored = await _pickAndCopyReference(ref);
              if (stored == null || !mounted) return;
              ctrl.updateLocationCard(
                selected.id,
                (c) => c.copyWith(
                    referenceImages: [...c.referenceImages, stored]),
              );
            },
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 15),
            label: const Text('Добавить референс…'),
          ),
          TextButton.icon(
            onPressed: () {
              ctrl.deleteLocationCard(selected.id);
              setState(() => _selectedId = null);
            },
            icon: const Icon(Icons.delete_outline, size: 15),
            label: const Text('Удалить карточку локации'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          ),
        ],
      ],
    );
  }
}

/// Карточки реквизита: список, выбор, правка, одна референс-картинка.
class PropCardsSection extends ConsumerStatefulWidget {
  const PropCardsSection({super.key});

  @override
  ConsumerState<PropCardsSection> createState() => _PropCardsSectionState();
}

class _PropCardsSectionState extends ConsumerState<PropCardsSection> {
  String? _selectedId;
  final _descCtrl = TextEditingController();

  @override
  void dispose() {
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    final cards = structure.propCards;
    final ctrl = ref.read(shotControllerProvider.notifier);
    final selected = cards.where((c) => c.id == _selectedId).firstOrNull ??
        cards.firstOrNull;
    if (selected != null && _selectedId != selected.id) {
      _selectedId = selected.id;
      _descCtrl.text = selected.description;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        const Text('Карточки реквизита',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        for (final card in cards)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.handyman_outlined,
              size: 16,
              color: card.id == selected?.id ? null : AppTheme.textDisabled,
            ),
            title: Text(card.name.trim().isEmpty ? '(без названия)' : card.name,
                style: const TextStyle(fontSize: 12.5)),
            selected: card.id == selected?.id,
            onTap: () => setState(() => _selectedId = card.id),
          ),
        OutlinedButton.icon(
          onPressed: () {
            final id = ctrl.createPropCard(name: 'Реквизит ${cards.length + 1}');
            setState(() => _selectedId = id);
          },
          icon: const Icon(Icons.add_box_outlined, size: 15),
          label: const Text('Новая карточка реквизита'),
        ),
        if (selected != null) ...[
          const SizedBox(height: 10),
          TextFormField(
            key: ValueKey('prop-name-${selected.id}'),
            initialValue: selected.name,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Название'),
            onFieldSubmitted: (v) => ctrl.updatePropCard(
                selected.id, (c) => c.copyWith(name: v)),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _descCtrl,
            maxLines: 2,
            style: const TextStyle(fontSize: 12.5),
            decoration: _deco('Описание'),
            onSubmitted: (v) => ctrl.updatePropCard(
                selected.id, (c) => c.copyWith(description: v)),
          ),
          const SizedBox(height: 6),
          if (selected.referenceImage != null)
            _refRow(ref, selected.referenceImage!),
          OutlinedButton.icon(
            onPressed: () async {
              final stored = await _pickAndCopyReference(ref);
              if (stored == null || !mounted) return;
              ctrl.updatePropCard(
                  selected.id, (c) => c.copyWith(referenceImage: stored));
            },
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 15),
            label: const Text('Референс-картинка…'),
          ),
          if (selected.referenceImage != null)
            TextButton.icon(
              onPressed: () => ctrl.updatePropCard(selected.id,
                  (c) => c.copyWith(clearReferenceImage: true)),
              icon: const Icon(Icons.image_not_supported_outlined, size: 15),
              label: const Text('Убрать картинку'),
            ),
          TextButton.icon(
            onPressed: () {
              ctrl.deletePropCard(selected.id);
              setState(() => _selectedId = null);
            },
            icon: const Icon(Icons.delete_outline, size: 15),
            label: const Text('Удалить карточку реквизита'),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
          ),
        ],
      ],
    );
  }
}
