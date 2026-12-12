import 'dart:io';
import 'dart:math' as math;

import '../models/scene_objects/photometric_data.dart';

/// Результат парсинга IES-файла (Req 67.2, 67.4).
class IesData {
  /// Суммарный световой поток, люмены.
  final double lumens;

  /// Угол пучка (50% пиковой интенсивности), градусы.
  final double beamAngle;

  /// Угол поля (10% пиковой интенсивности), градусы.
  final double fieldAngle;

  /// Цветовая температура, Кельвин (если не указано — 3200 K).
  final int colorTemperature;

  /// Индекс цветопередачи, 0-100.
  final double cri;

  /// Описание прибора из заголовка IES-файла.
  final String description;

  /// Список вертикальных углов в градусах.
  final List<double> verticalAngles;

  /// Список горизонтальных углов в градусах.
  final List<double> horizontalAngles;

  /// Матрица значений кандел [горизонт][вертикаль].
  final List<List<double>> candela;

  /// Предупреждения о подставленных значениях (AUDIT C16): какие поля
  /// отсутствовали в файле и чем заменены. Пусто — всё из файла.
  final List<String> warnings;

  const IesData({
    required this.lumens,
    required this.beamAngle,
    required this.fieldAngle,
    required this.colorTemperature,
    required this.cri,
    required this.description,
    required this.verticalAngles,
    required this.horizontalAngles,
    required this.candela,
    this.warnings = const [],
  });

  /// Конвертировать в [PhotometricData] для использования в движке (Req 67.4).
  PhotometricData toPhotometricData() => PhotometricData(
        lumens: lumens,
        beamAngle: beamAngle,
        fieldAngle: fieldAngle,
        colorTemperature: colorTemperature,
        cri: cri,
      );
}

/// Парсер IES-файлов стандарта IESNA LM-63.
///
/// Поддерживает форматы: IESNA86, IESNA91, IESNA95, IESNA02.
///
/// Реализует требования 67.1–67.4:
/// - 67.2: извлечение beam angle, field angle, lumen output, intensity distribution
/// - 67.3: валидация формата и вывод ошибок для некорректных файлов
/// - 67.4: создание [PhotometricData] из распарсенных данных
class IesParser {
  /// Предупреждения текущего разбора (подставленные значения, AUDIT C16).
  final List<String> _warnings = [];

  void _warnOnce(String w) {
    if (!_warnings.contains(w)) _warnings.add(w);
  }

  /// Распарсить IES-файл по пути [filePath].
  ///
  /// Выбрасывает [FormatException] с описательным сообщением если файл невалиден.
  Future<IesData> parse(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw FormatException('IES-файл не найден: $filePath');
    }
    final content = await file.readAsString();
    return parseString(content);
  }

  /// Распарсить IES-данные из строки [content].
  ///
  /// Выбрасывает [FormatException] с описательным сообщением если содержимое невалидно.
  IesData parseString(String content) {
    _warnings.clear();
    // Нормализуем переводы строк и убираем пустые строки.
    final rawLines =
        content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    final lines = rawLines.map((l) => l.trim()).toList();

    // ── Шаг 1: Валидация заголовка (Req 67.3) ─────────────────────────────
    _validateHeader(lines);

    // ── Шаг 2: Извлечение ключевых слов из заголовка ──────────────────────
    final keywords = _extractKeywords(lines);
    final description = _buildDescription(keywords, lines);

    // ── Шаг 3: Поиск строки TILT= ─────────────────────────────────────────
    final tiltIdx = _findTiltLine(lines);

    // ── Шаг 4: Пропустить блок TILT-данных если TILT != NONE ──────────────
    final dataStartIdx = _skipTiltData(lines, tiltIdx);

    // ── Шаг 5: Парсинг числовых данных ────────────────────────────────────
    final dataLines = lines.sublist(dataStartIdx);
    final numbers = _extractNumbers(dataLines);

    if (numbers.length < 13) {
      throw const FormatException(
        'IES-файл: недостаточно числовых данных после блока TILT. '
        'Ожидается минимум 13 значений (лампы, люмены, множитель, углы и т.д.)',
      );
    }

    // ── Шаг 6: Парсинг первой строки с параметрами ────────────────────────
    int idx = 0;
    final numLamps = numbers[idx++].toInt();
    final lumensPerLamp = numbers[idx++];
    final candelaMultiplier = numbers[idx++];
    final numVertAngles = numbers[idx++].toInt();
    final numHorizAngles = numbers[idx++].toInt();
    final photometricType = numbers[idx++].toInt(); // 1=C, 2=B, 3=A
    idx++; // units type (1=feet, 2=meters)
    idx++; // luminous opening width (m or ft)
    idx++; // luminous opening length (m or ft)
    idx++; // luminous opening height (m or ft)
    idx++; // ballast factor
    idx++; // future use (was ballast lamp factor)
    idx++; // input watts

    // Валидация фотометрического типа (Req 67.3)
    if (photometricType < 1 || photometricType > 3) {
      throw FormatException(
        'IES-файл: неверный тип фотометрии ($photometricType). '
        'Допустимые значения: 1 (C-plane), 2 (B-plane), 3 (A-plane)',
      );
    }

    // Валидация количества углов (Req 67.3)
    if (numVertAngles < 1 || numVertAngles > 1801) {
      throw FormatException(
        'IES-файл: недопустимое количество вертикальных углов ($numVertAngles). '
        'Допустимый диапазон: 1–1801',
      );
    }
    if (numHorizAngles < 1 || numHorizAngles > 3601) {
      throw FormatException(
        'IES-файл: недопустимое количество горизонтальных углов ($numHorizAngles). '
        'Допустимый диапазон: 1–3601',
      );
    }

    // Проверяем что данных достаточно для всей матрицы
    final requiredNumbers =
        13 + numVertAngles + numHorizAngles + numVertAngles * numHorizAngles;
    if (numbers.length < requiredNumbers) {
      throw FormatException(
        'IES-файл: недостаточно данных для матрицы кандел. '
        'Ожидается $requiredNumbers чисел, получено ${numbers.length}',
      );
    }

    // ── Шаг 7: Вертикальные углы ──────────────────────────────────────────
    final vertAngles = <double>[];
    for (var i = 0; i < numVertAngles; i++) {
      vertAngles.add(numbers[idx++]);
    }

    // Валидация монотонности вертикальных углов (Req 67.3)
    for (var i = 1; i < vertAngles.length; i++) {
      if (vertAngles[i] < vertAngles[i - 1]) {
        throw FormatException(
          'IES-файл: вертикальные углы должны быть в возрастающем порядке. '
          'Нарушение на позиции $i: ${vertAngles[i - 1]} > ${vertAngles[i]}',
        );
      }
    }

    // ── Шаг 8: Горизонтальные углы ────────────────────────────────────────
    final horizAngles = <double>[];
    for (var i = 0; i < numHorizAngles; i++) {
      horizAngles.add(numbers[idx++]);
    }

    // ── Шаг 9: Матрица значений кандел ────────────────────────────────────
    final candela = <List<double>>[];
    for (var h = 0; h < numHorizAngles; h++) {
      final row = <double>[];
      for (var v = 0; v < numVertAngles; v++) {
        final raw = numbers[idx++];
        if (raw < 0) {
          throw FormatException(
            'IES-файл: отрицательное значение кандел ($raw) '
            'в строке $h, столбце $v',
          );
        }
        row.add(raw * candelaMultiplier);
      }
      candela.add(row);
    }

    // ── Шаг 10: Расчёт светового потока ───────────────────────────────────
    final totalLumens = _calculateTotalLumens(
      lumensPerLamp: lumensPerLamp,
      numLamps: numLamps,
      candela: candela,
      vertAngles: vertAngles,
      horizAngles: horizAngles,
    );

    // ── Шаг 11: Расчёт beam/field angle из распределения кандел (Req 67.2) ─
    final beamAngle = _calculateAngle(candela, vertAngles, 0.5);
    final fieldAngle = _calculateAngle(candela, vertAngles, 0.1);

    // ── Шаг 12: Цветовая температура из ключевых слов ─────────────────────
    final colorTemp = _parseColorTemperature(keywords);
    final cri = _parseCri(keywords);

    return IesData(
      lumens: totalLumens,
      beamAngle: beamAngle,
      fieldAngle: fieldAngle,
      colorTemperature: colorTemp,
      cri: cri,
      description: description,
      verticalAngles: vertAngles,
      horizontalAngles: horizAngles,
      candela: candela,
      warnings: List.unmodifiable(_warnings),
    );
  }

  // ── Валидация заголовка ─────────────────────────────────────────────────

  /// Проверяет, что файл начинается с допустимого IES-заголовка (Req 67.3).
  ///
  /// Поддерживаемые версии: IESNA86, IESNA91, IESNA95, IESNA02, IES:LM-63.
  void _validateHeader(List<String> lines) {
    if (lines.isEmpty) {
      throw const FormatException('IES-файл пуст');
    }

    // Ищем заголовок в первых 5 строках
    final validHeaders = [
      'IESNA86',
      'IESNA91',
      'IESNA95',
      'IESNA02',
      'IES:LM-63',
      'IESNA:LM-63',
      'IES',
    ];

    bool found = false;
    for (var i = 0; i < math.min(5, lines.length); i++) {
      final upper = lines[i].toUpperCase();
      for (final header in validHeaders) {
        if (upper.startsWith(header)) {
          found = true;
          break;
        }
      }
      // Нестрогая проверка: некоторые файлы начинаются сразу с [FILEINFO]
      if (lines[i].startsWith('[')) {
        found = true;
        break;
      }
      if (found) break;
    }

    if (!found) {
      // Проверяем наличие TILT= в файле как признак IES-формата
      final hasTilt = lines.any((l) => l.startsWith('TILT='));
      if (!hasTilt) {
        throw const FormatException(
          'IES-файл: неверный формат. '
          'Ожидается заголовок IESNA86/IESNA91/IESNA95/IESNA02 '
          'или ключевые слова в формате [KEYWORD]',
        );
      }
    }
  }

  // ── Извлечение ключевых слов ─────────────────────────────────────────────

  /// Извлечь словарь [KEYWORD] value из заголовка IES-файла.
  Map<String, String> _extractKeywords(List<String> lines) {
    final keywords = <String, String>{};
    for (final line in lines) {
      if (line.startsWith('TILT=')) break;
      if (line.startsWith('[')) {
        final bracketEnd = line.indexOf(']');
        if (bracketEnd > 1) {
          final key = line.substring(1, bracketEnd).toUpperCase();
          final value = line.substring(bracketEnd + 1).trim();
          keywords[key] = value;
        }
      }
    }
    return keywords;
  }

  /// Составить описание прибора из ключевых слов и первых строк.
  String _buildDescription(
    Map<String, String> keywords,
    List<String> lines,
  ) {
    // Предпочтительные ключевые слова для описания
    for (final key in ['LUMINAIRE', 'FIXTURE', 'LAMP', 'MANUFAC', 'LUMCAT']) {
      if (keywords.containsKey(key)) {
        return keywords[key]!;
      }
    }

    // Fallback: берём первую нераспознанную строку
    for (final line in lines) {
      if (line.startsWith('[') || line.startsWith('TILT=')) break;
      if (!line.toUpperCase().startsWith('IESNA') &&
          !line.toUpperCase().startsWith('IES:') &&
          line.isNotEmpty) {
        return line;
      }
    }

    return '';
  }

  // ── Поиск блока TILT ───────────────────────────────────────────────────

  /// Найти индекс строки с TILT=.
  int _findTiltLine(List<String> lines) {
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].startsWith('TILT=')) return i;
    }
    throw const FormatException(
      'IES-файл: отсутствует обязательная строка TILT=',
    );
  }

  /// Определить начало числовых данных после блока TILT.
  ///
  /// Если TILT=NONE, данные начинаются сразу после строки TILT=.
  /// Если TILT=INCLUDE или TILT=filename, пропускаем строки с TILT-данными.
  int _skipTiltData(List<String> lines, int tiltIdx) {
    final tiltLine = lines[tiltIdx];

    // TILT=NONE: данные сразу следуют
    if (tiltLine.toUpperCase() == 'TILT=NONE') {
      return tiltIdx + 1;
    }

    // TILT=INCLUDE: следующие 3 строки — данные наклона (количество точек,
    // углы, множители), пропускаем их
    if (tiltLine.toUpperCase() == 'TILT=INCLUDE') {
      // Строка 1: количество точек наклона
      if (tiltIdx + 1 >= lines.length) {
        throw const FormatException(
          'IES-файл: ожидаются данные TILT=INCLUDE, но файл обрывается',
        );
      }
      final countStr = lines[tiltIdx + 1];
      final count = int.tryParse(countStr) ?? 0;
      // Пропускаем 3 строки данных: count, angles, multipliers
      return tiltIdx + 1 + 3 + (count > 0 ? 0 : 0);
    }

    // TILT=filename или другое: игнорируем и идём дальше
    return tiltIdx + 1;
  }

  // ── Числовые данные ──────────────────────────────────────────────────────

  /// Извлечь все числа из списка строк.
  List<double> _extractNumbers(List<String> lines) {
    final numbers = <double>[];
    for (final line in lines) {
      // Пропускаем строки-комментарии
      if (line.startsWith(';')) continue;
      for (final token in line.split(RegExp(r'[\s,]+'))) {
        final cleaned = token.trim();
        if (cleaned.isEmpty) continue;
        final n = double.tryParse(cleaned);
        if (n != null) numbers.add(n);
      }
    }
    return numbers;
  }

  // ── Расчёт светового потока ──────────────────────────────────────────────

  /// Рассчитать суммарный световой поток.
  ///
  /// Если [lumensPerLamp] задан явно (> 0), использует его.
  /// Иначе интегрирует по матрице кандел.
  double _calculateTotalLumens({
    required double lumensPerLamp,
    required int numLamps,
    required List<List<double>> candela,
    required List<double> vertAngles,
    required List<double> horizAngles,
  }) {
    // Если люмены указаны явно (нет -1 = measure)
    if (lumensPerLamp > 0) {
      return lumensPerLamp * numLamps;
    }

    // Иначе интегрируем распределение кандел (приближение для симметричных приборов)
    if (candela.isEmpty || vertAngles.isEmpty) {
      _warnOnce(
          'Световой поток не вычисляется из матрицы кандел: подставлено 1000 лм.');
      return 1000.0;
    }

    final profile = candela.first;
    double sum = 0;
    for (var i = 0; i < profile.length - 1; i++) {
      final angle1 = vertAngles[i] * math.pi / 180;
      final angle2 = vertAngles[i + 1] * math.pi / 180;
      final cd = (profile[i] + profile[i + 1]) / 2;
      // Приближение: E = 2π * cd * |cos(a1) - cos(a2)|
      sum += 2 * math.pi * cd * (math.cos(angle1) - math.cos(angle2)).abs();
    }

    if (sum > 0) return sum * numLamps;
    _warnOnce(
        'Световой поток не вычисляется из матрицы кандел: подставлено 1000 лм.');
    return 1000.0;
  }

  // ── Расчёт beam/field angle ──────────────────────────────────────────────

  /// Рассчитать угол при заданном уровне интенсивности (Req 67.2).
  ///
  /// [fraction] = 0.5 → beam angle (50% пиковой интенсивности)
  /// [fraction] = 0.1 → field angle (10% пиковой интенсивности)
  ///
  /// Результат — полный угол конуса (удвоенный полуугол).
  double _calculateAngle(
    List<List<double>> candela,
    List<double> vertAngles,
    double fraction,
  ) {
    if (candela.isEmpty || vertAngles.isEmpty) {
      _warnOnce('Углы пучка/поля не вычисляются из матрицы кандел: подставлено 45°.');
      return 45.0;
    }

    // Берём средний горизонтальный срез для симметричных приборов,
    // или первый — для несимметричных.
    final profile = candela.first;
    if (profile.isEmpty) {
      _warnOnce('Углы пучка/поля не вычисляются из матрицы кандел: подставлено 45°.');
      return 45.0;
    }

    final maxCandela = profile.reduce(math.max);
    if (maxCandela <= 0) return 0.0;

    final threshold = maxCandela * fraction;

    // Ищем первый угол, при котором интенсивность падает до threshold
    for (var i = 1; i < profile.length; i++) {
      if (profile[i] <= threshold) {
        if (i == 0) return 0.0;
        // Линейная интерполяция между углами i-1 и i
        final prev = profile[i - 1];
        final curr = profile[i];
        final denom = prev - curr;
        if (denom.abs() < 1e-12) {
          return vertAngles[i] * 2;
        }
        final t = (prev - threshold) / denom;
        final interpAngle =
            vertAngles[i - 1] + t * (vertAngles[i] - vertAngles[i - 1]);
        return interpAngle * 2; // полный угол конуса
      }
    }

    // Если порог не достигнут — возвращаем максимальный угол
    return vertAngles.last * 2;
  }

  // ── Ключевые слова: цвет ────────────────────────────────────────────────

  /// Извлечь цветовую температуру из ключевых слов IES-файла.
  int _parseColorTemperature(Map<String, String> keywords) {
    // Стандартные ключевые слова для цветовой температуры
    for (final key in ['CCT', 'COLORTEMP', 'COLORTEMPERATURE', 'CT']) {
      if (keywords.containsKey(key)) {
        final raw = keywords[key]!;
        // Извлекаем число из строки типа "3200K", "3200 K", "3200"
        final match = RegExp(r'(\d{3,5})').firstMatch(raw);
        if (match != null) {
          final val = int.tryParse(match.group(1)!);
          if (val != null && val >= 1000 && val <= 20000) return val;
        }
      }
    }

    // Попытка определить по тексту описания
    for (final value in keywords.values) {
      final match = RegExp(r'(\d{4})[\s]*K').firstMatch(value);
      if (match != null) {
        final val = int.tryParse(match.group(1)!);
        if (val != null && val >= 1000 && val <= 20000) return val;
      }
    }

    _warnOnce('Цветовая температура не указана в IES: подставлено 3200 K.');
    return 3200; // дефолт для студийного оборудования
  }

  /// Извлечь индекс цветопередачи из ключевых слов IES-файла.
  double _parseCri(Map<String, String> keywords) {
    for (final key in ['CRI', 'RA', 'COLORRENDEXINDEX']) {
      if (keywords.containsKey(key)) {
        final raw = keywords[key]!;
        final match = RegExp(r'(\d{1,3})').firstMatch(raw);
        if (match != null) {
          final val = double.tryParse(match.group(1)!);
          if (val != null && val >= 0 && val <= 100) return val;
        }
      }
    }
    _warnOnce('Индекс цветопередачи не указан в IES: подставлено 95.');
    return 95.0; // высокое качество цветопередачи по умолчанию
  }
}
