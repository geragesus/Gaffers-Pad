import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/shot.dart';
import '../../services/shot_controller.dart';
import '../../services/undo_manager.dart';

/// Лента кадров внизу «Раскадровки» (Шаг 2): карточки кадров,
/// «+ Новый кадр», дублирование, перестановка, удаление, откат структуры.
/// Миниатюры — заглушки до Фазы 6 (рендер из камеры кадра).
class ShotFilmstrip extends ConsumerWidget {
  const ShotFilmstrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final structure = ref.watch(shotControllerProvider);
    final scene = structure.currentScene;
    final shots = scene?.shots ?? const <Shot>[];
    final controller = ref.read(shotControllerProvider.notifier);

    return Container(
      color: const Color(0xFF1E1E1E),
      child: Column(
        children: [
          Container(
            height: 34,
            color: const Color(0xFF252526),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              const Text('Кадры',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              if (ref.watch(undoManagerProvider).canUndo)
                TextButton.icon(
                  onPressed: () =>
                      ref.read(undoManagerProvider.notifier).undo(),
                  icon: const Icon(Icons.undo, size: 14),
                  label: const Text('Отменить',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => controller.addShot(),
                icon: const Icon(Icons.add, size: 14),
                label:
                    const Text('Новый кадр', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
              ),
            ]),
          ),
          Expanded(
            child: shots.isEmpty
                ? const Center(
                    child: Text(
                      'Кадров пока нет. Нажмите «Новый кадр».',
                      style: TextStyle(fontSize: 12.5, color: Colors.white54),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(8),
                    itemCount: shots.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (ctx, i) {
                      if (i == shots.length) {
                        return InkWell(
                          onTap: () => controller.addShot(),
                          child: Container(
                            width: 72,
                            decoration: BoxDecoration(
                              border: Border.all(color: Colors.white24),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add, size: 22),
                                SizedBox(height: 4),
                                Text('+ Новый кадр',
                                    style: TextStyle(fontSize: 10)),
                              ],
                            ),
                          ),
                        );
                      }
                      final shot = shots[i];
                      final selected = shot.id == structure.currentShotId;
                      return InkWell(
                        onTap: () => controller.switchToShot(shot.id),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 120,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF2E7CC2).withValues(alpha: 0.30)
                                : const Color(0xFF2A2D33),
                            border: Border.all(
                                color: selected
                                    ? const Color(0xFF8EC9FF)
                                    : Colors.white12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Заглушка миниатюры (рендер — Фаза 6).
                              Container(
                                height: 36,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF3A3F4A), Color(0xFF25282E)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                alignment: Alignment.center,
                                child: Text(shot.number,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700)),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${shot.type.labelRu} · ${shot.durationSeconds.toStringAsFixed(0)} с · ${shot.format}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 10.5, color: Colors.white70),
                              ),
                              const Spacer(),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  _miniBtn(
                                      Icons.arrow_upward,
                                      i == 0
                                          ? null
                                          : () =>
                                              controller.moveShot(shot.id, -1)),
                                  _miniBtn(
                                      Icons.arrow_downward,
                                      i == shots.length - 1
                                          ? null
                                          : () =>
                                              controller.moveShot(shot.id, 1)),
                                  _miniBtn(Icons.copy,
                                      () => controller.duplicateShot(shot.id)),
                                  _miniBtn(
                                      Icons.delete_outline,
                                      () =>
                                          controller.removeShot(shot.id)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _miniBtn(IconData icon, VoidCallback? onTap) {
    return IconButton(
      icon: Icon(icon, size: 15),
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: EdgeInsets.zero,
      color: onTap == null ? Colors.white24 : null,
    );
  }
}
