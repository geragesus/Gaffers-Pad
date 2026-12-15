/// Секция «Модели пака» в панели приборов (Фаза 3): каталог из
/// assets/catalog (STL-fallback конвертация), постановка на сцену с фотометрией
/// из манифеста одним шагом undo. Полноценные риги (ползунки узлов) появятся
/// после Blender 5.x пути — здесь статичные модели.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/dimensions.dart';
import '../../models/geometry/point.dart';
import '../../models/geometry/point3d.dart';
import '../../models/scene_objects/fixture.dart';
import '../../models/scene_objects/photometric_data.dart';
import '../../models/scene_objects/stand.dart';
import '../../services/catalog_service.dart';
import '../../services/scene_controller.dart';
import '../../services/setup_templates.dart';
import '../../services/undo_manager.dart';

const _standTypesByStemPrefix = {
  '01': 'tripod',
  '02': 'c-stand',
  '12': 'combo',
  '13': 'lowboy',
  '14': 'baby',
  '15': 'mini',
  '16': 'crank',
  '17': 'boom',
  '18': 'rolling',
  '19': 'turtle',
  '20': 'ceiling',
};

/// Раскрываемый блок каталога пака в панели приборов вкладки «Свет».
class CatalogPackSection extends ConsumerWidget {
  const CatalogPackSection({super.key});

  void _place(BuildContext context, WidgetRef ref, CatalogEntry e) {
    final scene = ref.read(sceneControllerProvider);
    final pos = nextSetupPosition(scene);
    ref.read(undoManagerProvider.notifier).recordAction(scene);
    if (e.category == 'stands') {
      final prefix = e.stem.length >= 2 ? e.stem.substring(0, 2) : '';
      final minH = (e.minHeightMm ?? 800) / 1000;
      final maxH = (e.maxHeightMm ?? 3000) / 1000;
      final sizeZ = e.sizeMm != null && e.sizeMm!.length > 2
          ? e.sizeMm![2]
          : 2000.0;
      final current =
          (sizeZ / 1000).clamp(minH, maxH > minH ? maxH : minH);
      ref.read(sceneControllerProvider.notifier).update(
            (s) => s.addStand(Stand(
              id: const Uuid().v4(),
              type: _standTypesByStemPrefix[prefix] ?? 'combo',
              position: Point(pos.x, pos.y),
              currentHeight: current,
              maxHeight: maxH > minH ? maxH : minH,
              minHeight: minH,
              footprint: Dimensions(
                e.sizeMm != null && e.sizeMm!.length > 0
                    ? e.sizeMm![0] / 1000
                    : 0.8,
                e.sizeMm != null && e.sizeMm!.length > 1
                    ? e.sizeMm![1] / 1000
                    : 0.8,
              ),
              catalogStem: e.stem,
            )),
          );
    } else {
      final beam = e.beamAngleDeg ?? 45.0;
      ref.read(sceneControllerProvider.notifier).update(
            (s) => s.addFixture(Fixture(
              id: const Uuid().v4(),
              model: e.displayName,
              manufacturer: e.manufacturer ?? '',
              position: Point3D(pos.x, pos.y, 2.5),
              power: e.category == 'modifiers' ? 0 : 0.8,
              photometricData: PhotometricData(
                lumens: e.lumens ?? 1000,
                beamAngle: beam,
                fieldAngle: (beam * 1.8).clamp(10, 170),
                colorTemperature: e.cctK ?? 3200,
              ),
              catalogStem: e.stem,
            )),
          );
    }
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
    return ExpansionTile(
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
                for (final group in const [
                  ('fixtures', 'Приборы'),
                  ('stands', 'Стойки'),
                  ('modifiers', 'Модификаторы и грип'),
                ])
                  for (final e
                      in entries.where((x) => x.category == group.$1))
                    ListTile(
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
    );
  }
}
