/// AUDIT C12: импорт DXF POLYLINE + VERTEX (раньше вершины терялись).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/dxf_importer.dart';

const _dxfPolyline = '''
0
SECTION
0
ENTITIES
0
POLYLINE
8
0
70
1
0
VERTEX
8
0
10
0.0
20
0.0
0
VERTEX
8
0
10
5.0
20
0.0
0
VERTEX
8
0
10
5.0
20
4.0
0
SEQEND
0
ENDSEC
0
EOF
''';

void main() {
  test('POLYLINE+VERTEX: замкнутая (70=1) даёт 3 сегмента из 3 вершин', () {
    final segments = DxfImporter().parse(_dxfPolyline);
    expect(segments.length, 3);
    expect(segments[0].start.x, 0.0);
    expect(segments[0].end.x, 5.0);
    expect(segments[1].end.y, 4.0);
    // Замыкающий сегмент: последняя вершина → первая.
    expect(segments[2].start.x, 5.0);
    expect(segments[2].end.x, 0.0);
    expect(segments[2].end.y, 0.0);
  });

  test('POLYLINE без замыкания: сегменты только между соседними вершинами', () {
    final dxf = _dxfPolyline.replaceAll('70\n1', '70\n0');
    final segments = DxfImporter().parse(dxf);
    expect(segments.length, 2);
  });
}
