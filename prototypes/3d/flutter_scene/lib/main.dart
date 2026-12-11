import 'dart:math' as math;
import 'package:flutter/material.dart' hide Material;
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

// Этап 3а: прототип flutter_scene 0.20.0 (последняя версия под Flutter 3.44).
// Актуальная 0.24.6 требует Flutter >=3.47.0 — см. docs/3d-prototype-report.md.
void main() => runApp(const MaterialApp(home: ProtoFScene()));

class ProtoFScene extends StatefulWidget {
  const ProtoFScene({super.key});
  @override
  State<ProtoFScene> createState() => _State();
}

class _State extends State<ProtoFScene> {
  final Scene _scene = Scene();
  String _status = 'Загрузка glTF…';
  int _fps = 0;
  int _frames = 0;
  DateTime _windowStart = DateTime.now();

  @override
  void initState() {
    super.initState();
    _build();
    _countFps();
  }

  void _countFps() {
    void tick(_) {
      _frames++;
      final now = DateTime.now();
      final elapsed = now.difference(_windowStart).inMilliseconds;
      if (elapsed >= 1000) {
        if (mounted) setState(() => _fps = (_frames * 1000 / elapsed).round());
        _frames = 0;
        _windowStart = now;
      }
      WidgetsBinding.instance.addPostFrameCallback(tick);
    }
    WidgetsBinding.instance.addPostFrameCallback(tick);
  }

  PhysicallyBasedMaterial _mat(double r, double g, double b) =>
      PhysicallyBasedMaterial()
        ..baseColorFactor = vm.Vector4(r, g, b, 1)
        ..roughnessFactor = 0.85
        ..metallicFactor = 0.0;

  Node _box(double w, double h, double d, Material m, double x, double y, double z) {
    final n = Node(mesh: Mesh(CuboidGeometry(vm.Vector3(w, h, d)), m));
    n.localTransform = vm.Matrix4.translationValues(x, y, z);
    return n;
  }

  Future<void> _build() async {
    try {
      final floorMat = _mat(0.54, 0.48, 0.39);
      final wallMat = _mat(0.72, 0.69, 0.64);
      final woodMat = _mat(0.42, 0.29, 0.18);

      // Пол 5x4 (PlaneGeometry в XZ, нормаль +Y)
      final floor = Node(mesh: Mesh(PlaneGeometry(width: 5, depth: 4), floorMat));
      _scene.add(floor);
      _scene.add(_box(5, 2.7, 0.1, wallMat, 0, 1.35, -2));
      _scene.add(_box(0.1, 2.7, 4, wallMat, -2.5, 1.35, 0));
      _scene.add(_box(0.1, 2.7, 4, wallMat, 2.5, 1.35, 0));
      _scene.add(_box(1.6, 0.08, 0.9, woodMat, 0, 0.75, -1.2));

      void actor(double x, double z, Material m) {
        final body = Node(mesh: Mesh(
            CapsuleGeometry(radius: 0.17, height: 1.05), m));
        body.localTransform = vm.Matrix4.translationValues(x, 0.95, z);
        _scene.add(body);
        final head = Node(mesh: Mesh(
            SphereGeometry(radius: 0.12), _mat(0.85, 0.66, 0.54)));
        head.localTransform = vm.Matrix4.translationValues(x, 1.68, z);
        _scene.add(head);
      }
      actor(-0.6, 0.35, _mat(0.20, 0.33, 0.67));
      actor(0.75, 0.65, _mat(0.67, 0.27, 0.20));

      // Два GLB-прибора (runtime-импорт glTF)
      final f1 = await Node.fromGlbAsset('assets/fixture.glb');
      f1.localTransform = vm.Matrix4.compose(
          vm.Vector3(-1.8, 0, -0.9),
          vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), 0.5),
          vm.Vector3.all(1));
      _scene.add(f1);
      final f2 = await Node.fromGlbAsset('assets/fixture.glb');
      f2.localTransform = vm.Matrix4.compose(
          vm.Vector3(1.8, 0, -0.9),
          vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), -0.5),
          vm.Vector3.all(1));
      _scene.add(f2);

      // Два spot с тенями на позиции головок GLB
      void spot(double x, double z, vm.Vector3 target, vm.Vector3 color) {
        final dir = (target - vm.Vector3(x, 1.55, z)).normalized();
        final node = Node()
          ..localTransform = vm.Matrix4.translationValues(x, 1.55, z)
          ..addComponent(SpotLightComponent(SpotLight(
            color: color,
            intensity: 30,
            direction: dir,
            innerConeAngle: math.pi / 7,
            outerConeAngle: math.pi / 3.2,
            castsShadow: true,
            shadowMapResolution: 1024,
          )));
        _scene.add(node);
      }
      spot(-1.8, -0.9, vm.Vector3(-0.4, 0.9, 0.3), vm.Vector3(1.0, 0.85, 0.62));
      spot(1.8, -0.9, vm.Vector3(0.7, 0.9, 0.6), vm.Vector3(0.65, 0.78, 1.0));

      final fill = Node()
        ..localTransform = vm.Matrix4.translationValues(0, 2.2, 1.5)
        ..addComponent(PointLightComponent(
            PointLight(color: vm.Vector3(0.5, 0.55, 0.7), intensity: 2)));
      _scene.add(fill);

      if (mounted) setState(() => _status = 'Сцена загружена. glTF: OK (fixture.glb ×2)');
    } catch (e, st) {
      debugPrint('$e\n$st');
      if (mounted) setState(() => _status = 'Ошибка flutter_scene: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Прототип 3D: flutter_scene 0.20.0 — FPS: $_fps')),
      body: Stack(children: [
        Positioned.fill(
          child: SceneView(
            _scene,
            cameraBuilder: (elapsed) {
              final t = elapsed.inMicroseconds / 1e6;
              return PerspectiveCamera(
                position: vm.Vector3(math.sin(t * 0.25) * 6.4, 3.1, math.cos(t * 0.25) * 6.4),
                target: vm.Vector3(0, 0.9, 0),
              );
            },
          ),
        ),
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
