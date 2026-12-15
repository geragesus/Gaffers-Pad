/// Окно «Промпт кадра» (Фаза D аниматика): шаблонная сборка EN/RU из данных
/// проекта, редактируемые тексты, референсы с нумерацией профиля, лимиты
/// и предупреждения, экспорт пакетов генерации. Без ИИ (режим с ИИ появится
/// с ИИ-агентом); генерацию в сторонних сервисах не запускаем и ключи не храним.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/project/shot.dart';
import '../../services/project_serializer.dart';
import '../../services/prompt_generator_service.dart';
import '../../services/shot_controller.dart';

class ShotPromptDialog extends ConsumerStatefulWidget {
  final String? initialShotId;

  const ShotPromptDialog({super.key, this.initialShotId});

  @override
  ConsumerState<ShotPromptDialog> createState() => _ShotPromptDialogState();
}

class _ShotPromptDialogState extends ConsumerState<ShotPromptDialog> {
  String? _shotId;
  String _profileId = 'seedance-2.0';
  String? _clipPath;
  final _styleCtrl = TextEditingController();
  final _negCtrl = TextEditingController();
  final _enCtrl = TextEditingController();
  final _ruCtrl = TextEditingController();
  PromptBuildResult? _built;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _shotId = widget.initialShotId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _regenerate());
  }

  @override
  void dispose() {
    _styleCtrl.dispose();
    _negCtrl.dispose();
    _enCtrl.dispose();
    _ruCtrl.dispose();
    super.dispose();
  }

  PromptProfile get profile => promptProfiles.firstWhere(
      (p) => p.id == _profileId,
      orElse: () => promptProfiles.first);

  ({String sceneName, Shot shot})? _findShot(ProjectStructure structure) {
    for (final scene in structure.scenes) {
      for (final shot in scene.shots) {
        if (shot.id == _shotId) return (sceneName: scene.name, shot: shot);
      }
    }
    // Фолбэк: текущий кадр или первый в проекте.
    final current = structure.currentShot;
    if (current != null) {
      for (final scene in structure.scenes) {
        if (scene.shots.any((s) => s.id == current.id)) {
          return (sceneName: scene.name, shot: current);
        }
      }
    }
    for (final scene in structure.scenes) {
      if (scene.shots.isNotEmpty) {
        return (sceneName: scene.name, shot: scene.shots.first);
      }
    }
    return null;
  }

  String? get _projectDir {
    final path = ref.read(projectServiceProvider).currentFilePath;
    if (path == null) return null;
    return File(path).parent.path;
  }

  void _regenerate() {
    final structure = ref.read(shotControllerProvider);
    final found = _findShot(structure);
    if (found == null) {
      setState(() {
        _built = null;
        _error = 'В проекте нет кадров. Создайте кадры в раскадровке.';
      });
      return;
    }
    if (_shotId != found.shot.id) _shotId = found.shot.id;
    final built = buildShotPrompt(
      structure: structure,
      shot: found.shot,
      profile: profile,
      projectDir: _projectDir,
      animaticClipPath: _clipPath,
      styleText: _styleCtrl.text,
      negativesText: _negCtrl.text,
    );
    setState(() {
      _built = built;
      _error = null;
      _enCtrl.text = built.textEn;
      _ruCtrl.text = built.textRu;
    });
  }

  PromptBuildResult? _currentBuilt() {
    final built = _built;
    if (built == null) return null;
    return PromptBuildResult(
      textEn: _enCtrl.text,
      textRu: _ruCtrl.text,
      references: built.references,
      warnings: built.warnings,
      segments: built.segments,
      profileId: built.profileId,
      shotNumber: built.shotNumber,
      sceneHeading: built.sceneHeading,
    );
  }

  Future<void> _pickClip() async {
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Клип аниматика кадра (MP4)',
      type: FileType.custom,
      allowedExtensions: ['mp4'],
    );
    final path = picked?.files.firstOrNull?.path;
    if (path == null) return;
    setState(() => _clipPath = path);
    _regenerate();
  }

  Future<String?> _pickDir(String title) =>
      FilePicker.platform.getDirectoryPath(dialogTitle: title);

  Future<void> _pack(List<Shot> shots) async {
    final root = await _pickDir('Папка пакетов генерации');
    if (root == null || !mounted) return;
    final structure = ref.read(shotControllerProvider);
    var count = 0;
    for (final shot in shots) {
      final built = shot.id == _shotId && _currentBuilt() != null
          ? _currentBuilt()!
          : buildShotPrompt(
              structure: structure,
              shot: shot,
              profile: profile,
              projectDir: _projectDir,
              animaticClipPath: shot.id == _shotId ? _clipPath : null,
              styleText: _styleCtrl.text,
              negativesText: _negCtrl.text,
            );
      await exportShotPack(shot: shot, built: built, packRoot: root);
      count++;
    }
    if (!mounted) return;
    setState(() => _status = 'Пакетов записано: $count в $root');
  }

  Future<void> _packSummary() async {
    final root = await _pickDir('Папка сводки промптов');
    if (root == null || !mounted) return;
    await exportProjectPrompts(
      structure: ref.read(shotControllerProvider),
      profile: profile,
      outDir: root,
      projectDir: _projectDir,
      styleText: _styleCtrl.text,
      negativesText: _negCtrl.text,
    );
    if (!mounted) return;
    setState(() => _status = 'Сводка записана: $root/prompts.md и prompts.csv');
  }

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _status = '$what скопирован в буфер обмена');
  }

  @override
  Widget build(BuildContext context) {
    final structure = ref.watch(shotControllerProvider);
    final built = _built;
    final found = _findShot(structure);
    final shotItems = <DropdownMenuItem<String>>[];
    for (final scene in structure.scenes) {
      for (final shot in scene.shots) {
        shotItems.add(DropdownMenuItem(
          value: shot.id,
          child: Text('${scene.name} · Кадр ${shot.number}'),
        ));
      }
    }

    return AlertDialog(
      title: const Text('Промпт кадра для видеонейросети'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (shotItems.isNotEmpty)
                DropdownButtonFormField<String>(
                  value: _shotId ?? found?.shot.id,
                  isDense: true,
                  decoration: const InputDecoration(
                      labelText: 'Кадр', isDense: true),
                  items: shotItems,
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _shotId = v);
                    _regenerate();
                  },
                ),
              DropdownButtonFormField<String>(
                value: _profileId,
                isDense: true,
                decoration: InputDecoration(
                  labelText: 'Профиль провайдера',
                  isDense: true,
                  helperText: profile.sourceNote,
                ),
                items: [
                  for (final p in promptProfiles)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _profileId = v);
                  _regenerate();
                },
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Text(
                    _clipPath == null
                        ? 'Клип аниматика не прикреплён'
                        : 'Клип: ${_clipPath!.split(RegExp(r'[\\/]')).last}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                TextButton.icon(
                  onPressed: _pickClip,
                  icon: const Icon(Icons.movie_outlined, size: 15),
                  label: const Text('Клип аниматика…'),
                ),
                if (_clipPath != null)
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    tooltip: 'Убрать клип',
                    onPressed: () {
                      setState(() => _clipPath = null);
                      _regenerate();
                    },
                  ),
              ]),
              TextField(
                controller: _styleCtrl,
                decoration: const InputDecoration(
                    labelText: 'Стиль картинки', isDense: true),
                onSubmitted: (_) => _regenerate(),
              ),
              TextField(
                controller: _negCtrl,
                decoration: const InputDecoration(
                    labelText: 'Чего не должно быть', isDense: true),
                onSubmitted: (_) => _regenerate(),
              ),
              if (built != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Промпт EN: ${built.textEn.length} симв.'
                  '${profile.maxPromptChars > 0 ? ' / ${profile.maxPromptChars}' : ''}'
                  ' · Файлов: ${built.references.length}'
                  '${profile.maxFiles > 0 ? ' / ${profile.maxFiles}' : ''}'
                  ' · Кадр: ${found?.shot.durationSeconds ?? 0} с'
                  '${profile.maxDurationSec > 0 ? ' / ${profile.maxDurationSec}' : ''}',
                  style: const TextStyle(
                      fontSize: 12, color: Color(0xFF9E9E9E)),
                ),
                for (final w in built.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text('Внимание: $w',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFFFFD54F))),
                  ),
                if (built.segments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Деление на сегменты (повторите описание персонажей '
                      'в каждом): ${built.segments.map((s) => '${s.fromSec.toStringAsFixed(1)}–${s.toSec.toStringAsFixed(1)} с').join(', ')}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFFFFD54F)),
                    ),
                  ),
                if (built.references.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Референсы:',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  for (final r in built.references)
                    Text('${r.token} — ${r.label}: '
                        '${r.sourcePath.split('/').last.split(r'\\').last}',
                        style: const TextStyle(fontSize: 12)),
                ],
                const SizedBox(height: 10),
                const Text('Промпт (EN):',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                TextField(
                  controller: _enCtrl,
                  maxLines: 8,
                  minLines: 4,
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                const Text('Промпт (RU):',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                TextField(
                  controller: _ruCtrl,
                  maxLines: 8,
                  minLines: 4,
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _copy(_enCtrl.text, 'Промпт EN'),
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Копировать EN'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _copy(_ruCtrl.text, 'Промпт RU'),
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Копировать RU'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _regenerate,
                      icon: const Icon(Icons.refresh, size: 15),
                      label: const Text('Пересобрать из проекта'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: found == null
                          ? null
                          : () => _pack([found.shot]),
                      icon: const Icon(Icons.folder_outlined, size: 15),
                      label: const Text('Пакет кадра…'),
                    ),
                    OutlinedButton.icon(
                      onPressed: found == null
                          ? null
                          : () {
                              final scene = structure.scenes
                                  .where((s) => s.id ==
                                      structure.scenes
                                          .firstWhere(
                                              (e) => e.shots.any((sh) =>
                                                  sh.id == found.shot.id),
                                              orElse: () => structure.scenes.first)
                                          .id)
                                  .firstOrNull;
                              if (scene != null) _pack(scene.shots);
                            },
                      icon: const Icon(Icons.folder_copy_outlined, size: 15),
                      label: const Text('Пакет сцены…'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _pack([
                        for (final s in structure.scenes) ...s.shots,
                      ]),
                      icon: const Icon(Icons.folder_zip_outlined, size: 15),
                      label: const Text('Пакет проекта…'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _packSummary,
                      icon: const Icon(Icons.summarize_outlined, size: 15),
                      label: const Text('Сводка (md/csv)…'),
                    ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: const TextStyle(color: Color(0xFFFFAB91))),
              ],
              if (_status != null) ...[
                const SizedBox(height: 10),
                Text(_status!,
                    style: const TextStyle(color: Color(0xFF8BC34A))),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Закрыть')),
      ],
    );
  }
}
