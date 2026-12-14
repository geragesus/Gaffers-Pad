/// Шаг 6 (миниатюры): сигнатура кадра, файловый кэш, декодирование dataURL.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/models/geometry/point3d.dart';
import 'package:gaffers_pad/models/project/camera_point.dart';
import 'package:gaffers_pad/models/project/shot.dart';
import 'package:gaffers_pad/models/scene_objects/fixture.dart';
import 'package:gaffers_pad/models/scene_objects/photometric_data.dart';
import 'package:gaffers_pad/models/scene_state.dart';
import 'package:gaffers_pad/services/shot_thumbnail_store.dart';

Shot _shot({SceneState? scene, List<CameraPoint> points = const [], String format = '16:9'}) {
  return Shot(
    id: 'shot-1',
    number: '1',
    sceneState: scene ?? SceneState.empty(),
    cameraPoints: points,
    format: format,
  );
}

SceneState _sceneWithFixture(double x) {
  const fixture = Fixture(
    id: 'f1',
    model: 'Test',
    position: Point3D(1, 1, 2),
    photometricData: PhotometricData(
      lumens: 1000,
      beamAngle: 45,
      fieldAngle: 90,
      colorTemperature: 3200,
    ),
  );
  return SceneState.empty()
      .addFixture(fixture.copyWith(position: Point3D(x, 1, 2)));
}

void main() {
  group('fnv1aHex', () {
    test('детерминирован и чувствителен к входу', () {
      expect(fnv1aHex('кадр'), fnv1aHex('кадр'));
      expect(fnv1aHex('кадр'), isNot(fnv1aHex('кадр!')));
      expect(fnv1aHex(''), hasLength(8));
    });
  });

  group('shotThumbnailSignature', () {
    test('одинаковые кадры — одинаковая сигнатура', () {
      expect(shotThumbnailSignature(_shot()), shotThumbnailSignature(_shot()));
    });

    test('движение прибора меняет сигнатуру', () {
      final a = shotThumbnailSignature(_shot(scene: _sceneWithFixture(1)));
      final b = shotThumbnailSignature(_shot(scene: _sceneWithFixture(2)));
      expect(a, isNot(b));
    });

    test('точка камеры и формат меняют сигнатуру', () {
      const point = CameraPoint(
          id: 'p1', time: 0, x: 1, y: 2, height: 1.5, yaw: 30, focalLength: 35);
      const moved = CameraPoint(
          id: 'p1', time: 0, x: 5, y: 2, height: 1.5, yaw: 30, focalLength: 35);
      expect(shotThumbnailSignature(_shot(points: [point])),
          isNot(shotThumbnailSignature(_shot(points: [moved]))));
      expect(shotThumbnailSignature(_shot()),
          isNot(shotThumbnailSignature(_shot(format: '2.39:1'))));
    });
  });

  group('ShotThumbnailStore', () {
    late Directory tmp;
    setUp(() async => tmp = await Directory.systemTemp.createTemp('gaffer_thumb_'));
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('save/load round-trip; отсутствующий ключ — null', () async {
      final store = ShotThumbnailStore(tmp);
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      expect(await store.load('shot-1', 'abcd1234'), isNull);
      await store.save('shot-1', 'abcd1234', bytes);
      expect(await store.load('shot-1', 'abcd1234'), bytes);
      expect(await store.load('shot-1', 'другая'), isNull);
    });

    test('id с опасными символами санитизируются в имени файла', () async {
      final store = ShotThumbnailStore(tmp);
      final file = store.fileFor('../evil/id', 'sig');
      expect(file.parent.path, tmp.path);
      expect(file.uri.pathSegments.last, '___evil_id_sig.png');
    });
  });

  group('decodePngDataUrl', () {
    test('валидный dataURL декодируется; прочий ввод — null', () {
      final bytes = Uint8List.fromList([137, 80, 78, 71]);
      final url = 'data:image/png;base64,${base64Encode(bytes)}';
      expect(decodePngDataUrl(url), bytes);
      expect(decodePngDataUrl(null), isNull);
      expect(decodePngDataUrl('data:image/jpeg;base64,AAAA'), isNull);
      expect(decodePngDataUrl('data:image/png;base64,%%%не-base64%%%'), isNull);
    });
  });

}
