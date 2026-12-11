import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/scene_objects/fixture.dart';
import 'scene_controller.dart';

/// Фаза электропитания.
enum ElectricalPhase { l1, l2, l3 }

/// Результат расчёта электрической нагрузки.
class ElectricalLoad {
  final Map<ElectricalPhase, double> powerPerPhase; // Вт
  final double totalPower; // Вт
  final Map<ElectricalPhase, double> currentPerPhase; // А (при 220В)
  final double peakInrushCurrent; // А суммарный пусковой ток
  final Map<ElectricalPhase, double>
      inrushPerPhase; // Вт пускового тока по фазам
  final double
      recommendedGeneratorKw; // кВт рекомендуемого генератора (Req 70.4)
  final List<String> warnings;

  const ElectricalLoad({
    required this.powerPerPhase,
    required this.totalPower,
    required this.currentPerPhase,
    required this.peakInrushCurrent,
    required this.inrushPerPhase,
    required this.recommendedGeneratorKw,
    required this.warnings,
  });
}

/// Сервис расчёта электрической нагрузки.
///
/// Реализует требования:
/// - 46.1: Назначение фаз приборам
/// - 46.2: Суммирование мощности по фазам
/// - 46.3: Предупреждения при превышении лимитов
/// - 46.4: Учёт текущей мощности прибора
/// - 46.5: Визуальные индикаторы
/// - 70.1–70.5: Расчёт пускового тока
class ElectricalService {
  final Ref _ref;

  ElectricalService(this._ref);

  static const double _voltage = 220.0;
  static const double _defaultPhaseLimit = 3680.0; // 16А × 230В

  /// Типовые множители пускового тока по категориям приборов (Req 70.1–70.2).
  ///
  /// - LED: малый пусковой ток (~1.5×)
  /// - HMI / MSR: высокий пусковой ток (~5×)
  /// - Tungsten / Halogen: умеренный (~2×)
  /// - Fresnel / PAR: умеренный (~2.5×)
  /// - Generic (по умолчанию): ~3×
  static const Map<String, double> _inrushMultipliers = {
    'led': 1.5,
    'hmi': 5.0,
    'msr': 5.0,
    'tungsten': 2.0,
    'halogen': 2.0,
    'fresnel': 2.5,
    'par': 2.5,
    'fluorescent': 1.8,
    'kinoflo': 1.8,
    'default': 3.0,
  };

  /// Определить множитель пускового тока для прибора (Req 70.2).
  ///
  /// Ищет ключевые слова в названии модели и производителя.
  double getInrushMultiplier(Fixture fixture) {
    final key = '${fixture.model} ${fixture.manufacturer}'.toLowerCase();
    for (final entry in _inrushMultipliers.entries) {
      if (entry.key != 'default' && key.contains(entry.key)) {
        return entry.value;
      }
    }
    return _inrushMultipliers['default']!;
  }

  /// Назначить фазу прибору (Req 46.1).
  void assignPhase(String fixtureId, ElectricalPhase phase) {
    _ref.read(phaseAssignmentsProvider.notifier).state = {
      ..._ref.read(phaseAssignmentsProvider),
      fixtureId: phase,
    };
  }

  /// Рассчитать электрическую нагрузку (Req 46.2, 46.4, 70.1–70.5).
  ElectricalLoad calculateLoad({
    double phaseLimitW = _defaultPhaseLimit,
  }) {
    final scene = _ref.read(sceneControllerProvider);
    final phases = _ref.read(phaseAssignmentsProvider);

    final powerPerPhase = <ElectricalPhase, double>{
      ElectricalPhase.l1: 0,
      ElectricalPhase.l2: 0,
      ElectricalPhase.l3: 0,
    };

    // Пусковой ток по фазам (Req 70.3)
    final inrushPerPhase = <ElectricalPhase, double>{
      ElectricalPhase.l1: 0,
      ElectricalPhase.l2: 0,
      ElectricalPhase.l3: 0,
    };

    for (final fixture in scene.fixtures) {
      // Мощность с учётом текущего уровня (Req 46.4)
      final wattage = _getFixtureWattage(fixture) * fixture.power;
      final phase = phases[fixture.id] ?? ElectricalPhase.l1;
      powerPerPhase[phase] = (powerPerPhase[phase] ?? 0) + wattage;

      // Пусковой ток с учётом типа прибора (Req 70.2)
      final multiplier = getInrushMultiplier(fixture);
      inrushPerPhase[phase] =
          (inrushPerPhase[phase] ?? 0) + (wattage * multiplier);
    }

    final totalPower = powerPerPhase.values.fold(0.0, (sum, p) => sum + p);
    final totalInrushW = inrushPerPhase.values.fold(0.0, (sum, p) => sum + p);

    // Ток по фазам (Req 46.2)
    final currentPerPhase = powerPerPhase.map(
      (phase, power) => MapEntry(phase, power / _voltage),
    );

    // Пиковый пусковой ток (Req 70.3)
    final peakInrushCurrent = totalInrushW / _voltage;

    // Рекомендуемая мощность генератора с 25% запасом (Req 70.4)
    final recommendedGeneratorKw = (totalInrushW * 1.25) / 1000;

    // Предупреждения (Req 46.3)
    final warnings = <String>[];
    for (final entry in powerPerPhase.entries) {
      if (entry.value > phaseLimitW) {
        warnings.add(
          'Фаза ${entry.key.name.toUpperCase()}: '
          '${entry.value.toStringAsFixed(0)} Вт '
          '(лимит ${phaseLimitW.toStringAsFixed(0)} Вт)',
        );
      }
    }

    // Рекомендация генератора при высокой суммарной нагрузке (Req 70.4)
    if (totalPower > 5000) {
      warnings.add(
        'Рекомендуемая мощность генератора: '
        '${recommendedGeneratorKw.toStringAsFixed(1)} кВт '
        '(с учётом пускового тока и 25% запаса)',
      );
    }

    // Предупреждение о дисбалансе фаз (Req 70.5)
    final powers = powerPerPhase.values.toList();
    final maxPower = powers.reduce((a, b) => a > b ? a : b);
    final minPower = powers.reduce((a, b) => a < b ? a : b);
    if (maxPower > 0 && (maxPower - minPower) / maxPower > 0.3) {
      warnings.add(
        'Дисбаланс фаз: разница > 30%. '
        'Перераспределите нагрузку для оптимальной работы.',
      );
    }

    return ElectricalLoad(
      powerPerPhase: powerPerPhase,
      totalPower: totalPower,
      currentPerPhase: currentPerPhase,
      peakInrushCurrent: peakInrushCurrent,
      inrushPerPhase: inrushPerPhase,
      recommendedGeneratorKw: recommendedGeneratorKw,
      warnings: warnings,
    );
  }

  double _getFixtureWattage(Fixture fixture) {
    // Примерная мощность по световому потоку (100 лм/Вт для LED)
    return fixture.photometricData.lumens / 100.0;
  }
}

/// Провайдер назначений фаз (fixtureId → phase).
///
/// Публичный для использования в UI-виджетах (например, [FixturePropertiesPanel]).
final phaseAssignmentsProvider =
    StateProvider<Map<String, ElectricalPhase>>((ref) => {});

/// Провайдер сервиса электрики.
final electricalServiceProvider = Provider<ElectricalService>(
  (ref) => ElectricalService(ref),
);
