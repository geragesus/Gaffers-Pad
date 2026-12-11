import 'package:flutter/foundation.dart';

/// Этаж здания.
///
/// Реализует требования 55.1–55.4.
@immutable
class Floor {
  final String id;
  final String name;
  final double elevationM; // высота над уровнем земли в метрах

  const Floor({
    required this.id,
    required this.name,
    this.elevationM = 0.0,
  });

  Floor copyWith({
    String? id,
    String? name,
    double? elevationM,
  }) =>
      Floor(
        id: id ?? this.id,
        name: name ?? this.name,
        elevationM: elevationM ?? this.elevationM,
      );

  factory Floor.fromJson(Map<String, dynamic> json) => Floor(
        id: json['id'] as String,
        name: json['name'] as String,
        elevationM: (json['elevationM'] as num? ?? 0.0).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'elevationM': elevationM,
      };

  @override
  bool operator ==(Object other) => other is Floor && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Floor($name, $elevationMм)';
}
