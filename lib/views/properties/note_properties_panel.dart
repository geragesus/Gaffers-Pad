import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/scene_objects/note.dart';
import '../../services/scene_controller.dart';
import '../../services/selection_controller.dart';
import '../../services/undo_manager.dart';

/// Панель свойств заметки.
///
/// Реализует требования 34.2, 34.5, 50.2, 50.3.
class NotePropertiesPanel extends ConsumerStatefulWidget {
  /// Индекс заметки в списке сцены.
  final int noteIndex;

  const NotePropertiesPanel({super.key, required this.noteIndex});

  @override
  ConsumerState<NotePropertiesPanel> createState() =>
      _NotePropertiesPanelState();
}

class _NotePropertiesPanelState extends ConsumerState<NotePropertiesPanel> {
  late TextEditingController _textCtrl;
  Note? _lastNote;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _syncFromNote(Note note) {
    if (_lastNote == note) return;
    _lastNote = note;
    if (_textCtrl.text != note.text) {
      _textCtrl.text = note.text;
    }
  }

  void _applyText(Note current) {
    final scene = ref.read(sceneControllerProvider);
    final live = scene.notes.where((n) => n.id == current.id).firstOrNull;
    // onSubmitted/onEditingComplete/onTapOutside могут сработать несколько
    // раз за одно действие — повторное применение того же текста пропускаем,
    // иначе одна правка плодит несколько undo-записей.
    if (live != null && live.text == _textCtrl.text) return;
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    final updated = current.copyWith(text: _textCtrl.text);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateNoteAt(widget.noteIndex, updated));
  }

  void _applyRole(Note current, NoteRole role) {
    final before = ref.read(sceneControllerProvider);
    ref.read(undoManagerProvider.notifier).recordAction(before);
    final updated = current.copyWith(assignedRole: role);
    ref
        .read(sceneControllerProvider.notifier)
        .update((s) => s.updateNoteAt(widget.noteIndex, updated));
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.watch(sceneControllerProvider);
    if (widget.noteIndex >= scene.notes.length) {
      return const SizedBox.shrink();
    }
    final note = scene.notes[widget.noteIndex];
    _syncFromNote(note);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.sticky_note_2_outlined,
                size: 16, color: Colors.amber),
            const SizedBox(width: 6),
            Text(
              'Заметка #${note.number}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Номер (только для чтения)
        _ReadOnlyField(
          label: 'Номер',
          value: '#${note.number}',
        ),
        const SizedBox(height: 8),

        // Позиция (только для чтения)
        _ReadOnlyField(
          label: 'Позиция',
          value:
              'X: ${note.position.x.toStringAsFixed(2)} м, Y: ${note.position.y.toStringAsFixed(2)} м',
        ),
        const SizedBox(height: 8),

        // Текст заметки (Req 34.2)
        TextField(
          controller: _textCtrl,
          onSubmitted: (_) => _applyText(note),
          onEditingComplete: () => _applyText(note),
          onTapOutside: (_) => _applyText(note),
          maxLines: 4,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'Текст заметки',
            labelStyle: TextStyle(fontSize: 11, color: Colors.white54),
            hintText: 'Введите текст...',
            hintStyle: TextStyle(fontSize: 11, color: Colors.white24),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),

        // Назначенная роль (Req 34.5)
        const Text(
          'Назначить роли:',
          style: TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<NoteRole>(
          initialValue: note.assignedRole,
          isExpanded: true,
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            border: OutlineInputBorder(),
          ),
          style: const TextStyle(fontSize: 12, color: Colors.white),
          items: NoteRole.values
              .map((role) => DropdownMenuItem(
                    value: role,
                    child: Text(role.displayName),
                  ))
              .toList(),
          onChanged: (role) {
            if (role != null) _applyRole(note, role);
          },
        ),
        const SizedBox(height: 12),

        // Кнопка удаления
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              final before = ref.read(sceneControllerProvider);
              ref.read(undoManagerProvider.notifier).recordAction(before);
              ref
                  .read(sceneControllerProvider.notifier)
                  .update((s) => s.removeNoteAt(widget.noteIndex));
              ref
                  .read(selectionControllerProvider.notifier)
                  .clearSelection();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Удалить заметку'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.redAccent,
              side: const BorderSide(color: Colors.redAccent),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  final String label;
  final String value;

  const _ReadOnlyField({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11, color: Colors.white54),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: const OutlineInputBorder(),
      ),
      child: Text(
        value,
        style: const TextStyle(fontSize: 12, color: Colors.white70),
      ),
    );
  }
}
