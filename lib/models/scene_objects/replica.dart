/// Реплика на таймлайне сцены (R5): текст, персонаж, начало и длительность.
class Replica {
  final String id;
  final String text;
  final String characterName;
  final double start;
  final double duration;

  const Replica({
    required this.id,
    required this.text,
    this.characterName = '',
    required this.start,
    required this.duration,
  });

  double get end => start + duration;

  bool isActiveAt(double t) => t >= start && t < end;

  Replica copyWith({
    String? text,
    String? characterName,
    double? start,
    double? duration,
  }) =>
      Replica(
        id: id,
        text: text ?? this.text,
        characterName: characterName ?? this.characterName,
        start: start ?? this.start,
        duration: duration ?? this.duration,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'character': characterName,
        'start': start,
        'duration': duration,
      };

  factory Replica.fromJson(Map<String, dynamic> json) => Replica(
        id: json['id'] as String,
        text: json['text'] as String? ?? '',
        characterName: json['character'] as String? ?? '',
        start: (json['start'] as num? ?? 0).toDouble(),
        duration: (json['duration'] as num? ?? 2).toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is Replica &&
      id == other.id &&
      text == other.text &&
      characterName == other.characterName &&
      start == other.start &&
      duration == other.duration;

  @override
  int get hashCode => Object.hash(id, text, characterName, start, duration);
}

/// Оценка длительности реплики по числу слов: по умолчанию 2.5 слова/с (R5).
double estimateReplicaDuration(String text, {double wordsPerSecond = 2.5}) {
  final words =
      text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  if (words == 0) return 1.0;
  final wps = wordsPerSecond <= 0 ? 2.5 : wordsPerSecond;
  final estimated = words / wps;
  return estimated.clamp(0.5, 60.0).toDouble();
}
