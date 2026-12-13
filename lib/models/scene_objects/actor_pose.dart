/// Поза актёра (R6): углы суставов в градусах.
/// Поля — подъём/наклон (pitch, положительное — вперёд/вниз для ног-рук),
/// голова и торс — pitch/yaw. Нулевая поза — нейтральная стойка поверх T-позы
/// манекена (JS опускает руки из T-позы отдельно).
class ActorPose {
  final double shoulderL; // вперёд +
  final double shoulderR;
  final double elbowL; // сгибание +
  final double elbowR;
  final double wristL;
  final double wristR;
  final double hipL; // вперёд +
  final double hipR;
  final double kneeL; // сгибание назад +
  final double kneeR;
  final double headPitch; // вниз +
  final double headYaw; // поворот +
  final double torsoPitch; // вперёд +

  const ActorPose({
    this.shoulderL = 0,
    this.shoulderR = 0,
    this.elbowL = 0,
    this.elbowR = 0,
    this.wristL = 0,
    this.wristR = 0,
    this.hipL = 0,
    this.hipR = 0,
    this.kneeL = 0,
    this.kneeR = 0,
    this.headPitch = 0,
    this.headYaw = 0,
    this.torsoPitch = 0,
  });

  static const neutral = ActorPose();

  /// Реалистичные пределы суставов, градусы [min, max] по полям.
  static const limits = <String, (double, double)>{
    'shoulder': (-60, 170),
    'elbow': (0, 145),
    'wrist': (-70, 60),
    'hip': (-30, 120),
    'knee': (0, 140),
    'headPitch': (-35, 45),
    'headYaw': (-70, 70),
    'torsoPitch': (-20, 45),
  };

  double _clampField(String name, double v) {
    final lim = limits[name]!;
    return v.clamp(lim.$1, lim.$2).toDouble();
  }

  ActorPose clamped() => ActorPose(
        shoulderL: _clampField('shoulder', shoulderL),
        shoulderR: _clampField('shoulder', shoulderR),
        elbowL: _clampField('elbow', elbowL),
        elbowR: _clampField('elbow', elbowR),
        wristL: _clampField('wrist', wristL),
        wristR: _clampField('wrist', wristR),
        hipL: _clampField('hip', hipL),
        hipR: _clampField('hip', hipR),
        kneeL: _clampField('knee', kneeL),
        kneeR: _clampField('knee', kneeR),
        headPitch: _clampField('headPitch', headPitch),
        headYaw: _clampField('headYaw', headYaw),
        torsoPitch: _clampField('torsoPitch', torsoPitch),
      );

  ActorPose copyWith({
    double? shoulderL,
    double? shoulderR,
    double? elbowL,
    double? elbowR,
    double? wristL,
    double? wristR,
    double? hipL,
    double? hipR,
    double? kneeL,
    double? kneeR,
    double? headPitch,
    double? headYaw,
    double? torsoPitch,
  }) =>
      ActorPose(
        shoulderL: shoulderL ?? this.shoulderL,
        shoulderR: shoulderR ?? this.shoulderR,
        elbowL: elbowL ?? this.elbowL,
        elbowR: elbowR ?? this.elbowR,
        wristL: wristL ?? this.wristL,
        wristR: wristR ?? this.wristR,
        hipL: hipL ?? this.hipL,
        hipR: hipR ?? this.hipR,
        kneeL: kneeL ?? this.kneeL,
        kneeR: kneeR ?? this.kneeR,
        headPitch: headPitch ?? this.headPitch,
        headYaw: headYaw ?? this.headYaw,
        torsoPitch: torsoPitch ?? this.torsoPitch,
      );

  /// Линейная интерполяция к [other] с фактором [k] (0..1), с клампом пределов.
  ActorPose lerpTo(ActorPose other, double k) {
    double l(double a, double b) => a + (b - a) * k;
    return ActorPose(
      shoulderL: l(shoulderL, other.shoulderL),
      shoulderR: l(shoulderR, other.shoulderR),
      elbowL: l(elbowL, other.elbowL),
      elbowR: l(elbowR, other.elbowR),
      wristL: l(wristL, other.wristL),
      wristR: l(wristR, other.wristR),
      hipL: l(hipL, other.hipL),
      hipR: l(hipR, other.hipR),
      kneeL: l(kneeL, other.kneeL),
      kneeR: l(kneeR, other.kneeR),
      headPitch: l(headPitch, other.headPitch),
      headYaw: l(headYaw, other.headYaw),
      torsoPitch: l(torsoPitch, other.torsoPitch),
    ).clamped();
  }

  /// Зеркальное отражение левой/правой сторон.
  ActorPose mirrored() => ActorPose(
        shoulderL: shoulderR,
        shoulderR: shoulderL,
        elbowL: elbowR,
        elbowR: elbowL,
        wristL: wristR,
        wristR: wristL,
        hipL: hipR,
        hipR: hipL,
        kneeL: kneeR,
        kneeR: kneeL,
        headPitch: headPitch,
        headYaw: -headYaw,
        torsoPitch: torsoPitch,
      );

  /// Только поля группы («arms» | «legs» | «head»), остальные нейтральные.
  ActorPose onlyGroup(String group) {
    return switch (group) {
      'arms' => ActorPose(
          shoulderL: shoulderL,
          shoulderR: shoulderR,
          elbowL: elbowL,
          elbowR: elbowR,
          wristL: wristL,
          wristR: wristR,
        ),
      'legs' => ActorPose(
          hipL: hipL,
          hipR: hipR,
          kneeL: kneeL,
          kneeR: kneeR,
        ),
      _ => ActorPose(
          headPitch: headPitch,
          headYaw: headYaw,
          torsoPitch: torsoPitch,
        ),
    };
  }

  /// Наложить поля группы [group] из [other] с весом [w] (0..1) на эту позу.
  ActorPose blendGroup(String group, ActorPose other, double w) {
    if (w <= 0) return this;
    final o = other.onlyGroup(group);
    double mix(double a, double b) => a + (b - a) * w;
    return copyWith(
      shoulderL: group == 'arms' ? mix(shoulderL, o.shoulderL) : shoulderL,
      shoulderR: group == 'arms' ? mix(shoulderR, o.shoulderR) : shoulderR,
      elbowL: group == 'arms' ? mix(elbowL, o.elbowL) : elbowL,
      elbowR: group == 'arms' ? mix(elbowR, o.elbowR) : elbowR,
      wristL: group == 'arms' ? mix(wristL, o.wristL) : wristL,
      wristR: group == 'arms' ? mix(wristR, o.wristR) : wristR,
      hipL: group == 'legs' ? mix(hipL, o.hipL) : hipL,
      hipR: group == 'legs' ? mix(hipR, o.hipR) : hipR,
      kneeL: group == 'legs' ? mix(kneeL, o.kneeL) : kneeL,
      kneeR: group == 'legs' ? mix(kneeR, o.kneeR) : kneeR,
      headPitch: group == 'head' ? mix(headPitch, o.headPitch) : headPitch,
      headYaw: group == 'head' ? mix(headYaw, o.headYaw) : headYaw,
      torsoPitch:
          group == 'head' ? mix(torsoPitch, o.torsoPitch) : torsoPitch,
    );
  }

  static ActorPose preset(String name) => switch (name) {
        'sit' => const ActorPose(hipL: 85, hipR: 85, kneeL: 85, kneeR: 85),
        'lie' => const ActorPose(
            hipL: 85, hipR: 85, torsoPitch: -70, headPitch: -20),
        'point' => const ActorPose(shoulderR: 85, elbowR: 5),
        'hold' => const ActorPose(
            shoulderL: 45, shoulderR: 45, elbowL: 70, elbowR: 70),
        _ => neutral,
      };

  bool get isNeutral =>
      shoulderL == 0 &&
      shoulderR == 0 &&
      elbowL == 0 &&
      elbowR == 0 &&
      wristL == 0 &&
      wristR == 0 &&
      hipL == 0 &&
      hipR == 0 &&
      kneeL == 0 &&
      kneeR == 0 &&
      headPitch == 0 &&
      headYaw == 0 &&
      torsoPitch == 0;

  Map<String, dynamic> toJson() => {
        if (shoulderL != 0) 'shL': shoulderL,
        if (shoulderR != 0) 'shR': shoulderR,
        if (elbowL != 0) 'elL': elbowL,
        if (elbowR != 0) 'elR': elbowR,
        if (wristL != 0) 'wrL': wristL,
        if (wristR != 0) 'wrR': wristR,
        if (hipL != 0) 'hipL': hipL,
        if (hipR != 0) 'hipR': hipR,
        if (kneeL != 0) 'knL': kneeL,
        if (kneeR != 0) 'knR': kneeR,
        if (headPitch != 0) 'headP': headPitch,
        if (headYaw != 0) 'headY': headYaw,
        if (torsoPitch != 0) 'torso': torsoPitch,
      };

  factory ActorPose.fromJson(Map<String, dynamic> json) => ActorPose(
        shoulderL: (json['shL'] as num? ?? 0).toDouble(),
        shoulderR: (json['shR'] as num? ?? 0).toDouble(),
        elbowL: (json['elL'] as num? ?? 0).toDouble(),
        elbowR: (json['elR'] as num? ?? 0).toDouble(),
        wristL: (json['wrL'] as num? ?? 0).toDouble(),
        wristR: (json['wrR'] as num? ?? 0).toDouble(),
        hipL: (json['hipL'] as num? ?? 0).toDouble(),
        hipR: (json['hipR'] as num? ?? 0).toDouble(),
        kneeL: (json['knL'] as num? ?? 0).toDouble(),
        kneeR: (json['knR'] as num? ?? 0).toDouble(),
        headPitch: (json['headP'] as num? ?? 0).toDouble(),
        headYaw: (json['headY'] as num? ?? 0).toDouble(),
        torsoPitch: (json['torso'] as num? ?? 0).toDouble(),
      ).clamped();

  @override
  bool operator ==(Object other) =>
      other is ActorPose &&
      shoulderL == other.shoulderL &&
      shoulderR == other.shoulderR &&
      elbowL == other.elbowL &&
      elbowR == other.elbowR &&
      wristL == other.wristL &&
      wristR == other.wristR &&
      hipL == other.hipL &&
      hipR == other.hipR &&
      kneeL == other.kneeL &&
      kneeR == other.kneeR &&
      headPitch == other.headPitch &&
      headYaw == other.headYaw &&
      torsoPitch == other.torsoPitch;

  @override
  int get hashCode => Object.hash(
        shoulderL,
        shoulderR,
        elbowL,
        elbowR,
        wristL,
        wristR,
        hipL,
        hipR,
        kneeL,
        kneeR,
        headPitch,
        headYaw,
        torsoPitch,
      );
}
