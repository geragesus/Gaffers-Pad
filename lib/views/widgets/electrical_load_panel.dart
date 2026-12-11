import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/electrical_service.dart';
import '../../theme/app_theme.dart';

/// Панель электрической нагрузки с визуальными индикаторами.
///
/// Реализует требования:
/// - 46.3: Предупреждения при превышении лимитов фаз
/// - 46.5: Визуальные индикаторы (зелёный / жёлтый / красный)
/// - 70.4: Рекомендация мощности генератора
class ElectricalLoadPanel extends ConsumerStatefulWidget {
  const ElectricalLoadPanel({super.key});

  @override
  ConsumerState<ElectricalLoadPanel> createState() =>
      _ElectricalLoadPanelState();
}

class _ElectricalLoadPanelState extends ConsumerState<ElectricalLoadPanel> {
  /// Лимит мощности на фазу в Ваттах (настраивается пользователем).
  double _phaseLimitW = 3680.0; // 16А × 230В

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(electricalServiceProvider);
    final load = service.calculateLoad(phaseLimitW: _phaseLimitW);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Заголовок ─────────────────────────────────────────────────
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Электрическая нагрузка',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            Text(
              '${(load.totalPower / 1000).toStringAsFixed(2)} кВт',
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Настройка лимита фазы ─────────────────────────────────────
        Row(
          children: [
            const Text(
              'Лимит фазы:',
              style: TextStyle(fontSize: 11, color: Colors.white54),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Slider(
                value: _phaseLimitW.clamp(500.0, 10000.0),
                min: 500,
                max: 10000,
                divisions: 19,
                label: '${(_phaseLimitW / 1000).toStringAsFixed(1)} кВт',
                onChanged: (v) => setState(() => _phaseLimitW = v),
              ),
            ),
            SizedBox(
              width: 56,
              child: Text(
                '${(_phaseLimitW / 1000).toStringAsFixed(1)} кВт',
                style: const TextStyle(fontSize: 11, color: Colors.white54),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // ── Индикаторы по фазам ───────────────────────────────────────
        ...ElectricalPhase.values.map((phase) {
          final power = load.powerPerPhase[phase] ?? 0.0;
          final current = load.currentPerPhase[phase] ?? 0.0;
          return _PhaseIndicator(
            phase: phase,
            powerW: power,
            currentA: current,
            limitW: _phaseLimitW,
          );
        }),

        const SizedBox(height: 8),

        // ── Пусковой ток и генератор (Req 70.3–70.4) ─────────────────
        _InfoRow(
          label: 'Пиковый пусковой ток:',
          value: '${load.peakInrushCurrent.toStringAsFixed(1)} А',
          icon: Icons.bolt_outlined,
          color: load.peakInrushCurrent > 100
              ? AppTheme.warning
              : AppTheme.textSecondary,
        ),
        if (load.recommendedGeneratorKw > 0) ...[
          const SizedBox(height: 4),
          _InfoRow(
            label: 'Рекомендован генератор:',
            value: '${load.recommendedGeneratorKw.toStringAsFixed(1)} кВт',
            icon: Icons.power_outlined,
            color: load.recommendedGeneratorKw > 20
                ? AppTheme.warning
                : AppTheme.textSecondary,
          ),
        ],

        // ── Предупреждения (Req 46.3) ─────────────────────────────────
        if (load.warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Divider(height: 1),
          const SizedBox(height: 8),
          ...load.warnings.map(
            (w) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      size: 14, color: AppTheme.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      w,
                      style: const TextStyle(fontSize: 11, color: AppTheme.warning),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Индикатор нагрузки одной фазы (Req 46.5).
class _PhaseIndicator extends StatelessWidget {
  final ElectricalPhase phase;
  final double powerW;
  final double currentA;
  final double limitW;

  const _PhaseIndicator({
    required this.phase,
    required this.powerW,
    required this.currentA,
    required this.limitW,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = limitW > 0 ? (powerW / limitW).clamp(0.0, 1.0) : 0.0;
    final color = _loadColor(ratio);
    final label = phase.name.toUpperCase();

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  // Цветовой индикатор статуса (Req 46.5)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Фаза $label',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
              Text(
                '${powerW.toStringAsFixed(0)} Вт  '
                '(${currentA.toStringAsFixed(1)} А)',
                style: TextStyle(fontSize: 10, color: color),
              ),
            ],
          ),
          const SizedBox(height: 3),
          // Прогресс-бар нагрузки
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: Colors.white12,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  /// Цвет индикатора нагрузки по соотношению (Req 46.5).
  ///
  /// - > 95%: красный (превышение)
  /// - > 75%: жёлтый (предупреждение)
  /// - иначе: зелёный (норма)
  Color _loadColor(double ratio) {
    if (ratio > 0.95) return AppTheme.error;
    if (ratio > 0.75) return AppTheme.warning;
    return AppTheme.success;
  }
}

/// Строка информации с иконкой.
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _InfoRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
        ),
        Text(
          value,
          style: TextStyle(fontSize: 11, color: color),
        ),
      ],
    );
  }
}
