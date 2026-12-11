import 'package:flutter/foundation.dart';

/// Именованная версия проекта (Requirement 49.1–49.5).
///
/// Хранит полный снимок состояния проекта на момент создания версии.
@immutable
class ProjectVersion {
  /// Уникальный идентификатор версии.
  final String id;

  /// Название версии, заданное пользователем.
  final String name;

  /// Комментарий к версии.
  final String comment;

  /// Дата и время создания версии.
  final DateTime createdAt;

  /// Полный снимок сериализованного проекта (JSON-представление).
  final Map<String, dynamic> projectSnapshot;

  /// Создать версию проекта.
  const ProjectVersion({
    required this.id,
    required this.name,
    required this.comment,
    required this.createdAt,
    required this.projectSnapshot,
  });

  /// Вернуть копию с изменёнными полями.
  ProjectVersion copyWith({
    String? id,
    String? name,
    String? comment,
    DateTime? createdAt,
    Map<String, dynamic>? projectSnapshot,
  }) =>
      ProjectVersion(
        id: id ?? this.id,
        name: name ?? this.name,
        comment: comment ?? this.comment,
        createdAt: createdAt ?? this.createdAt,
        projectSnapshot: projectSnapshot ?? this.projectSnapshot,
      );

  /// Десериализовать из JSON.
  factory ProjectVersion.fromJson(Map<String, dynamic> json) => ProjectVersion(
        id: json['id'] as String,
        name: json['name'] as String,
        comment: json['comment'] as String? ?? '',
        createdAt: DateTime.parse(json['createdAt'] as String),
        projectSnapshot: json['projectSnapshot'] as Map<String, dynamic>? ?? {},
      );

  /// Сериализовать в JSON.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'comment': comment,
        'createdAt': createdAt.toIso8601String(),
        'projectSnapshot': projectSnapshot,
      };

  @override
  bool operator ==(Object other) => other is ProjectVersion && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ProjectVersion($name, $createdAt)';
}
