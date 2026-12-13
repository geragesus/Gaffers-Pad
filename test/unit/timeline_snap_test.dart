/// Шаг 5: магнит таймлайна и обрезка длительности кадра (чистая математика).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/timeline_snap.dart';

void main() {
  group('snapTimelineTime', () {
    test('магнит выключен: время без изменений', () {
      expect(snapTimelineTime(1.37, enabled: false), 1.37);
      expect(snapTimelineTime(-2, enabled: false), 0);
    });

    test('магнит включён: округление к сетке 0.5 с', () {
      expect(snapTimelineTime(1.24, enabled: true), 1.0);
      expect(snapTimelineTime(1.26, enabled: true), 1.5);
      expect(snapTimelineTime(1.74, enabled: true), 1.5);
    });

    test('цель ближе 0.15 с выигрывает у сетки', () {
      // Граница кадра в 1.62: t=1.55 магнитно липнет к ней, хотя сетка дала бы 1.5.
      expect(snapTimelineTime(1.55, enabled: true, targets: const [1.62]), 1.62);
      // Дальше 0.15 от цели — обычная сетка.
      expect(snapTimelineTime(1.4, enabled: true, targets: const [1.62]), 1.5);
    });

    test('отрицательное время зажимается в ноль', () {
      expect(snapTimelineTime(-0.4, enabled: true), 0);
    });
  });

  group('clampShotDuration', () {
    test('обрезка не залезает на следующий кадр', () {
      // Кадры в 0, 7, 14 с: первый можно растянуть максимум до 7 с.
      expect(clampShotDuration(0, 10, const [7, 14]), 7);
      expect(clampShotDuration(0, 3, const [7, 14]), 3);
      expect(clampShotDuration(7, 100, const [0, 14]), 7);
    });

    test('минимум 0.5 с даже вплотную к следующему кадру', () {
      expect(clampShotDuration(6.9, 0.1, const [7.0]), 0.5);
    });

    test('последний кадр без лимита следующей границы', () {
      expect(clampShotDuration(14, 30, const [0, 7]), 30);
    });
  });

  group('timelineWindow (R2 зум/скролл)', () {
    test('fit-режим: всё окно целиком', () {
      final w = timelineWindow(
          duration: 20, zoomPxPerSec: 0, scrollSec: 5, viewportWidth: 1000);
      expect(w.start, 0);
      expect(w.length, 20);
    });

    test('зум: длина окна из px/sec, старт клампится к концу', () {
      final w = timelineWindow(
          duration: 60, zoomPxPerSec: 100, scrollSec: 55, viewportWidth: 1000);
      expect(w.length, 10);
      expect(w.start, 50); // 60−10
      final w2 = timelineWindow(
          duration: 60, zoomPxPerSec: 100, scrollSec: 5, viewportWidth: 1000);
      expect(w2.start, 5);
    });

    test('очень сильный зум не уже 0.5 с', () {
      final w = timelineWindow(
          duration: 60, zoomPxPerSec: 100000, scrollSec: 0, viewportWidth: 1000);
      expect(w.length, closeTo(0.5, 1e-9));
    });
  });

  group('formatTimecode (R2)', () {
    test('мм:сс:кк при 24 fps', () {
      expect(formatTimecode(0, 24), '00:00:00');
      expect(formatTimecode(1.5, 24), '00:01:12');
      expect(formatTimecode(61.25, 24), '01:01:06');
      expect(formatTimecode(-3, 24), '00:00:00');
    });
  });
}
