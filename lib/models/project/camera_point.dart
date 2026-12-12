/// Точка камеры кадра на таймлайне мизансцены (Шаг 4): поза камеры в момент времени.
/// Одна точка в кадре — статичная камера; две и больше — плавное движение между ними.
class CameraPoint {
  final String id;

  /// Момент на таймлайне мизансцены, секунды.
  final double time;

  final double x;
  final double y;

  /// Высота камеры, метры.
  final double height;

  /// Поворот (yaw) в конвенции модели Camera.rotation, градусы.
  final double yaw;

  /// Наклон вниз положительный, градусы (как Camera.tilt).
  final double tilt;

  /// Фокусное расстояние, мм.
  final double focalLength;

  const CameraPoint({
    required this.id,
    required this.time,
    required this.x,
    required this.y,
    required this.height,
    required this.yaw,
    this.tilt = 0,
    required this.focalLength,
  });

  CameraPoint copyWith({
    String? id,
    double? time,
    double? x,
    double? y,
    double? height,
    double? yaw,
    double? tilt,
    double? focalLength,
  }) =>
      CameraPoint(
        id: id ?? this.id,
        time: time ?? this.time,
        x: x ?? this.x,
        y: y ?? this.y,
        height: height ?? this.height,
        yaw: yaw ?? this.yaw,
        tilt: tilt ?? this.tilt,
        focalLength: focalLength ?? this.focalLength,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'x': x,
        'y': y,
        'height': height,
        'yaw': yaw,
        if (tilt != 0) 'tilt': tilt,
        'focalLength': focalLength,
      };

  factory CameraPoint.fromJson(Map<String, dynamic> json) => CameraPoint(
        id: json['id'] as String,
        time: (json['time'] as num? ?? 0).toDouble(),
        x: (json['x'] as num).toDouble(),
        y: (json['y'] as num).toDouble(),
        height: (json['height'] as num? ?? 1.55).toDouble(),
        yaw: (json['yaw'] as num? ?? 0).toDouble(),
        tilt: (json['tilt'] as num? ?? 0).toDouble(),
        focalLength: (json['focalLength'] as num? ?? 35).toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is CameraPoint &&
      id == other.id &&
      time == other.time &&
      x == other.x &&
      y == other.y &&
      height == other.height &&
      yaw == other.yaw &&
      tilt == other.tilt &&
      focalLength == other.focalLength;

  @override
  int get hashCode => Object.hash(id, time, x, y, height, yaw, tilt, focalLength);
}
