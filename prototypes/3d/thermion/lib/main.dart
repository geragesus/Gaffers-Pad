import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:thermion_flutter/thermion_flutter.dart';
import 'package:vector_math/vector_math_64.dart' as v;

// Этап 3а: прототип Thermion (Filament). Вне lib/ основного приложения.
void main() => runApp(const MaterialApp(home: ProtoThermion()));

class ProtoThermion extends StatefulWidget {
  const ProtoThermion({super.key});
  @override
  State<ProtoThermion> createState() => _State();
}

class _State extends State<ProtoThermion> with SingleTickerProviderStateMixin {
  ThermionViewer? _viewer;
  String _status = 'Создание Thermion viewer…';
  int _fps = 0;
  int _frames = 0;
  DateTime _windowStart = DateTime.now();
  Timer? _orbit;
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _init();
    _countFps();
  }

  void _countFps() {
    // Ticker (vsync), а не addPostFrameCallback: кадр Thermion обновляет текстуру
    // мимо Flutter-кадров, и postFrame-цепочка замерла бы на нуле.
    _ticker = createTicker((_) {
      _frames++;
      final now = DateTime.now();
      final elapsed = now.difference(_windowStart).inMilliseconds;
      if (elapsed >= 1000) {
        if (mounted) setState(() => _fps = (_frames * 1000 / elapsed).round());
        _frames = 0;
        _windowStart = now;
      }
    })
      ..start();
  }

  Future<MaterialInstance> _lit(double r, double g, double b) async {
    final app = FilamentApp.instance!;
    final mat = await app.createUbershaderMaterial(doubleSided: true);
    await mat.setBaseColorFactor(r, g, b, 1.0);
    await mat.setRoughnessFactor(0.85);
    await mat.setMetallicFactor(0.0);
    return mat.materialInstance;
  }

  Future<void> _init() async {
    try {
      final viewer = await ThermionFlutterPlugin.createViewer();
      _viewer = viewer;
      if (mounted) setState(() => _status = 'Viewer создан, загрузка сцены…');

      await viewer.setBackgroundColor(0.09, 0.10, 0.12, 1.0);
      await viewer.setShadowsEnabled(true);
      await viewer.setShadowType(ShadowType.PCF);

      Future<ThermionAsset> addGeo(Geometry geo, MaterialInstance m, v.Vector3 pos,
          {v.Vector3? scale, double rotY = 0, bool receive = true}) async {
        final a = await viewer.createGeometry(geo, materialInstances: [m]);
        await a.setReceiveShadows(receive);
        await a.setCastShadows(true);
        final q = v.Quaternion.axisAngle(v.Vector3(0, 1, 0), rotY);
        await a.setTransform(v.Matrix4.compose(pos, q, scale ?? v.Vector3.all(1)));
        return a;
      }

      final floorMat = await _lit(0.54, 0.48, 0.39);
      final wallMat = await _lit(0.72, 0.69, 0.64);
      final woodMat = await _lit(0.42, 0.29, 0.18);
      final actorMat1 = await _lit(0.20, 0.33, 0.67);
      final actorMat2 = await _lit(0.67, 0.27, 0.20);
      final skinMat = await _lit(0.85, 0.66, 0.54);

      // Пол 5x4 (uvs: false — у материалов нет текстур; с uvs: true на sphere/cylinder
      // Thermion 0.8.0 падает с "Expected N UVs, got M" на этой машине)
      await addGeo(GeometryUtils.plane(width: 5, height: 4, uvs: false), floorMat, v.Vector3(0, 0, 0));
      // Стены: задняя и боковые (куб, растянутый матрицей)
      await addGeo(GeometryUtils.cube(uvs: false), wallMat, v.Vector3(0, 1.35, -2), scale: v.Vector3(5, 2.7, 0.1));
      await addGeo(GeometryUtils.cube(uvs: false), wallMat, v.Vector3(-2.5, 1.35, 0), scale: v.Vector3(0.1, 2.7, 4));
      await addGeo(GeometryUtils.cube(uvs: false), wallMat, v.Vector3(2.5, 1.35, 0), scale: v.Vector3(0.1, 2.7, 4));
      // Стол
      await addGeo(GeometryUtils.cube(uvs: false), woodMat, v.Vector3(0, 0.75, -1.2), scale: v.Vector3(1.6, 0.08, 0.9));

      // Актёры: цилиндр-тело + сфера-голова
      Future<void> actor(double x, double z, MaterialInstance m) async {
        await addGeo(GeometryUtils.cylinder(radius: 0.17, length: 1.15, uvs: false), m, v.Vector3(x, 0.85, z));
        await addGeo(GeometryUtils.sphere(uvs: false), skinMat, v.Vector3(x, 1.55, z), scale: v.Vector3.all(0.12));
      }
      await actor(-0.6, 0.35, actorMat1);
      await actor(0.75, 0.65, actorMat2);

      // Два GLB-прибора из Blender (fixture.glb), развёрнуты к актёрам
      final f1 = await viewer.loadGltf('assets/fixture.glb');
      await f1.setCastShadows(true);
      await f1.setTransform(v.Matrix4.compose(
          v.Vector3(-1.8, 0, -0.9),
          v.Quaternion.axisAngle(v.Vector3(0, 1, 0), 0.5),
          v.Vector3.all(1)));
      final f2 = await viewer.loadGltf('assets/fixture.glb');
      await f2.setCastShadows(true);
      await f2.setTransform(v.Matrix4.compose(
          v.Vector3(1.8, 0, -0.9),
          v.Quaternion.axisAngle(v.Vector3(0, 1, 0), -0.5),
          v.Vector3.all(1)));

      // Два spot-источника с тенями + слабый направленный для заполнения
      await viewer.addDirectLight(DirectLight.spot(
        position: v.Vector3(-1.8, 1.55, -0.9),
        direction: v.Vector3(1.4, -0.65, 1.2).normalized(),
        intensity: 2500,
        castShadows: true,
        colorTemperature: 3700,
        spotLightConeInner: math.pi / 7,
        spotLightConeOuter: math.pi / 3.2,
        falloffRadius: 10,
      ));
      await viewer.addDirectLight(DirectLight.spot(
        position: v.Vector3(1.8, 1.55, -0.9),
        direction: v.Vector3(-1.1, -0.65, 1.5).normalized(),
        intensity: 2500,
        castShadows: true,
        colorTemperature: 5600,
        spotLightConeInner: math.pi / 7,
        spotLightConeOuter: math.pi / 3.2,
        falloffRadius: 10,
      ));
      await viewer.addDirectLight(DirectLight.sun(
        direction: v.Vector3(-0.3, -1, -0.4),
        intensity: 1200,
        castShadows: false,
      ));

      final camera = await viewer.getActiveCamera();
      // Экспозиция Filament по умолчанию — солнечная (f/16): интерьер без неё почти чёрный.
      await camera.setExposure(5.6, 60, 800);
      await camera.lookAt(v.Vector3(1.6, 2.0, 2.0));
      var t = 0.0;
      _orbit = Timer.periodic(const Duration(milliseconds: 33), (_) async {
        t += 0.033;
        // Камера внутри комнаты (стены на ±2.5), радиус 2.0 — иначе стены закрывают вид.
        final r = 2.0;
        try {
          await camera.lookAt(v.Vector3(math.sin(0.7 + t * 0.08) * r, 2.0, math.cos(0.7 + t * 0.08) * r),
              focus: v.Vector3(0, 0.9, 0));
        } catch (_) {}
      });

      if (mounted) {
        setState(() => _status = 'Сцена загружена: комната, 2×GLB, 2 spot с тенями. glTF: OK');
      }
    } catch (e, st) {
      debugPrint('$e\n$st');
      if (mounted) setState(() => _status = 'Ошибка Thermion: $e');
    }
  }

  @override
  void dispose() {
    _orbit?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Прототип 3D: Thermion (Filament) — FPS: $_fps')),
      body: Stack(children: [
        if (_viewer != null) Positioned.fill(child: ThermionWidget(viewer: _viewer!)),
        Positioned(left: 12, top: 12, child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
          child: Text('$_status\nFPS Flutter-кадров: $_fps',
              style: const TextStyle(color: Colors.white)),
        )),
      ]),
    );
  }
}
