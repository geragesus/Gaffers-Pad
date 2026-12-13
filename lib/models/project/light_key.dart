/// Ключ анимации света внутри кадра (R8, §10): мощность (и опционально
/// цветовая температура) прибора в локальном времени кадра.
library;

/// Один ключ: прибор [fixtureId], локальное время [time], диммер [power] 0..1.
class LightKey {
  final String fixtureId;
  final double time;
  final double power;
  final int? colorTemperature;

  const LightKey({
    required this.fixtureId,
    required this.time,
    required this.power,
    this.colorTemperature,
  });

  LightKey copyWith({double? time, double? power, int? colorTemperature}) =>
      LightKey(
        fixtureId: fixtureId,
        time: time ?? this.time,
        power: power ?? this.power,
        colorTemperature: colorTemperature ?? this.colorTemperature,
      );

  Map<String, dynamic> toJson() => {
        'fixtureId': fixtureId,
        'time': time,
        'power': power.clamp(0.0, 1.0),
        if (colorTemperature != null) 'cct': colorTemperature,
      };

  factory LightKey.fromJson(Map<String, dynamic> json) => LightKey(
        fixtureId: json['fixtureId'] as String,
        time: (json['time'] as num? ?? 0).toDouble(),
        power: ((json['power'] as num?) ?? 1.0).toDouble().clamp(0.0, 1.0),
        colorTemperature: (json['cct'] as num?)?.toInt(),
      );
}

List<LightKey> _forFixture(List<LightKey> keys, String fixtureId) {
  final list = keys.where((k) => k.fixtureId == fixtureId).toList()
    ..sort((a, b) => a.time.compareTo(b.time));
  return list;
}

/// Эффективная мощность прибора в локальном времени [tLocal]: линейная
/// интерполяция между ключами, до первого/после последнего — крайние значения.
/// Нет ключей — null (работает базовая мощность прибора).
double? lightPowerAt(List<LightKey> keys, String fixtureId, double tLocal) {
  final list = _forFixture(keys, fixtureId);
  if (list.isEmpty) return null;
  if (tLocal <= list.first.time) return list.first.power;
  if (tLocal >= list.last.time) return list.last.power;
  for (var i = 0; i < list.length - 1; i++) {
    final a = list[i];
    final b = list[i + 1];
    if (tLocal >= a.time && tLocal <= b.time) {
      final span = b.time - a.time;
      if (span <= 0) return b.power;
      final k = (tLocal - a.time) / span;
      return a.power + (b.power - a.power) * k;
    }
  }
  return list.last.power;
}

/// Эффективная цветовая температура по ключам с заданным CCT; иначе null.
int? lightCctAt(List<LightKey> keys, String fixtureId, double tLocal) {
  final list = _forFixture(keys, fixtureId)
      .where((k) => k.colorTemperature != null)
      .toList();
  if (list.isEmpty) return null;
  if (tLocal <= list.first.time) return list.first.colorTemperature;
  if (tLocal >= list.last.time) return list.last.colorTemperature;
  for (var i = 0; i < list.length - 1; i++) {
    final a = list[i];
    final b = list[i + 1];
    if (tLocal >= a.time && tLocal <= b.time) {
      final span = b.time - a.time;
      if (span <= 0) return b.colorTemperature;
      final k = (tLocal - a.time) / span;
      return (a.colorTemperature! +
              (b.colorTemperature! - a.colorTemperature!) * k)
          .round();
    }
  }
  return list.last.colorTemperature;
}
