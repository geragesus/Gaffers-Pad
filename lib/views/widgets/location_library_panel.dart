import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/location_service.dart';
import '../../models/project/location.dart';
import '../../theme/app_theme.dart';

/// Панель библиотеки локаций.
///
/// Реализует требования:
/// - 30.4: Поиск и фильтрация локаций
/// - 51.2: Поиск по имени и описанию
/// - 51.3: Фильтрация по тегам с поддержкой AND/OR логики
class LocationLibraryPanel extends ConsumerStatefulWidget {
  const LocationLibraryPanel({super.key});

  @override
  ConsumerState<LocationLibraryPanel> createState() =>
      _LocationLibraryPanelState();
}

class _LocationLibraryPanelState extends ConsumerState<LocationLibraryPanel> {
  final _searchController = TextEditingController();
  final List<String> _activeTags = [];
  String _searchQuery = '';
  TagFilterMode _tagFilterMode = TagFilterMode.and;

  @override
  void initState() {
    super.initState();
    // Загружаем библиотеку при открытии панели
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(locationServiceProvider).load().then((_) {
        if (mounted) setState(() {});
      });
    });
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text;
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Собрать все уникальные теги из всех локаций
  List<String> _allTags(List<Location> locations) {
    final tags = <String>{};
    for (final loc in locations) {
      tags.addAll(loc.tags);
    }
    return tags.toList()..sort();
  }

  /// Открыть диалог добавления текущей сцены как локации
  Future<void> _showAddDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final tagsCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить как локацию'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Название',
                hintText: 'Например: Студия А',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: 'Описание',
                hintText: 'Краткое описание локации',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: tagsCtrl,
              decoration: const InputDecoration(
                labelText: 'Теги (через запятую)',
                hintText: 'студия, интерьер, большая',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );

    if (confirmed == true && nameCtrl.text.isNotEmpty) {
      final tags = tagsCtrl.text
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();

      await ref.read(locationServiceProvider).saveCurrentAsLocation(
            nameCtrl.text.trim(),
            description: descCtrl.text.trim(),
            tags: tags,
          );

      // Обновляем UI после сохранения
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.read(locationServiceProvider);
    final allLocations = service.locations;
    final allTags = _allTags(allLocations);
    final filtered = service.search(
      _searchQuery,
      tags: _activeTags,
      tagFilterMode: _tagFilterMode,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Кнопка добавления текущей сцены ──────────────────────────
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _showAddDialog(context),
            icon: const Icon(Icons.add_location_alt_outlined, size: 16),
            label: const Text('Добавить текущую сцену'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 8),
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // ── Поиск ─────────────────────────────────────────────────────
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Поиск локаций...',
            prefixIcon: const Icon(Icons.search, size: 16),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 14),
                    onPressed: () {
                      _searchController.clear();
                    },
                  )
                : null,
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),

        // ── Фильтр по тегам ───────────────────────────────────────────
        if (allTags.isNotEmpty) ...[
          // Заголовок с переключателем AND/OR
          Row(
            children: [
              const Text(
                'Теги:',
                style: TextStyle(fontSize: 11, color: Colors.white54),
              ),
              const Spacer(),
              if (_activeTags.isNotEmpty) ...[
                _TagFilterModeToggle(
                  mode: _tagFilterMode,
                  onChanged: (mode) => setState(() => _tagFilterMode = mode),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: allTags.map((tag) {
              final isActive = _activeTags.contains(tag);
              return FilterChip(
                label: Text(tag, style: const TextStyle(fontSize: 10)),
                selected: isActive,
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _activeTags.add(tag);
                    } else {
                      _activeTags.remove(tag);
                      // Если тегов не осталось — сбрасываем режим на AND
                      if (_activeTags.isEmpty) {
                        _tagFilterMode = TagFilterMode.and;
                      }
                    }
                  });
                },
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
        ],

        // ── Список локаций ────────────────────────────────────────────
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              allLocations.isEmpty
                  ? 'Библиотека локаций пуста.\nСохраните текущую сцену как локацию.'
                  : 'Локации не найдены.',
              style: const TextStyle(fontSize: 11, color: Colors.white38),
              textAlign: TextAlign.center,
            ),
          )
        else
          ...filtered.map((location) => _LocationCard(
                location: location,
                onApply: () {
                  service.applyLocation(location);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Локация «${location.name}» применена'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                onUseForNewShot: () async {
                  await _showUseForNewShotDialog(context, service, location);
                },
                onRemove: () async {
                  await service.remove(location.id);
                  if (mounted) setState(() {});
                },
              )),
      ],
    );
  }

  /// Диалог создания нового шота с применением локации (Req 30.1, 31.4).
  Future<void> _showUseForNewShotDialog(
    BuildContext context,
    LocationService service,
    Location location,
  ) async {
    final numberCtrl = TextEditingController();
    final descCtrl = TextEditingController(text: 'Локация: ${location.name}');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новый шот с локацией'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Создать новый шот с геометрией локации «${location.name}».\n'
              'Приборы, актёры и камеры НЕ переносятся — '
              'шот начинается с чистого листа (Req 31.4).',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: numberCtrl,
              decoration: const InputDecoration(
                labelText: 'Номер шота (необязательно)',
                hintText: 'Например: 2A',
                isDense: true,
              ),
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: 'Описание',
                isDense: true,
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.add_photo_alternate_outlined, size: 16),
            label: const Text('Создать шот'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      service.applyLocationToNewShot(
        location,
        shotNumber:
            numberCtrl.text.trim().isEmpty ? null : numberCtrl.text.trim(),
        description: descCtrl.text.trim(),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Новый шот с локацией «${location.name}» создан'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}

/// Переключатель режима фильтрации тегов (AND / OR).
class _TagFilterModeToggle extends StatelessWidget {
  final TagFilterMode mode;
  final ValueChanged<TagFilterMode> onChanged;

  const _TagFilterModeToggle({
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Режим:',
          style: TextStyle(fontSize: 10, color: Colors.white38),
        ),
        const SizedBox(width: 4),
        _ModeButton(
          label: 'И',
          tooltip: 'Все теги (AND)',
          isActive: mode == TagFilterMode.and,
          onTap: () => onChanged(TagFilterMode.and),
        ),
        const SizedBox(width: 2),
        _ModeButton(
          label: 'ИЛИ',
          tooltip: 'Любой тег (OR)',
          isActive: mode == TagFilterMode.or,
          onTap: () => onChanged(TagFilterMode.or),
        ),
      ],
    );
  }
}

/// Кнопка выбора режима фильтрации.
class _ModeButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool isActive;
  final VoidCallback onTap;

  const _ModeButton({
    required this.label,
    required this.tooltip,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: isActive
                ? AppTheme.primary.withValues(alpha: 0.3)
                : AppTheme.surfaceVariant.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(
              color: isActive
                  ? AppTheme.primary.withValues(alpha: 0.6)
                  : AppTheme.gridMajor,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: isActive ? AppTheme.info : AppTheme.textDisabled,
              fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}

/// Карточка одной локации в списке.
class _LocationCard extends StatelessWidget {
  final Location location;
  final VoidCallback onApply;
  final VoidCallback onUseForNewShot;
  final VoidCallback onRemove;

  const _LocationCard({
    required this.location,
    required this.onApply,
    required this.onUseForNewShot,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariant.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.gridMajor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Название
          Text(
            location.name,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),

          // Описание
          if (location.description.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              location.description,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // Теги
          if (location.tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: location.tags
                  .map((tag) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2196F3).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Text(
                          tag,
                          style: const TextStyle(fontSize: 9, color: AppTheme.info),
                        ),
                      ))
                  .toList(),
            ),
          ],

          // Статистика
          const SizedBox(height: 4),
          Text(
            'Стен: ${location.walls.length}  '
            'Проёмов: ${location.openings.length}  '
            'Мебели: ${location.furniture.length}',
            style: const TextStyle(fontSize: 10, color: Colors.white38),
          ),

          // Кнопки действий
          const SizedBox(height: 6),
          // Строка 1: Применить к текущей сцене + Удалить
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 28,
                  child: ElevatedButton(
                    onPressed: onApply,
                    style: ElevatedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                    child: const Text('Применить'),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 28,
                width: 28,
                child: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 14),
                  onPressed: onRemove,
                  padding: EdgeInsets.zero,
                  tooltip: 'Удалить',
                  color: AppTheme.error.withValues(alpha: 0.7),
                  style: IconButton.styleFrom(
                    backgroundColor: AppTheme.error.withValues(alpha: 0.1),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Строка 2: Новый шот с этой локацией (Req 31.4)
          SizedBox(
            width: double.infinity,
            height: 26,
            child: OutlinedButton.icon(
              onPressed: onUseForNewShot,
              icon: const Icon(Icons.add_to_photos_outlined, size: 13),
              label: const Text('Новый шот'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                textStyle: const TextStyle(fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
