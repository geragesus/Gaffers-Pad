import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/shot.dart';
import '../../services/fly_state.dart';
import '../../services/mise_playback.dart';
import '../../services/shot_controller.dart';
import '../../services/animatic_service.dart';
import '../../services/shot_thumbnail_store.dart';
import '../dialogs/animatic_export_dialog.dart';
import '../dialogs/shot_prompt_dialog.dart';
import '../../services/undo_manager.dart';
import '../../theme/app_theme.dart';
import 'mise_timeline.dart';

/// Панель внизу «Раскадровки»: 'frames' (лента) или 'timeline' (таймлайн с точками камеры).
final storyboardBottomModeProvider = StateProvider<String>((ref) => 'frames');

/// Лента кадров внизу «Раскадровки» (Шаг 2): карточки кадров,
/// «+ Новый кадр», дублирование, перестановка, удаление, откат структуры.
/// Миниатюры — рендер из камеры кадра в 3D (Шаг 6), кэш по сигнатуре снимка
/// кадра; пока 3D не снял кадр, карточка показывает его номер.
class ShotFilmstrip extends ConsumerWidget {
  const ShotFilmstrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final structure = ref.watch(shotControllerProvider);
    final scene = structure.currentScene;
    final shots = scene?.shots ?? const <Shot>[];
    final controller = ref.read(shotControllerProvider.notifier);
    final bottomMode = ref.watch(storyboardBottomModeProvider);
    final thumbTick = ref.watch(shotThumbnailTickProvider);
    final insideShot = ref.watch(storyboardInsideShotProvider);
    final currentShot = structure.currentShot;

    return Container(
      color: const Color(0xFF1E1E1E),
      child: Column(
        children: [
          Container(
            height: 34,
            color: const Color(0xFF252526),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
              if (insideShot && currentShot != null) ...[
                IconButton(
                  tooltip: 'Назад к сцене (Esc)',
                  icon: const Icon(Icons.arrow_back, size: 17),
                  onPressed: () => ref
                      .read(storyboardInsideShotProvider.notifier)
                      .state = false,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  padding: EdgeInsets.zero,
                ),
                Text(
                    'Сцена ${scene?.name ?? ''} › Кадр ${currentShot.number}',
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600)),
              ] else ...[
              const Text('Кадры',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(width: 10),
              // Селектор: лента кадров или таймлайн (Шаг 5, замечание пользователя).
              Container(
                height: 26,
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF38332A)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _seg('Кадры', 'frames', bottomMode, ref),
                    _seg('Таймлайн', 'timeline', bottomMode, ref),
                  ],
                ),
              ),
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
              const SizedBox(width: 24),
              if (currentShot != null)
                TextButton.icon(
                  onPressed: () {
                    controller.switchToShot(currentShot.id);
                    ref
                        .read(misePlaybackProvider.notifier)
                        .seek(currentShot.miseStart);
                    ref
                        .read(storyboardInsideShotProvider.notifier)
                        .state = true;
                  },
                  icon: const Icon(Icons.open_in_full, size: 14),
                  label: const Text('Открыть кадр',
                      style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => controller.addShotAtTime(
                    ref.read(misePlaybackProvider).time),
                icon: const Icon(Icons.add, size: 14),
                label:
                    const Text('Новый кадр', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => AnimaticExportDialog(
                    initialScope: currentShot != null
                        ? AnimaticScope.shot
                        : AnimaticScope.scene,
                    shotId: currentShot?.id,
                    sceneId: structure.currentSceneId,
                  ),
                ),
                icon: const Icon(Icons.movie_outlined, size: 14),
                label: const Text('Аниматик', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: currentShot == null
                    ? null
                    : () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              ShotPromptDialog(initialShotId: currentShot.id),
                        ),
                icon: const Icon(Icons.auto_awesome_outlined, size: 14),
                label: const Text('Промпт', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  minimumSize: const Size(0, 26),
                ),
              ),
              ],
                ],
              ),
            ),
          ),
          Expanded(
            child: insideShot && currentShot != null
                ? MiseTimelineWidget(
                    showShotBlocks: false,
                    shotWindow: currentShot,
                  )
                : bottomMode == 'timeline'
                ? const MiseTimelineWidget(replicasEditable: false)
                : shots.isEmpty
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
                          onTap: () => controller.addShotAtTime(
                              ref.read(misePlaybackProvider).time),
                          child: Container(
                            width: 72,
                            decoration: BoxDecoration(
                              border: Border.all(color: const Color(0xFF38332A)),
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
                                ? AppTheme.primary.withValues(alpha: 0.16)
                                : AppTheme.surfaceVariant,
                            border: Border.all(
                                color: selected
                                    ? AppTheme.primary
                                    : const Color(0xFF38332A)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Миниатюра из камеры кадра (Шаг 6); ключ — от
                              // сигнатуры снимка и тика кэша: новая миниатюра
                              // или изменившийся кадр пересоздают виджет.
                              _ShotThumbnail(
                                key: ValueKey(
                                    '${shot.id}-$thumbTick-${shotThumbnailSignature(shot)}'),
                                shot: shot,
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

  static Widget _seg(
      String label, String value, String current, WidgetRef ref) {
    final active = value == current;
    return InkWell(
      onTap: () =>
          ref.read(storyboardBottomModeProvider.notifier).state = value,
      child: Container(
        width: 78,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0x332E7CC2) : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(label,
            style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                color: active
                    ? const Color(0xFFFFD9A0)
                    : const Color(0xFFC9C9C9))),
      ),
    );
  }

  Widget _miniBtn(IconData icon, VoidCallback? onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        child: Icon(icon,
            size: 14, color: onTap == null ? Colors.white24 : null),
      ),
    );
  }
}

/// Миниатюра карточки кадра: PNG из кэша по сигнатуре снимка кадра.
/// Нет файла (3D ещё не снимал кадр) — номер кадра на градиенте, как раньше.
class _ShotThumbnail extends ConsumerStatefulWidget {
  final Shot shot;

  const _ShotThumbnail({super.key, required this.shot});

  @override
  ConsumerState<_ShotThumbnail> createState() => _ShotThumbnailState();
}

class _ShotThumbnailState extends ConsumerState<_ShotThumbnail> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final store = await ref.read(shotThumbnailStoreProvider.future);
      final bytes = await store.load(
          widget.shot.id, shotThumbnailSignature(widget.shot));
      if (!mounted || bytes == null) return;
      setState(() => _bytes = bytes);
    } catch (_) {
      // Кэш недоступен (нет каталога) — остаёмся с номером кадра.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3A3F4A), Color(0xFF25282E)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: _bytes != null
          ? Image.memory(_bytes!,
              width: double.infinity, height: 38, fit: BoxFit.cover,
              gaplessPlayback: true)
          : Text(widget.shot.number,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700)),
    );
  }
}
