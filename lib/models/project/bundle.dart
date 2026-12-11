import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../geometry/point.dart';
import '../geometry/point3d.dart';
import '../scene_objects/fixture.dart';
import '../scene_objects/flag.dart';
import '../scene_objects/stand.dart';
import '../scene_state.dart';

/// Один элемент бандла — объект со смещением относительно центра.
///
/// Хранит тип объекта ('fixture', 'stand', 'flag'), его сериализованные
/// данные и относительное 2D-смещение от центра бандла.
@immutable
class BundleItem {
  /// Тип объекта: 'fixture', 'stand', 'flag'
  final String type;

  /// Сериализованные данные объекта (JSON map)
  final Map<String, dynamic> data;

  /// Смещение относительно центра бандла (метры)
  final Point relativePosition;

  const BundleItem({
    required this.type,
    required this.data,
    required this.relativePosition,
  });

  factory BundleItem.fromJson(Map<String, dynamic> json) => BundleItem(
        type: json['type'] as String,
        data: json['data'] as Map<String, dynamic>,
        relativePosition:
            Point.fromJson(json['relativePosition'] as Map<String, dynamic>),
      );

  Map<String, dynamic> toJson() => {
        'type': type,
        'data': data,
        'relativePosition': relativePosition.toJson(),
      };

  BundleItem copyWith({
    String? type,
    Map<String, dynamic>? data,
    Point? relativePosition,
  }) =>
      BundleItem(
        type: type ?? this.type,
        data: data ?? this.data,
        relativePosition: relativePosition ?? this.relativePosition,
      );
}

/// Бандл — именованная группа объектов сцены с относительными позициями.
///
/// Реализует требования 69.1–69.5:
/// - 69.1: Сохранение выбранных объектов как именованного бандла
/// - 69.2: Хранение объектов с относительными позициями и свойствами
/// - 69.3: Библиотека бандлов с UI управления
/// - 69.4: Размещение всех объектов с сохранением относительных позиций
/// - 69.5: Назначение новых ID при размещении
@immutable
class Bundle {
  /// Уникальный идентификатор бандла
  final String id;

  /// Отображаемое имя бандла
  final String name;

  /// Описание бандла (опционально)
  final String description;

  /// Элементы бандла (приборы, стойки, флаги)
  final List<BundleItem> items;

  /// Дата создания
  final DateTime createdAt;

  const Bundle({
    required this.id,
    required this.name,
    this.description = '',
    this.items = const [],
    required this.createdAt,
  });

  Bundle copyWith({
    String? id,
    String? name,
    String? description,
    List<BundleItem>? items,
    DateTime? createdAt,
  }) =>
      Bundle(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        items: items ?? this.items,
        createdAt: createdAt ?? this.createdAt,
      );

  factory Bundle.fromJson(Map<String, dynamic> json) => Bundle(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        items: (json['items'] as List<dynamic>? ?? [])
            .map((e) => BundleItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'items': items.map((i) => i.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
      };

  /// Количество объектов в бандле
  int get objectCount => items.length;

  /// Количество приборов в бандле
  int get fixtureCount => items.where((i) => i.type == 'fixture').length;

  /// Количество стоек в бандле
  int get standCount => items.where((i) => i.type == 'stand').length;

  /// Количество флагов в бандле
  int get flagCount => items.where((i) => i.type == 'flag').length;

  /// Создать бандл из выбранных объектов сцены.
  ///
  /// Вычисляет центроид как нулевую точку отсчёта и сохраняет
  /// относительные смещения всех объектов от этого центра (Req 69.2).
  static Bundle fromSelectedObjects({
    required String name,
    String description = '',
    required SceneState scene,
    required Set<String> selectedIds,
  }) {
    const uuid = Uuid();

    final fixtures =
        scene.fixtures.where((f) => selectedIds.contains(f.id)).toList();
    final stands =
        scene.stands.where((s) => selectedIds.contains(s.id)).toList();
    final flags = scene.flags.where((f) => selectedIds.contains(f.id)).toList();

    // Вычисляем центроид всех выбранных объектов
    double sumX = 0, sumY = 0;
    int count = 0;
    for (final f in fixtures) {
      sumX += f.position.x;
      sumY += f.position.y;
      count++;
    }
    for (final s in stands) {
      sumX += s.position.x;
      sumY += s.position.y;
      count++;
    }
    for (final f in flags) {
      sumX += f.position.x;
      sumY += f.position.y;
      count++;
    }

    final centroidX = count > 0 ? sumX / count : 0.0;
    final centroidY = count > 0 ? sumY / count : 0.0;

    // Создаём элементы бандла с относительными позициями
    final items = <BundleItem>[
      ...fixtures.map((f) => BundleItem(
            type: 'fixture',
            data: f.toJson(),
            relativePosition:
                Point(f.position.x - centroidX, f.position.y - centroidY),
          )),
      ...stands.map((s) => BundleItem(
            type: 'stand',
            data: s.toJson(),
            relativePosition:
                Point(s.position.x - centroidX, s.position.y - centroidY),
          )),
      ...flags.map((f) => BundleItem(
            type: 'flag',
            data: f.toJson(),
            relativePosition:
                Point(f.position.x - centroidX, f.position.y - centroidY),
          )),
    ];

    return Bundle(
      id: uuid.v4(),
      name: name,
      description: description,
      items: items,
      createdAt: DateTime.now(),
    );
  }

  /// Разместить бандл в точке [dropPoint] на сцене.
  ///
  /// Все объекты получают новые ID (Req 69.5) и размещаются с
  /// сохранением относительных позиций (Req 69.4).
  SceneState placeInScene(SceneState scene, Point dropPoint) {
    const uuid = Uuid();
    var updatedScene = scene;

    for (final item in items) {
      final newX = dropPoint.x + item.relativePosition.x;
      final newY = dropPoint.y + item.relativePosition.y;
      final newId = uuid.v4();

      switch (item.type) {
        case 'fixture':
          final fixture = Fixture.fromJson(item.data);
          final placed = fixture.copyWith(
            id: newId,
            position: Point3D(newX, newY, fixture.position.z),
          );
          updatedScene = updatedScene.addFixture(placed);

        case 'stand':
          final stand = Stand.fromJson(item.data);
          final placed = stand.copyWith(
            id: newId,
            position: Point(newX, newY),
          );
          updatedScene = updatedScene.addStand(placed);

        case 'flag':
          final flag = Flag.fromJson(item.data);
          final placed = flag.copyWith(
            id: newId,
            position: Point(newX, newY),
          );
          updatedScene = updatedScene.addFlag(placed);
      }
    }

    return updatedScene;
  }

  @override
  bool operator ==(Object other) => other is Bundle && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Bundle($id, $name, ${items.length} objects)';
}
