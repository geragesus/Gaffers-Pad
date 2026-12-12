/// AUDIT C16: IES-парсер помечает подставленные значения предупреждениями.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/ies_parser.dart';

void main() {
  test('IES без CCT/CRI и с нулевыми канделами: значения подставлены, но помечены', () {
    const ies = '''
IESNA91
[LUMCAT] Test Fixture
TILT=NONE
1 -1.0 1.0 3 1 1 2 0.1 0.1 0.0
1.0 1.0 0.0
0.0 45.0 90.0
0.0
0 0 0
''';
    final data = IesParser().parseString(ies);
    expect(data.colorTemperature, 3200);
    expect(data.cri, 95.0);
    expect(data.lumens, 1000.0);
    expect(data.warnings.join('\n'), contains('Цветовая температура'));
    expect(data.warnings.join('\n'), contains('Индекс цветопередачи'));
    expect(data.warnings.join('\n'), contains('Световой поток'));
  });

  test('IES с явными CCT/CRI: предупреждений о подстановке нет', () {
    const ies = '''
IESNA91
[LUMCAT] Test Fixture
[CCT] 5600K
[CRI] 90
TILT=NONE
1 1000.0 1.0 3 1 1 2 0.1 0.1 0.0
1.0 1.0 0.0
0.0 45.0 90.0
0.0
100 80 10
''';
    final data = IesParser().parseString(ies);
    expect(data.colorTemperature, 5600);
    expect(data.cri, 90.0);
    expect(data.warnings.join('\n'), isNot(contains('Цветовая температура')));
    expect(data.warnings.join('\n'), isNot(contains('Индекс цветопередачи')));
  });
}
