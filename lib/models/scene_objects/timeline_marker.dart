/// Маркер на общем таймлайне сцены (R3): момент времени с короткой подписью.
class TimelineMarker {
  final String id;
  final double time;
  final String text;

  /// Блок сценария, из которого собран маркер (Фаза 2, шаг 2.6);
  /// пусто — создан вручную. Защита от дублей сборки.
  final String sourceBlockId;

  const TimelineMarker({
    required this.id,
    required this.time,
    this.text = 'Метка',
    this.sourceBlockId = '',
  });

  TimelineMarker copyWith({double? time, String? text, String? sourceBlockId}) =>
      TimelineMarker(
        id: id,
        time: time ?? this.time,
        text: text ?? this.text,
        sourceBlockId: sourceBlockId ?? this.sourceBlockId,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'text': text,
        if (sourceBlockId.isNotEmpty) 'sourceBlockId': sourceBlockId,
      };

  factory TimelineMarker.fromJson(Map<String, dynamic> json) =>
      TimelineMarker(
        id: json['id'] as String,
        time: (json['time'] as num? ?? 0).toDouble(),
        text: json['text'] as String? ?? 'Метка',
        sourceBlockId: json['sourceBlockId'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      other is TimelineMarker &&
      id == other.id &&
      time == other.time &&
      text == other.text &&
      sourceBlockId == other.sourceBlockId;

  @override
  int get hashCode => Object.hash(id, time, text, sourceBlockId);
}
