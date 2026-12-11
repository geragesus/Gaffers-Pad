import 'package:flutter/foundation.dart';

/// Текстовая аннотация на таймлайне.
///
/// Реализует требования 59.1–59.4.
@immutable
class TimelineAnnotation {
  final String id;
  final double time; // секунды
  final String text;
  final int colorValue; // ARGB цвет маркера

  const TimelineAnnotation({
    required this.id,
    required this.time,
    required this.text,
    this.colorValue = 0xFFFFEB3B,
  });

  TimelineAnnotation copyWith({
    String? id,
    double? time,
    String? text,
    int? colorValue,
  }) =>
      TimelineAnnotation(
        id: id ?? this.id,
        time: time ?? this.time,
        text: text ?? this.text,
        colorValue: colorValue ?? this.colorValue,
      );

  factory TimelineAnnotation.fromJson(Map<String, dynamic> json) =>
      TimelineAnnotation(
        id: json['id'] as String,
        time: (json['time'] as num).toDouble(),
        text: json['text'] as String,
        colorValue: json['colorValue'] as int? ?? 0xFFFFEB3B,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'text': text,
        'colorValue': colorValue,
      };

  @override
  bool operator ==(Object other) =>
      other is TimelineAnnotation && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
