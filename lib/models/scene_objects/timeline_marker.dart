/// Маркер на общем таймлайне сцены (R3): момент времени с короткой подписью.
class TimelineMarker {
  final String id;
  final double time;
  final String text;

  const TimelineMarker({
    required this.id,
    required this.time,
    this.text = 'Метка',
  });

  TimelineMarker copyWith({double? time, String? text}) => TimelineMarker(
        id: id,
        time: time ?? this.time,
        text: text ?? this.text,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'text': text,
      };

  factory TimelineMarker.fromJson(Map<String, dynamic> json) => TimelineMarker(
        id: json['id'] as String,
        time: (json['time'] as num? ?? 0).toDouble(),
        text: json['text'] as String? ?? 'Метка',
      );

  @override
  bool operator ==(Object other) =>
      other is TimelineMarker &&
      id == other.id &&
      time == other.time &&
      text == other.text;

  @override
  int get hashCode => Object.hash(id, time, text);
}
