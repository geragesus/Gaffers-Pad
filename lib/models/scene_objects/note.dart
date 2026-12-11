import 'package:flutter/foundation.dart';

import '../geometry/point.dart';

/// Роль участника съёмочной группы, которой назначена заметка.
///
/// Реализует требование 34.5.
enum NoteRole {
  /// Не назначена конкретной роли
  none,

  /// Режиссёр
  director,

  /// Гаффер (главный осветитель)
  gaffer,

  /// Грип
  grip,

  /// Электрик
  electrician,
}

/// Отображаемое имя роли.
extension NoteRoleDisplay on NoteRole {
  /// Название роли для отображения в UI.
  String get displayName {
    switch (this) {
      case NoteRole.none:
        return 'Нет';
      case NoteRole.director:
        return 'Режиссёр';
      case NoteRole.gaffer:
        return 'Гаффер';
      case NoteRole.grip:
        return 'Грип';
      case NoteRole.electrician:
        return 'Электрик';
    }
  }
}

/// Заметка на холсте с текстовым содержимым и назначенной ролью.
///
/// Реализует требования 34.1–34.5, 50.1–50.4.
@immutable
class Note {
  /// Уникальный идентификатор заметки.
  final String id;

  /// Позиция маркера на холсте (в метрах).
  final Point position;

  /// Текстовое содержимое заметки.
  final String text;

  /// Роль участника группы, которой назначена заметка (Req 34.5).
  final NoteRole assignedRole;

  /// Дата и время создания заметки.
  final DateTime createdAt;

  /// Порядковый номер заметки (автоматически назначается при создании, Req 34.3).
  final int number;

  /// Создать заметку.
  const Note({
    required this.id,
    required this.position,
    this.text = '',
    this.assignedRole = NoteRole.none,
    required this.createdAt,
    required this.number,
  });

  /// Вернуть копию с изменёнными полями.
  Note copyWith({
    String? id,
    Point? position,
    String? text,
    NoteRole? assignedRole,
    DateTime? createdAt,
    int? number,
  }) =>
      Note(
        id: id ?? this.id,
        position: position ?? this.position,
        text: text ?? this.text,
        assignedRole: assignedRole ?? this.assignedRole,
        createdAt: createdAt ?? this.createdAt,
        number: number ?? this.number,
      );

  /// Десериализовать из JSON.
  factory Note.fromJson(Map<String, dynamic> json) => Note(
        id: json['id'] as String,
        position: Point.fromJson(json['position'] as Map<String, dynamic>),
        text: json['text'] as String? ?? '',
        assignedRole: NoteRole.values.firstWhere(
          (r) => r.name == (json['assignedRole'] as String? ?? 'none'),
          orElse: () => NoteRole.none,
        ),
        createdAt: DateTime.parse(
            json['createdAt'] as String? ?? DateTime.now().toIso8601String()),
        number: json['number'] as int? ?? 1,
      );

  /// Сериализовать в JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'position': position.toJson(),
        'text': text,
        'assignedRole': assignedRole.name,
        'createdAt': createdAt.toIso8601String(),
        'number': number,
      };

  @override
  bool operator ==(Object other) => other is Note && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Note(#$number, "$text")';
}
