import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/animation_exporter.dart';
import '../../services/animation_engine.dart';
import '../../services/scene_controller.dart';

/// Конфигурация экспорта, возвращаемая диалогом.
class AnimationExportConfig {
  /// Настройки экспорта.
  final AnimationExportSettings settings;

  /// Путь для сохранения MP4.
  final String outputPath;

  const AnimationExportConfig({
    required this.settings,
    required this.outputPath,
  });
}

/// Диалог настройки и запуска экспорта анимации в MP4.
///
/// Реализует требования:
/// - 60.3: Выбор разрешения (720p, 1080p, 4K)
/// - 60.4: Выбор частоты кадров (24, 25, 30, 60 fps)
/// - 60.5: Индикатор прогресса (текущий кадр / всего кадров)
class AnimationExportDialog extends ConsumerStatefulWidget {
  const AnimationExportDialog({super.key});

  @override
  ConsumerState<AnimationExportDialog> createState() =>
      _AnimationExportDialogState();
}

class _AnimationExportDialogState extends ConsumerState<AnimationExportDialog> {
  // Настройки
  AnimationResolution _resolution = AnimationResolution.hd1080;
  AnimationFrameRate _frameRate = AnimationFrameRate.fps24;
  AnimationQuality _quality = AnimationQuality.medium;
  double _duration = 10.0;

  // Состояние экспорта
  bool _exporting = false;
  int _currentFrame = 0;
  int _totalFrames = 0;
  String? _error;
  String? _successPath;

  String? _outputPath;

  // ── Выбор файла ──────────────────────────────────────────────────────────

  Future<void> _pickOutputFile() async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Сохранить анимацию как MP4',
      fileName: 'animation.mp4',
      type: FileType.custom,
      allowedExtensions: ['mp4'],
    );
    if (path != null) {
      setState(() {
        _outputPath = path.endsWith('.mp4') ? path : '$path.mp4';
        _error = null;
      });
    }
  }

  // ── Запуск экспорта ───────────────────────────────────────────────────────

  Future<void> _startExport() async {
    if (_outputPath == null) {
      setState(() => _error = 'Выберите файл для сохранения');
      return;
    }

    final settings = AnimationExportSettings(
      resolution: _resolution,
      frameRate: _frameRate,
      duration: _duration,
      quality: _quality,
    );

    final animation = ref.read(sceneAnimationProvider);
    final scene = ref.read(sceneControllerProvider);
    final exporter = ref.read(animationExporterProvider);

    setState(() {
      _exporting = true;
      _currentFrame = 0;
      _totalFrames = settings.totalFrames;
      _error = null;
      _successPath = null;
    });

    final result = await exporter.export(
      animation: animation,
      baseScene: scene,
      settings: settings,
      outputPath: _outputPath!,
      onProgress: (current, total) {
        // setState не вызывается из другого isolate, но здесь мы в том же.
        if (mounted) {
          setState(() {
            _currentFrame = current;
            _totalFrames = total;
          });
        }
      },
    );

    if (!mounted) return;

    setState(() {
      _exporting = false;
      if (result.success) {
        _successPath = result.outputPath;
      } else {
        _error = result.errorMessage;
      }
    });
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final animation = ref.watch(sceneAnimationProvider);

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.movie_creation_outlined, size: 20),
          SizedBox(width: 8),
          Text('Экспорт анимации'),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Разрешение (Req 60.3) ──────────────────────────────────
              const _SectionLabel('Разрешение'),
              const SizedBox(height: 6),
              _SegmentedRow<AnimationResolution>(
                options: AnimationResolution.values,
                selected: _resolution,
                label: (r) => r.label,
                onChanged:
                    _exporting ? null : (r) => setState(() => _resolution = r),
              ),

              const SizedBox(height: 16),

              // ── Частота кадров (Req 60.4) ──────────────────────────────
              const _SectionLabel('Частота кадров'),
              const SizedBox(height: 6),
              _SegmentedRow<AnimationFrameRate>(
                options: AnimationFrameRate.values,
                selected: _frameRate,
                label: (f) => f.label,
                onChanged:
                    _exporting ? null : (f) => setState(() => _frameRate = f),
              ),

              const SizedBox(height: 16),

              // ── Длительность ───────────────────────────────────────────
              _SectionLabel('Длительность: ${_duration.toStringAsFixed(1)} с'),
              const SizedBox(height: 4),
              Slider(
                value: _duration.clamp(1.0, 300.0),
                min: 1.0,
                max: 300.0,
                divisions: 299,
                label: '${_duration.toStringAsFixed(0)} с',
                onChanged:
                    _exporting ? null : (v) => setState(() => _duration = v),
              ),
              // Подсказка из текущей анимации
              if (animation.duration > 0)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact),
                    onPressed: _exporting
                        ? null
                        : () => setState(() => _duration = animation.duration),
                    child: Text(
                      'Использовать длину анимации '
                      '(${animation.duration.toStringAsFixed(1)} с)',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ),

              const SizedBox(height: 16),

              // ── Качество ────────────────────────────────────────────────
              const _SectionLabel('Качество'),
              const SizedBox(height: 6),
              _SegmentedRow<AnimationQuality>(
                options: AnimationQuality.values,
                selected: _quality,
                label: (q) => q.label,
                onChanged:
                    _exporting ? null : (q) => setState(() => _quality = q),
              ),

              const SizedBox(height: 20),
              const Divider(),
              const SizedBox(height: 12),

              // ── Выбор выходного файла ──────────────────────────────────
              const _SectionLabel('Файл для сохранения'),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _outputPath ?? 'Не выбран',
                      style: TextStyle(
                        fontSize: 13,
                        color:
                            _outputPath != null ? Colors.white : Colors.white54,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _exporting ? null : _pickOutputFile,
                    icon: const Icon(Icons.folder_open_outlined, size: 16),
                    label: const Text('Обзор…'),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // ── Итоговая информация ────────────────────────────────────
              _buildSummary(),

              // ── Прогресс экспорта (Req 60.5) ──────────────────────────
              if (_exporting) ...[
                const SizedBox(height: 16),
                _buildProgressSection(),
              ],

              // ── Ошибка ────────────────────────────────────────────────
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .error
                        .withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: Theme.of(context)
                          .colorScheme
                          .error
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 16,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // ── Успех ─────────────────────────────────────────────────
              if (_successPath != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border:
                        Border.all(color: Colors.green.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_outline,
                          size: 16, color: Colors.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Экспортировано: $_successPath',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.green),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _exporting ? null : () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
        ElevatedButton.icon(
          onPressed: (!_exporting && _outputPath != null) ? _startExport : null,
          icon: _exporting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.movie_creation_outlined, size: 16),
          label: Text(_exporting ? 'Экспорт…' : 'Экспортировать'),
        ),
      ],
    );
  }

  /// Сводная информация о параметрах экспорта.
  Widget _buildSummary() {
    final fps = _frameRate == AnimationFrameRate.fps24
        ? 24.0
        : _frameRate == AnimationFrameRate.fps25
            ? 25.0
            : _frameRate == AnimationFrameRate.fps30
                ? 30.0
                : 60.0;
    final frames = (_duration * fps).round();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 16, color: Colors.white54),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${_resolution.label}  •  ${_frameRate.label}  •  '
              '${_duration.toStringAsFixed(1)} с  •  $frames кадров',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }

  /// Секция прогресса экспорта (Req 60.5).
  Widget _buildProgressSection() {
    final progress = _totalFrames > 0 ? _currentFrame / _totalFrames : 0.0;
    final percent = (progress * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Рендеринг кадров…',
              style: TextStyle(fontSize: 13, color: Colors.white70),
            ),
            Text(
              'Кадр $_currentFrame из $_totalFrames ($percent%)',
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // LinearProgressIndicator с точным прогрессом (Req 60.5)
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress,
            backgroundColor: Colors.white12,
            minHeight: 6,
          ),
        ),
      ],
    );
  }
}

// ── Вспомогательные виджеты ───────────────────────────────────────────────

/// Метка раздела.
class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      );
}

/// Строка кнопок-сегментов для выбора одного значения из нескольких.
class _SegmentedRow<T> extends StatelessWidget {
  final List<T> options;
  final T selected;
  final String Function(T) label;
  final void Function(T)? onChanged;

  const _SegmentedRow({
    required this.options,
    required this.selected,
    required this.label,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: options.map((opt) {
        final isSelected = opt == selected;
        return ChoiceChip(
          label: Text(label(opt), style: const TextStyle(fontSize: 12)),
          selected: isSelected,
          onSelected: onChanged != null ? (_) => onChanged!(opt) : null,
          visualDensity: VisualDensity.compact,
          selectedColor:
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
        );
      }).toList(),
    );
  }
}
