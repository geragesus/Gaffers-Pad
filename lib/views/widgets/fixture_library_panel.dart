import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/geometry/point3d.dart';
import '../../services/library_manager.dart';
import '../../services/scene_controller.dart';
import '../../services/undo_manager.dart';
import 'catalog_pack_section.dart';

/// Панель библиотеки осветительных приборов с поддержкой импорта IES.
///
/// Реализует требования:
/// - 7.1: Библиотека приборов с фотометрическими данными
/// - 25.3: Поиск и фильтрация по названию, производителю, категории
/// - 67.1: Кнопка «Импорт IES»
/// - 67.2–67.5: Разбор IES-файла и добавление в библиотеку
class FixtureLibraryPanel extends ConsumerStatefulWidget {
  const FixtureLibraryPanel({super.key});

  @override
  ConsumerState<FixtureLibraryPanel> createState() =>
      _FixtureLibraryPanelState();
}

class _FixtureLibraryPanelState extends ConsumerState<FixtureLibraryPanel> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedCategory;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    // Загружаем библиотеку при первом открытии
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(libraryManagerProvider).loadFixtures().then((_) {
        if (mounted) setState(() {});
      });
    });
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Импортировать IES-файл (Req 67.1–67.5).
  Future<void> _importIes(BuildContext context) async {
    // Req 67.1: открыть диалог выбора .ies файла
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Импорт IES-файла',
      type: FileType.custom,
      allowedExtensions: ['ies', 'IES'],
    );
    if (result == null || result.files.isEmpty) return;

    final path = result.files.first.path;
    if (path == null) return;

    // Запросить имя прибора у пользователя
    final fileName = result.files.first.name
        .replaceAll(RegExp(r'\.ies', caseSensitive: false), '')
        .replaceAll('_', ' ')
        .trim();

    if (!context.mounted) return;
    final customName = await _showNameDialog(context, fileName);
    if (customName == null) return; // пользователь отменил

    setState(() => _isImporting = true);
    try {
      // Req 67.2–67.4: парсинг и создание PhotometricData
      final manager = ref.read(libraryManagerProvider);
      await manager.importFromIes(
        path,
        customName: customName.isNotEmpty ? customName : null,
        manufacturer: 'Пользовательский',
        category: 'Импортированные',
      );

      if (context.mounted) {
        final warnings = manager.lastIesWarnings;
        if (warnings.isNotEmpty) {
          _showErrorDialog(
            context,
            'Внимание при импорте IES',
            '${warnings.join('\n')}\n\n'
            'Значения можно поправить в свойствах прибора после установки на план.',
          );
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Прибор «${customName.isNotEmpty ? customName : fileName}» добавлен в библиотеку'),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } on FormatException catch (e) {
      // Req 67.3: ошибки валидации формата
      if (context.mounted) {
        _showErrorDialog(context, 'Ошибка формата IES', e.message);
      }
    } catch (e) {
      if (context.mounted) {
        _showErrorDialog(context, 'Ошибка импорта', e.toString());
      }
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  /// Диалог ввода имени прибора.
  Future<String?> _showNameDialog(
      BuildContext context, String defaultName) async {
    final ctrl = TextEditingController(text: defaultName);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Импорт IES-прибора'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Введите название прибора:',
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.upload_file, size: 16),
            label: const Text('Импортировать'),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
          ),
        ],
      ),
    );
  }

  /// Диалог ошибки с подробным описанием.
  void _showErrorDialog(BuildContext context, String title, String message) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(
            message,
            style: const TextStyle(fontSize: 13, color: Colors.white70),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Разместить выбранный прибор в центре сцены.
  void _placeFixture(BuildContext context, FixtureLibraryEntry entry) {
    final fixture = entry.toFixture(
      id: 'fixture_${DateTime.now().millisecondsSinceEpoch}',
      position: const Point3D(0, 0, 2.5),
    );

    // Записываем текущее состояние для undo (Req 16.1)
    final currentScene = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(currentScene);

    // Добавляем прибор в сцену
    ref.read(sceneControllerProvider.notifier).update(
          (scene) => scene.copyWith(
            fixtures: [...scene.fixtures, fixture],
          ),
        );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Прибор «${entry.model}» добавлен на сцену'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final manager = ref.watch(libraryManagerProvider);
    final allFixtures = manager.fixtures;
    final categories = manager.categories;

    // Фильтрация
    final filtered = allFixtures.where((f) {
      final q = _searchQuery.toLowerCase();
      final matchesSearch = q.isEmpty ||
          f.model.toLowerCase().contains(q) ||
          f.manufacturer.toLowerCase().contains(q) ||
          f.category.toLowerCase().contains(q);
      final matchesCategory =
          _selectedCategory == null || f.category == _selectedCategory;
      return matchesSearch && matchesCategory;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CatalogPackSection(),
        const SizedBox(height: 6),
        // ── Заголовок + кнопка импорта IES ───────────────────────────────
        Row(
          children: [
            const Text(
              'Приборы',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Tooltip(
              message: 'Импорт IES-файла (Req 67.1)',
              child: _isImporting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton.icon(
                      onPressed: () => _importIes(context),
                      icon: const Icon(Icons.upload_file_outlined, size: 16),
                      label: const Text(
                        'Импорт IES',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Строка поиска ─────────────────────────────────────────────────
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Поиск приборов...',
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                  )
                : null,
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
        ),
        const SizedBox(height: 8),

        // ── Фильтр по категориям ──────────────────────────────────────────
        if (categories.isNotEmpty)
          SizedBox(
            height: 28,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _CategoryChip(
                  label: 'Все',
                  selected: _selectedCategory == null,
                  onTap: () => setState(() => _selectedCategory = null),
                ),
                ...categories.map(
                  (cat) => _CategoryChip(
                    label: cat,
                    selected: _selectedCategory == cat,
                    onTap: () => setState(() => _selectedCategory =
                        _selectedCategory == cat ? null : cat),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),

        // ── Счётчик результатов ───────────────────────────────────────────
        Text(
          '${filtered.length} приборов',
          style: const TextStyle(fontSize: 11, color: Colors.white38),
        ),
        const SizedBox(height: 4),

        // ── Список приборов ───────────────────────────────────────────────
        if (allFixtures.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Column(
                children: [
                  Icon(Icons.library_books_outlined,
                      size: 32, color: Colors.white24),
                  SizedBox(height: 8),
                  Text(
                    'Библиотека пуста.\nИспользуйте «Импорт IES» для добавления приборов.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.white38),
                  ),
                ],
              ),
            ),
          )
        else
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filtered.length,
            itemBuilder: (ctx, i) {
              final entry = filtered[i];
              return _FixtureListTile(
                entry: entry,
                onPlace: () => _placeFixture(context, entry),
              );
            },
          ),
      ],
    );
  }
}

// ── Чип категории ─────────────────────────────────────────────────────────

class _CategoryChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.primary.withAlpha(40)
                : Colors.transparent,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.white24,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Colors.white60,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Элемент списка прибора ────────────────────────────────────────────────

class _FixtureListTile extends StatelessWidget {
  final FixtureLibraryEntry entry;
  final VoidCallback onPlace;

  const _FixtureListTile({
    required this.entry,
    required this.onPlace,
  });

  @override
  Widget build(BuildContext context) {
    final pd = entry.photometricData;
    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: onPlace,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              // Иконка
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.amber.withAlpha(26),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(
                  Icons.lightbulb_outline,
                  size: 18,
                  color: Colors.amber,
                ),
              ),
              const SizedBox(width: 10),

              // Данные прибора
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.model,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w500),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      entry.manufacturer,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white54),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${pd.lumens.round()} лм · ${pd.beamAngle.round()}° · ${pd.colorTemperature} K',
                      style:
                          const TextStyle(fontSize: 10, color: Colors.white38),
                    ),
                  ],
                ),
              ),

              // Кнопка добавить
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 18),
                onPressed: onPlace,
                tooltip: 'Добавить на сцену',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
