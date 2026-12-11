import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/geometry/point.dart';
import '../../models/scene_objects/note.dart';
import 'tool.dart';

/// Инструмент размещения заметок на холсте.
///
/// Реализует требования 34.1, 34.2, 50.1.
class NoteTool extends Tool {
  const NoteTool();

  static const _uuid = Uuid();

  @override
  String get name => 'Заметка';

  @override
  IconData get icon => Icons.sticky_note_2_outlined;

  @override
  MouseCursor get cursor => SystemMouseCursors.click;

  @override
  void onPointerDown(PointerDownEvent event, ToolContext context) {
    if (event.buttons != 1) return;

    final worldPoint = context.screenToWorld(event.localPosition);
    final snapped = _snap(worldPoint);

    final note = Note(
      id: _uuid.v4(),
      position: Point(snapped.dx, snapped.dy),
      text: '',
      assignedRole: NoteRole.none,
      createdAt: DateTime.now(),
      number: context.scene.nextNoteNumber,
    );

    debugPrint('NoteTool: placed note #${note.number} at ${note.position}');
    context.updateScene(context.scene.addNote(note));
  }

  Offset _snap(Offset p) {
    const s = 0.1;
    return Offset((p.dx / s).round() * s, (p.dy / s).round() * s);
  }
}
