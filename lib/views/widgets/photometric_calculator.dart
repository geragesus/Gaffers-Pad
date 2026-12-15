import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/geometry/point.dart';
import '../../services/photometric_engine.dart';

/// Провайдер последней измеренной точки (мировые координаты).
final measuredPointProvider = StateProvider<Point?>((ref) => null);

/// Провайдер результата измерения освещённости.
final illuminanceResultProvider =
    StateProvider<IlluminanceResult?>((ref) => null);

/// Интерактивный фотометрический калькулятор.
///
/// Реализует требования:
/// - 40.1: Клик для измерения освещённости в точке
/// - 40.2: Суммирование вкладов всех приборов
/// - 40.3: Расчёт рекомендуемой диафрагмы
/// - 40.4: Отображение результата
class PhotometricCalculatorPanel extends ConsumerStatefulWidget {
  const PhotometricCalculatorPanel({super.key});

  @override
  ConsumerState<PhotometricCalculatorPanel> createState() =>
      _PhotometricCalculatorPanelState();
}

class _PhotometricCalculatorPanelState
    extends ConsumerState<PhotometricCalculatorPanel> {
  final _engine = const PhotometricEngine();

  int _iso = 800;
  double _shutterAngle = 180.0;
  double _fps = 24.0;

  @override
  Widget build(BuildContext context) {
    final measuredPoint = ref.watch(measuredPointProvider);
    final result = ref.watch(illuminanceResultProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Фотометрический калькулятор',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        const Text(
          'Кликните на холсте для измерения освещённости',
          style: TextStyle(fontSize: 11, color: Colors.white54),
        ),
        const SizedBox(height: 12),

        // Параметры камеры
        _ParamRow(
          label: 'ISO',
          value: _iso.toString(),
          onTap: () => _editIso(context),
        ),
        _ParamRow(
          label: 'Угол затвора',
          value: '${_shutterAngle.toStringAsFixed(0)}°',
          onTap: () => _editShutter(context),
        ),
        _ParamRow(
          label: 'FPS',
          value: _fps.toStringAsFixed(0),
          onTap: () => _editFps(context),
        ),

        if (measuredPoint != null) ...[
          const Divider(height: 20),
          Text(
            'Точка: X=${measuredPoint.x.toStringAsFixed(2)} Y=${measuredPoint.y.toStringAsFixed(2)} м',
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
          const SizedBox(height: 8),
        ],

        if (result != null) ...[
          // Освещённость
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF38332A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Освещённость',
                        style: TextStyle(fontSize: 12, color: Colors.white54)),
                    Text(
                      '${result.totalLux.toStringAsFixed(0)} лк',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // Рекомендуемая диафрагма
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Диафрагма',
                        style: TextStyle(fontSize: 12, color: Colors.white54)),
                    Text(
                      'f/${_calcFStop(result.totalLux).toStringAsFixed(1)}',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFFB300)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Вклад каждого прибора
          if (result.contributions.isNotEmpty) ...[
            const Text('Вклад приборов:',
                style: TextStyle(fontSize: 11, color: Colors.white54)),
            const SizedBox(height: 4),
            ...result.contributions.entries
                .where((e) => e.value > 0.1)
                .map((e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              e.key.substring(0, math.min(8, e.key.length)),
                              style: const TextStyle(
                                  fontSize: 10, color: Colors.white38),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${e.value.toStringAsFixed(0)} лк',
                            style: const TextStyle(
                                fontSize: 10, color: Colors.white54),
                          ),
                        ],
                      ),
                    )),
          ],
        ],
      ],
    );
  }

  double _calcFStop(double lux) {
    return _engine.luxToFStop(
      lux: lux,
      iso: _iso,
      shutterAngle: _shutterAngle,
      fps: _fps,
    );
  }

  Future<void> _editIso(BuildContext context) async {
    final ctrl = TextEditingController(text: _iso.toString());
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ISO'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('OK')),
        ],
      ),
    );
    if (result != null) {
      final v = int.tryParse(result);
      if (v != null && v > 0) setState(() => _iso = v);
    }
  }

  Future<void> _editShutter(BuildContext context) async {
    final ctrl = TextEditingController(text: _shutterAngle.toStringAsFixed(0));
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Угол затвора (градусы)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('OK')),
        ],
      ),
    );
    if (result != null) {
      final v = double.tryParse(result);
      if (v != null && v > 0 && v <= 360) setState(() => _shutterAngle = v);
    }
  }

  Future<void> _editFps(BuildContext context) async {
    final ctrl = TextEditingController(text: _fps.toStringAsFixed(0));
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Частота кадров (FPS)'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('OK')),
        ],
      ),
    );
    if (result != null) {
      final v = double.tryParse(result);
      if (v != null && v > 0) setState(() => _fps = v);
    }
  }
}

class _ParamRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _ParamRow(
      {required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.white54)),
              Row(children: [
                Text(value, style: const TextStyle(fontSize: 12)),
                const SizedBox(width: 4),
                const Icon(Icons.edit, size: 12, color: Colors.white38),
              ]),
            ],
          ),
        ),
      );
}
