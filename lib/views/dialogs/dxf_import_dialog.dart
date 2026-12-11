import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/scene_objects/wall.dart';
import '../../services/dxf_importer.dart';
import '../../services/dxf_wall_converter.dart';

/// Результат импорта DXF.
class DxfImportResult {
  /// Список стен, созданных из DXF.
  final List<Wall> walls;

  const DxfImportResult({required this.walls});
}

/// Диалог импорта DXF с настройкой масштаба и начала координат
/// (Requirement 52.5).
///
/// Возвращает [DxfImportResult] при подтверждении или null при отмене.
class DxfImportDialog extends StatefulWidget {
  const DxfImportDialog({super.key});

  @override
  State<DxfImportDialog> createState() => _DxfImportDialogState();
}

class _DxfImportDialogState extends State<DxfImportDialog> {
  final _scaleCtrl = TextEditingController(text: '0.001');
  final _originXCtrl = TextEditingController(text: '0');
  final _originYCtrl = TextEditingController(text: '0');

  String? _filePath;
  String? _fileName;
  String? _error;
  bool _loading = false;

  // Последний результат разбора (пересчитывается при изменении параметров)
  List<DxfSegment>? _segments;
  int _entityCount = 0;

  @override
  void dispose() {
    _scaleCtrl.dispose();
    _originXCtrl.dispose();
    _originYCtrl.dispose();
    super.dispose();
  }

  // ── Выбор файла ────────────────────────────────────────────────────────

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Открыть DXF-файл',
      type: FileType.custom,
      allowedExtensions: ['dxf', 'DXF'],
    );
    if (result == null || result.files.isEmpty) return;

    final path = result.files.first.path;
    if (path == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final content = await File(path).readAsString();
      final importer = DxfImporter();
      final segments = importer.parse(content);

      setState(() {
        _filePath = path;
        _fileName = result.files.first.name;
        _segments = segments;
        _entityCount = segments.length;
        _loading = false;
        _error = null;
      });
    } on FormatException catch (e) {
      setState(() {
        _loading = false;
        _error = 'Ошибка формата: ${e.message}';
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'Ошибка чтения файла: $e';
      });
    }
  }

  // ── Импорт ─────────────────────────────────────────────────────────────

  void _doImport() {
    if (_segments == null || _filePath == null) return;

    final scale = double.tryParse(_scaleCtrl.text);
    final originX = double.tryParse(_originXCtrl.text) ?? 0.0;
    final originY = double.tryParse(_originYCtrl.text) ?? 0.0;

    if (scale == null || scale <= 0) {
      setState(() => _error = 'Масштаб должен быть положительным числом');
      return;
    }

    final converter = DxfWallConverter();
    final result = converter.convert(
      _segments!,
      scale: scale,
      dxfOrigin: Offset(originX, originY),
    );

    Navigator.of(context).pop(DxfImportResult(walls: result.walls));
  }

  // ── UI ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final hasFile = _filePath != null && _segments != null;

    return AlertDialog(
      title: const Text('Импорт DXF'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Выбор файла ─────────────────────────────────────────
            Row(
              children: [
                Expanded(
                  child: Text(
                    _fileName ?? 'Файл не выбран',
                    style: TextStyle(
                      fontSize: 13,
                      color: _fileName != null ? Colors.white : Colors.white54,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _pickFile,
                  icon: const Icon(Icons.folder_open_outlined, size: 16),
                  label: const Text('Обзор…'),
                ),
              ],
            ),

            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              ),

            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],

            if (hasFile) ...[
              const SizedBox(height: 12),
              // Количество сущностей
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Обнаружено сегментов: $_entityCount',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 12),

            // ── Масштаб ─────────────────────────────────────────────
            const Text(
              'Масштаб',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            TextField(
              controller: _scaleCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
              ],
              decoration: const InputDecoration(
                hintText: '0.001',
                helperText: '1 единица DXF = X метров (мм: 0.001, см: 0.01)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),

            const SizedBox(height: 16),

            // ── Начало координат DXF ────────────────────────────────
            const Text(
              'Начало координат DXF (смещение)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _originXCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[-\d.]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'X',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _originYCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[-\d.]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Y',
                      border: OutlineInputBorder(),
                      isDense: true,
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
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Отмена'),
        ),
        ElevatedButton.icon(
          onPressed: hasFile && !_loading ? _doImport : null,
          icon: const Icon(Icons.download_outlined, size: 16),
          label: const Text('Импортировать'),
        ),
      ],
    );
  }
}
