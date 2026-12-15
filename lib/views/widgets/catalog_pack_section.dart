/// Секция «Модели пака» в панели приборов (Фаза 3): каталог из
/// assets/catalog (STL-fallback конвертация), постановка на сцену с фотометрией
/// из манифеста одним шагом undo. Полноценные риги (ползунки узлов) появятся
/// после Blender 5.x пути — здесь статичные модели.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/catalog_service.dart';

/// Раскрываемый блок каталога пака в панели приборов вкладки «Свет».
const _categoryLabels = {
  'fixtures': 'Приборы',
  'stands': 'Стойки',
  'truss': 'Фермы',
  'modifiers': 'Модификаторы и грип',
  'cameras': 'Камеры и поддержка',
  'actors': 'Актёры',
  'wardrobe': 'Гардероб',
  'fabrics': 'Ткани и рамы',
  // Второй пак (город/мебель/архитектура) — manifests поверх того же каталога.
  'furniture': 'Мебель',
  'architecture': 'Архитектура',
  'city': 'Город и экстерьер',
  'decor': 'Декор',
  'rig_parts': 'Конструкции и камеры',
  'misc': 'Разное',
};

class CatalogPackSection extends ConsumerWidget {
  const CatalogPackSection({super.key});

  void _place(BuildContext context, WidgetRef ref, CatalogEntry e) {
    placeCatalogEntry(ProviderScope.containerOf(context), e);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('«${e.displayName}» добавлено на сцену'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncEntries = ref.watch(catalogEntriesProvider);
    // Material-обёртка: заголовок ExpansionTile — тоже ListTile, а панели
    // сидят в DecoratedBox с фоном (иначе debug-assert про ink splashes).
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Модели пака (каталог)',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      children: [
        asyncEntries.when(
          data: (entries) {
            if (entries.isEmpty) {
              return const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Каталог пуст',
                    style: TextStyle(fontSize: 12, color: Color(0xFF9E9E9E))),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in _categoryLabels.entries)
                  for (final e
                      in entries.where((x) => x.category == group.key))
                    // Material-обёртка: панель сидит в DecoratedBox с фоном,
                    // без неё ListTile ругается на невидимые ink-эффекты.
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: e.preview != null
                          ? Image.asset(
                              'assets/catalog/${e.preview}',
                              width: 36,
                              height: 36,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const Icon(
                                  Icons.view_in_ar_outlined,
                                  size: 20),
                            )
                          : const Icon(Icons.view_in_ar_outlined, size: 20),
                      title: Text(e.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                      subtitle: Text(
                        [
                          if (e.powerW != null)
                            '${e.powerW!.toStringAsFixed(0)} Вт',
                          if (e.lumens != null)
                            '${e.lumens!.toStringAsFixed(0)} лм',
                          if (e.cctK != null) '${e.cctK} K',
                          if (e.maxHeightMm != null)
                            'до ${(e.maxHeightMm! / 1000).toStringAsFixed(1)} м',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFF9E9E9E)),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.add, size: 18),
                        tooltip: 'Поставить на сцену',
                        onPressed: () => _place(context, ref, e),
                      ),
                    ),
                    ),
              ],
            );
          },
          loading: () => const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(),
          ),
          error: (_, __) => const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Каталог недоступен',
                style: TextStyle(fontSize: 12, color: Color(0xFFFFAB91))),
          ),
        ),
      ],
      ),
    );
  }
}
