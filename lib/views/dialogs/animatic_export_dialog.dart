/// Диалог экспорта аниматика из камеры (Фаза A): область (кадр/сцена/проект),
/// разрешение и FPS, оверлеи, паузы, путь к ffmpeg; прогресс и отмена.
/// Кадры снимает живой 3D-вид (animaticCaptureFnProvider) — если он не
/// смонтирован, диалог честно показывает инструкцию вместо тихого отказа.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/animatic_service.dart';
import '../../services/shot_controller.dart';

class AnimaticExportDialog extends ConsumerStatefulWidget {
  final AnimaticScope initialScope;
  final String? shotId;
  final String? sceneId;

  const AnimaticExportDialog({
    super.key,
    this.initialScope = AnimaticScope.shot,
    this.shotId,
    this.sceneId,
  });

  @override
  ConsumerState<AnimaticExportDialog> createState() =>
      _AnimaticExportDialogState();
}

class _AnimaticExportDialogState extends ConsumerState<AnimaticExportDialog> {
  late AnimaticScope _scope;
  int _widthPx = 1280;
  double _fps = 24;
  bool _showLabel = false;
  bool _showSubtitles = false;
  bool _showFixtures = false;
  final _pauseCtrl = TextEditingController(text: '0');
  final _ffmpegCtrl = TextEditingController();
  bool _running = false;
  bool _cancelRequested = false;
  double? _progress;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
  }

  @override
  void dispose() {
    _pauseCtrl.dispose();
    _ffmpegCtrl.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final capture = ref.read(animaticCaptureFnProvider);
    if (capture == null) {
      setState(() => _error =
          '3D-вид не загружен. Откройте раздел «Раскадровка» с видом 3D, '
          'дождитесь загрузки сцены и повторите экспорт аниматика оттуда.');
      return;
    }
    final structure = ref.read(shotControllerProvider);
    final shots = selectAnimaticShots(structure, _scope,
        shotId: widget.shotId, sceneId: widget.sceneId);
    if (shots.isEmpty) {
      setState(() => _error = 'Нет кадров в выбранной области.');
      return;
    }
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Аниматик (MP4)',
      fileName: 'animatic.mp4',
      type: FileType.custom,
      allowedExtensions: ['mp4'],
    );
    if (path == null || !mounted) return;

    setState(() {
      _running = true;
      _cancelRequested = false;
      _progress = 0;
      _error = null;
      _status = 'Рендер кадров из 3D…';
    });
    final ffmpegText = _ffmpegCtrl.text.trim();
    final settings = AnimaticSettings(
      widthPx: _widthPx,
      fps: _fps,
      showShotLabel: _showLabel,
      showSubtitles: _showSubtitles,
      showFixtures: _showFixtures,
      pauseBetweenShots:
          (double.tryParse(_pauseCtrl.text.replaceAll(',', '.')) ?? 0)
              .clamp(0, 30),
      ffmpegPath: ffmpegText.isEmpty ? null : ffmpegText,
    );
    final result = await exportAnimatic(
      shots: shots,
      capture: capture,
      settings: settings,
      outputPath: path,
      onProgress: (current, total) {
        if (!mounted) return;
        setState(() {
          _progress = total == 0 ? 0 : current / total;
          _status = 'Кадр $current из $total';
        });
      },
      shouldCancel: () => _cancelRequested,
    );
    if (!mounted) return;
    setState(() {
      _running = false;
      if (result.success) {
        _status = result.isPngSequence
            ? result.errorMessage
            : 'Готово: ${result.outputPath}';
        _error = null;
      } else {
        _status = null;
        _error = result.errorMessage;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_running,
      child: AlertDialog(
        title: const Text('Аниматик из камеры (MP4)'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RadioListTile<AnimaticScope>(
                  dense: true,
                  title: const Text('Один кадр'),
                  value: AnimaticScope.shot,
                  groupValue: _scope,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _scope = v!),
                ),
                RadioListTile<AnimaticScope>(
                  dense: true,
                  title: const Text('Сцена целиком'),
                  value: AnimaticScope.scene,
                  groupValue: _scope,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _scope = v!),
                ),
                RadioListTile<AnimaticScope>(
                  dense: true,
                  title: const Text('Весь проект'),
                  value: AnimaticScope.project,
                  groupValue: _scope,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _scope = v!),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  const Text('Разрешение: '),
                  DropdownButton<int>(
                    value: _widthPx,
                    items: const [
                      DropdownMenuItem(value: 854, child: Text('480p')),
                      DropdownMenuItem(value: 1280, child: Text('720p')),
                      DropdownMenuItem(value: 1920, child: Text('1080p')),
                    ],
                    onChanged: _running
                        ? null
                        : (v) => setState(() => _widthPx = v!),
                  ),
                  const SizedBox(width: 16),
                  const Text('FPS: '),
                  DropdownButton<double>(
                    value: _fps,
                    items: const [
                      DropdownMenuItem(value: 24.0, child: Text('24')),
                      DropdownMenuItem(value: 25.0, child: Text('25')),
                      DropdownMenuItem(value: 30.0, child: Text('30')),
                    ],
                    onChanged: _running
                        ? null
                        : (v) => setState(() => _fps = v!),
                  ),
                ]),
                SwitchListTile(
                  dense: true,
                  title: const Text('Номер кадра и таймкод'),
                  value: _showLabel,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _showLabel = v),
                ),
                SwitchListTile(
                  dense: true,
                  title: const Text('Субтитры с репликами'),
                  value: _showSubtitles,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _showSubtitles = v),
                ),
                SwitchListTile(
                  dense: true,
                  title: const Text('Показывать приборы и стойки'),
                  value: _showFixtures,
                  onChanged: _running
                      ? null
                      : (v) => setState(() => _showFixtures = v),
                ),
                TextField(
                  controller: _pauseCtrl,
                  enabled: !_running,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Пауза между кадрами, с',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _ffmpegCtrl,
                  enabled: !_running,
                  decoration: const InputDecoration(
                    labelText: 'Путь к ffmpeg.exe (необязательно)',
                    hintText: 'Пусто — найдём в PATH',
                    isDense: true,
                  ),
                ),
                if (_running) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: _progress),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 10),
                  Text(_status!,
                      style: const TextStyle(color: Color(0xFF8BC34A))),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      style: const TextStyle(color: Color(0xFFFFAB91))),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (_running)
            TextButton(
              onPressed: () => setState(() => _cancelRequested = true),
              child: const Text('Отменить экспорт'),
            ),
          TextButton(
            onPressed: _running ? null : () => Navigator.of(context).pop(),
            child: const Text('Закрыть'),
          ),
          ElevatedButton(
            onPressed: _running ? null : _start,
            child: const Text('Экспорт'),
          ),
        ],
      ),
    );
  }
}
