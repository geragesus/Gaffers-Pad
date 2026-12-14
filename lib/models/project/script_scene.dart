/// Модель сценария (Фаза 2, шаг 2.2; целевая модель — DESIGN.md §4):
/// сценарий разбивается на сцены ([ScriptScene] со стабильными id —
/// id совпадает с id SceneItem проекта), каждая сцена — на блоки
/// ([ScriptBlock]: действие / реплика / ремарка) со стабильными id.
/// Сериализация аддитивна: файлы без сценария грузятся с пустыми блоками,
/// неизвестные поля при чтении игнорируются, невалидные значения
/// приводятся к безопасным дефолтам, а не роняют загрузку.
library;

import 'package:flutter/foundation.dart';

/// Виды блоков сценария (значения в JSON).
const String kScriptBlockAction = 'action';
const String kScriptBlockDialogue = 'dialogue';
const String kScriptBlockRemark = 'remark';

const List<String> kScriptBlockKinds = [
  kScriptBlockAction,
  kScriptBlockDialogue,
  kScriptBlockRemark,
];

String scriptBlockKindLabel(String kind) => switch (kind) {
      kScriptBlockDialogue => 'Реплика',
      kScriptBlockRemark => 'Ремарка',
      _ => 'Действие',
    };

String _normalizeKind(Object? value) =>
    kScriptBlockKinds.contains(value) ? value! as String : kScriptBlockAction;

int _asInt(Object? value, int fallback) =>
    value is num ? value.toInt() : fallback;

double _asDouble(Object? value, double fallback) =>
    value is num ? value.toDouble() : fallback;

/// Блок сценария: действие, реплика (персонаж + текст) или ремарка.
@immutable
class ScriptBlock {
  final String id;
  final String kind;
  final String character;
  final String text;
  final int order;

  const ScriptBlock({
    required this.id,
    this.kind = kScriptBlockAction,
    this.character = '',
    this.text = '',
    this.order = 0,
  });

  ScriptBlock copyWith({
    String? id,
    String? kind,
    String? character,
    String? text,
    int? order,
  }) =>
      ScriptBlock(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        character: character ?? this.character,
        text: text ?? this.text,
        order: order ?? this.order,
      );

  factory ScriptBlock.fromJson(Map<String, dynamic> json) => ScriptBlock(
        id: json['id']?.toString() ?? '',
        kind: _normalizeKind(json['kind']),
        character: json['character']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        order: _asInt(json['order'], 0),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': _normalizeKind(kind),
        'character': character,
        'text': text,
        'order': order,
      };

  @override
  bool operator ==(Object other) => other is ScriptBlock && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Сцена сценария: заголовок, привязка к локации и блоки текста.
/// Поля durationSeconds/fps повторяют снимок SceneItem на диске v2
/// (миграция так писала) и сохраняются для совместимости формата.
@immutable
class ScriptScene {
  final String id;
  final String heading;
  final String description;
  final String? locationId;
  final int order;
  final double durationSeconds;
  final int fps;
  final List<ScriptBlock> blocks;

  const ScriptScene({
    required this.id,
    required this.heading,
    this.description = '',
    this.locationId,
    this.order = 0,
    this.durationSeconds = 60,
    this.fps = 24,
    this.blocks = const [],
  });

  /// Блоки в порядке следования (по order, стабильно).
  List<ScriptBlock> get sortedBlocks =>
      [...blocks]..sort((a, b) => a.order.compareTo(b.order));

  ScriptScene copyWith({
    String? id,
    String? heading,
    String? description,
    String? locationId,
    bool clearLocationId = false,
    int? order,
    double? durationSeconds,
    int? fps,
    List<ScriptBlock>? blocks,
  }) =>
      ScriptScene(
        id: id ?? this.id,
        heading: heading ?? this.heading,
        description: description ?? this.description,
        locationId:
            clearLocationId ? null : locationId ?? this.locationId,
        order: order ?? this.order,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        fps: fps ?? this.fps,
        blocks: blocks ?? this.blocks,
      );

  /// Сцена с перенумерованными блоками 0..n-1 в текущем порядке.
  ScriptScene renumbered() {
    final sorted = sortedBlocks;
    return copyWith(blocks: [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(order: i),
    ]);
  }

  factory ScriptScene.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['blocks'];
    final blocks = <ScriptBlock>[];
    if (rawBlocks is List) {
      for (final entry in rawBlocks) {
        if (entry is Map) {
          try {
            blocks.add(
                ScriptBlock.fromJson(entry.cast<String, dynamic>()));
          } catch (_) {
            // Битый блок пропускаем, а не теряем всю сцену.
          }
        }
      }
    }
    return ScriptScene(
      id: json['id']?.toString() ?? '',
      heading: json['heading']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      locationId: json['locationId']?.toString(),
      order: _asInt(json['order'], 0),
      durationSeconds: _asDouble(json['durationSeconds'], 60),
      fps: _asInt(json['fps'], 24),
      blocks: blocks,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'heading': heading,
        'description': description,
        if (locationId != null) 'locationId': locationId,
        'order': order,
        'durationSeconds': durationSeconds,
        'fps': fps,
        'blocks': sortedBlocks.map((b) => b.toJson()).toList(),
      };

  @override
  bool operator ==(Object other) => other is ScriptScene && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
