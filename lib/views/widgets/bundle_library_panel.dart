import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/geometry/point.dart';
import '../../models/project/bundle.dart';
import '../../services/bundle_service.dart';
import '../../services/selection_controller.dart';

/// Панель библиотеки бандлов оборудования.
///
/// Реализует требования:
/// - 69.1: Сохранение выбранных объектов как именованного бандла
/// - 69.3: Библиотека бандлов с UI управления
/// - 69.4: Размещение бандла на сцене
class BundleLibraryPanel extends ConsumerStatefulWidget {
  const BundleLibraryPanel({super.key});

  @override
  ConsumerState<BundleLibraryPanel> createState() => _BundleLibraryPanelState();
}

class _BundleLibraryPanelState extends ConsumerState<BundleLibraryPanel> {
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    // Загружаем библиотеку при открытии панели
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(bundleServiceProvider).load().then((_) {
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

  /// Показать диалог сохранения выбранных объектов как бандла (Req 69.1).
  Future<void> _showSaveDialog(
    BuildContext context,
    Set<String> selectedIds,
  ) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сохранить как бандл'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Сохранить ${selectedIds.length} выбранных объектов '
                '(приборы, стойки, флаги) как именованный бандл.',
                style: const TextStyle(fontSize: 12, color: Colors.white70),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Название бандла',
                  hintText: 'Например: 3-точечное освещение',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(
                  labelText: 'Описание (необязательно)',
                  hintText: 'Краткое описание набора оборудования',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.save_outlined, size: 16),
            label: const Text('Сохранить'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed == true && nameCtrl.text.isNotEmpty && context.mounted) {
      await ref.read(bundleServiceProvider).saveAsBundle(
            nameCtrl.text.trim(),
            description: descCtrl.text.trim(),
            selectedIds: selectedIds,
          );
      if (mounted) setState(() {});
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Бандл «${nameCtrl.text.trim()}» сохранён'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.read(bundleServiceProvider);
    final selection = ref.watch(selectionControllerProvider);
    final filtered = service.search(_searchQuery);

    // Определяем, есть ли что сохранить как бандл
    final selectedIds = selection.selectedIds;
    final canSave = selectedIds.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Заголовок ────────────────────────────────────────────────
        Row(
          children: [
            const Text(
              'Бандлы',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            Tooltip(
              message: canSave
                  ? 'Сохранить выбранные объекты как бандл'
                  : 'Выберите объекты для сохранения',
              child: TextButton.icon(
                onPressed: canSave
                    ? () => _showSaveDialog(context, selectedIds)
                    : null,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text(
                  'Сохранить',
                  style: TextStyle(fontSize: 12),
                ),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Поиск ────────────────────────────────────────────────────
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Поиск бандлов...',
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

        // ── Счётчик ──────────────────────────────────────────────────
        Text(
          '${filtered.length} бандлов',
          style: const TextStyle(fontSize: 11, color: Colors.white38),
        ),
        const SizedBox(height: 4),

        // ── Список бандлов ───────────────────────────────────────────
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Column(
                children: [
                  const Icon(Icons.inventory_2_outlined,
                      size: 32, color: Colors.white24),
                  const SizedBox(height: 8),
                  Text(
                    service.bundles.isEmpty
                        ? 'Библиотека бандлов пуста.\nВыберите объекты и нажмите «Сохранить».'
                        : 'Бандлы не найдены.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.white38),
                  ),
                ],
              ),
            ),
          )
        else
          ...filtered.map((bundle) => _BundleCard(
                bundle: bundle,
                onPlace: () {
                  // Размещаем в центре сцены (0, 0)
                  ref.read(bundleServiceProvider).placeBundleAtCenter(bundle);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Бандл «${bundle.name}» размещён на сцене'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                onPlaceAt: (point) {
                  ref.read(bundleServiceProvider).placeBundle(bundle, point);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Бандл «${bundle.name}» размещён на сцене'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                onRemove: () async {
                  await ref.read(bundleServiceProvider).remove(bundle.id);
                  if (mounted) setState(() {});
                },
              )),
      ],
    );
  }
}

/// Диалог выбора позиции размещения бандла на сцене.
class BundlePlacementDialog extends StatefulWidget {
  const BundlePlacementDialog({super.key});

  @override
  State<BundlePlacementDialog> createState() => _BundlePlacementDialogState();
}

class _BundlePlacementDialogState extends State<BundlePlacementDialog> {
  final _xController = TextEditingController(text: '0');
  final _yController = TextEditingController(text: '0');

  @override
  void dispose() {
    _xController.dispose();
    _yController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Позиция размещения'),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Введите координаты точки размещения центра бандла (метры):',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _xController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'X (м)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _yController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Y (м)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        ElevatedButton(
          onPressed: () {
            final x = double.tryParse(_xController.text) ?? 0.0;
            final y = double.tryParse(_yController.text) ?? 0.0;
            Navigator.pop(context, Point(x, y));
          },
          child: const Text('Разместить'),
        ),
      ],
    );
  }
}

/// Карточка одного бандла в списке.
class _BundleCard extends StatelessWidget {
  final Bundle bundle;
  final VoidCallback onPlace;
  final ValueChanged<Point> onPlaceAt;
  final VoidCallback onRemove;

  const _BundleCard({
    required this.bundle,
    required this.onPlace,
    required this.onPlaceAt,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF38332A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Название + кнопка удаления
          Row(
            children: [
              const Icon(Icons.inventory_2_outlined,
                  size: 16, color: Colors.amber),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  bundle.name,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                width: 24,
                height: 24,
                child: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 14),
                  onPressed: onRemove,
                  padding: EdgeInsets.zero,
                  tooltip: 'Удалить',
                  color: Colors.red.shade300,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.red.withValues(alpha: 0.1),
                  ),
                ),
              ),
            ],
          ),

          // Описание
          if (bundle.description.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              bundle.description,
              style: const TextStyle(fontSize: 11, color: Colors.white54),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          // Статистика объектов
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              if (bundle.fixtureCount > 0)
                _StatBadge(
                  icon: Icons.lightbulb_outline,
                  label: '${bundle.fixtureCount}',
                  color: Colors.amber,
                ),
              if (bundle.standCount > 0)
                _StatBadge(
                  icon: Icons.height,
                  label: '${bundle.standCount}',
                  color: const Color(0xFFFFD9A0),
                ),
              if (bundle.flagCount > 0)
                _StatBadge(
                  icon: Icons.aspect_ratio_outlined,
                  label: '${bundle.flagCount}',
                  color: Colors.green.shade300,
                ),
            ],
          ),

          // Кнопки действий
          const SizedBox(height: 6),
          Row(
            children: [
              // Разместить в центре
              Expanded(
                child: SizedBox(
                  height: 28,
                  child: ElevatedButton.icon(
                    onPressed: onPlace,
                    icon: const Icon(Icons.add_location_alt_outlined, size: 13),
                    label: const Text('В центр'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              // Разместить по координатам
              SizedBox(
                height: 28,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final point = await showDialog<Point>(
                      context: context,
                      builder: (_) => const BundlePlacementDialog(),
                    );
                    if (point != null) onPlaceAt(point);
                  },
                  icon: const Icon(Icons.my_location, size: 13),
                  label: const Text('По коорд.'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Бейдж со статистикой объектов бандла.
class _StatBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _StatBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: color.withValues(alpha: 0.8)),
        const SizedBox(width: 3),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: color.withValues(alpha: 0.8)),
        ),
      ],
    );
  }
}
