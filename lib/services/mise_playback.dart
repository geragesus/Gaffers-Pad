import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Состояние проигрывания мизансцены (Этап 4): текущее время и режим.
/// Длительность вычисляется виджетом таймлайна из маршрутов сцены.
class MisePlaybackState {
  final double time;
  final bool playing;
  final double speed;

  /// Направление проигрывания: 1 — вперёд, −1 — назад (клавиша O в полёте).
  final int direction;

  const MisePlaybackState({
    this.time = 0,
    this.playing = false,
    this.speed = 1.0,
    this.direction = 1,
  });

  MisePlaybackState copyWith({
    double? time,
    bool? playing,
    double? speed,
    int? direction,
  }) =>
      MisePlaybackState(
        time: time ?? this.time,
        playing: playing ?? this.playing,
        speed: speed ?? this.speed,
        direction: direction ?? this.direction,
      );
}

class MisePlaybackNotifier extends StateNotifier<MisePlaybackState> {
  MisePlaybackNotifier() : super(const MisePlaybackState());

  void play() => state = state.copyWith(playing: true, direction: 1);
  void pause() => state = state.copyWith(playing: false);
  void toggle() => state = state.copyWith(playing: !state.playing);
  void playReverse() {
    if (state.playing && state.direction < 0) {
      state = state.copyWith(playing: false);
    } else {
      state = state.copyWith(playing: true, direction: -1);
    }
  }
  void seek(double t) => state = state.copyWith(time: t < 0 ? 0 : t);
  void cycleSpeed() {
    final next = switch (state.speed) {
      0.5 => 1.0,
      1.0 => 2.0,
      _ => 0.5,
    };
    state = state.copyWith(speed: next);
  }

  /// Продвинуть время на dt секунд (с учётом скорости), не дальше duration.
  /// Возвращает true, если достигнут конец и проигрывание остановлено.
  bool advance(double dt, double duration) {
    if (!state.playing) return false;
    final next = state.time + dt * state.speed * state.direction;
    if (state.direction >= 0 && next >= duration) {
      state = state.copyWith(time: duration, playing: false);
      return true;
    }
    if (state.direction < 0 && next <= 0) {
      state = state.copyWith(time: 0, playing: false);
      return true;
    }
    state = state.copyWith(time: next);
    return false;
  }

  void reset() => state = const MisePlaybackState();
}

final misePlaybackProvider =
    StateNotifierProvider<MisePlaybackNotifier, MisePlaybackState>(
        (ref) => MisePlaybackNotifier());
