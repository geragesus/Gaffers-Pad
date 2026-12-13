/// Шаблоны локаций (R7, раздел 7): готовые геометрии из существующих
/// примитивов (стены/проёмы/мебель/стойки/флаги). Чистые билдеры без
/// состояния — покрыты unit-тестами; применение — [applyLocationTemplate].
library;

import '../models/geometry/dimensions.dart';
import '../models/geometry/point.dart';
import '../models/scene_objects/flag.dart';
import '../models/scene_objects/furniture.dart';
import '../models/scene_objects/opening.dart';
import '../models/scene_objects/stand.dart';
import '../models/scene_objects/wall.dart';
import '../models/scene_state.dart';

/// Один шаблон локации: метаданные и готовая геометрия.
class LocationTemplate {
  final String id;
  final String name;
  final String description;
  final String locationType;
  final List<Wall> walls;
  final List<Opening> openings;
  final List<Furniture> furniture;
  final List<Stand> stands;
  final List<Flag> flags;

  const LocationTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.locationType,
    this.walls = const [],
    this.openings = const [],
    this.furniture = const [],
    this.stands = const [],
    this.flags = const [],
  });
}

/// Применить шаблон: заменить геометрию сцены (стены/проёмы/мебель/стойки/
/// флаги) и тип локации. Актёры, камеры, приборы и таймлайн не трогаются.
SceneState applyLocationTemplate(SceneState scene, LocationTemplate t) =>
    scene.copyWith(
      walls: t.walls,
      openings: t.openings,
      furniture: t.furniture,
      stands: t.stands,
      flags: t.flags,
      locationType: t.locationType,
    );

/// Счётчик id внутри одного билдера шаблона.
class _Ids {
  final String prefix;
  int _n = 0;
  _Ids(this.prefix);
  String next(String kind) => '$prefix-$kind${_n++}';
}

Wall _wall(_Ids ids, double x1, double y1, double x2, double y2,
        {double height = 2.7, double thickness = 0.15}) =>
    Wall(
      id: ids.next('w'),
      start: Point(x1, y1),
      end: Point(x2, y2),
      height: height,
      thickness: thickness,
    );

/// Прямоугольник стен (x, y — левый верхний угол в плане, w×d).
List<Wall> _rect(_Ids ids, double x, double y, double w, double d,
    {double height = 2.7, double thickness = 0.15}) =>
    [
      _wall(ids, x, y, x + w, y, height: height, thickness: thickness),
      _wall(ids, x + w, y, x + w, y + d, height: height, thickness: thickness),
      _wall(ids, x + w, y + d, x, y + d, height: height, thickness: thickness),
      _wall(ids, x, y + d, x, y, height: height, thickness: thickness),
    ];

Opening _opening(_Ids ids, Wall wall, OpeningType type, double position,
        double width,
        {double height = 2.0, double sill = 0.0}) =>
    Opening(
      id: ids.next('o'),
      wallId: wall.id,
      position: position,
      width: width,
      height: height,
      sillHeight: sill,
      type: type,
    );

Furniture _furn(_Ids ids, String name, double x, double y, double w, double d,
        double h,
        {double rotation = 0}) =>
    Furniture(
      id: ids.next('f'),
      type: 'furniture',
      name: name,
      position: Point(x, y),
      size: Dimensions(w, d),
      objectHeight: h,
      rotation: rotation,
    );

Stand _stand(_Ids ids, String type, double x, double y, double height) =>
    Stand(
      id: ids.next('s'),
      type: type,
      position: Point(x, y),
      currentHeight: height,
      maxHeight: height + 1.5,
      minHeight: 0.8,
      footprint: const Dimensions(1.0, 1.0),
    );

LocationTemplate _khrushchevka() {
  final ids = _Ids('tpl-khrushchevka');
  final walls = _rect(ids, 0, 0, 6, 4.5);
  final partition = _wall(ids, 3.6, 0, 3.6, 3.0);
  walls.add(partition);
  final openings = [
    _opening(ids, partition, OpeningType.door, 1.2, 0.9, height: 2.1),
    _opening(ids, walls[0], OpeningType.window, 1.5, 1.4,
        height: 1.4, sill: 0.9),
    _opening(ids, walls[0], OpeningType.window, 4.4, 1.2,
        height: 1.4, sill: 0.9),
    _opening(ids, walls[2], OpeningType.door, 0.8, 0.9, height: 2.1),
  ];
  final furniture = [
    _furn(ids, 'Диван', 1.8, 3.8, 2.0, 0.9, 0.8),
    _furn(ids, 'Стол', 1.7, 1.6, 1.4, 0.8, 0.75),
    _furn(ids, 'Стул', 1.3, 2.3, 0.45, 0.45, 0.9),
    _furn(ids, 'Стул', 2.1, 2.3, 0.45, 0.45, 0.9),
    _furn(ids, 'Шкаф', 0.4, 0.4, 1.8, 0.6, 2.0),
    _furn(ids, 'Кровать', 4.8, 1.4, 2.0, 1.4, 0.55),
    _furn(ids, 'Тумба', 4.2, 0.4, 0.8, 0.5, 0.6),
  ];
  return LocationTemplate(
    id: 'khrushchevka',
    name: 'Квартира (хрущёвка)',
    description: 'Две комнаты 6×4.5 м, дверь, два окна на фасаде.',
    locationType: 'interior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _entrance() {
  final ids = _Ids('tpl-entrance');
  final walls = _rect(ids, 0, 0, 4, 3);
  final openings = [
    _opening(ids, walls[2], OpeningType.door, 2.0, 1.1, height: 2.1),
    _opening(ids, walls[0], OpeningType.window, 2.0, 1.2,
        height: 1.3, sill: 1.0),
  ];
  final furniture = [
    _furn(ids, 'Почтовые ящики', 0.5, 0.4, 1.4, 0.3, 1.3),
    _furn(ids, 'Блок (ящики)', 3.5, 2.6, 0.8, 0.6, 0.8),
    _furn(ids, 'Стул', 1.2, 2.4, 0.45, 0.45, 0.9),
  ];
  return LocationTemplate(
    id: 'entrance',
    name: 'Подъезд',
    description: 'Лестничная клетка 4×3 м с входной дверью и окном.',
    locationType: 'interior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _office() {
  final ids = _Ids('tpl-office');
  final walls = _rect(ids, 0, 0, 10, 6);
  final openings = [
    for (final x in [1.8, 4.8, 7.8])
      _opening(ids, walls[0], OpeningType.window, x, 2.0,
          height: 1.6, sill: 0.8),
    _opening(ids, walls[2], OpeningType.door, 3.0, 1.0, height: 2.1),
  ];
  final furniture = <Furniture>[
    for (final dx in [1.5, 4.0, 6.5])
      for (final dy in [1.5, 3.2, 4.9]) ...[
        _furn(ids, 'Стол', dx, dy, 1.6, 0.8, 0.75),
        _furn(ids, 'Стул', dx + 0.5, dy + 0.95, 0.45, 0.45, 0.9),
      ],
    _furn(ids, 'Перегородка', 3.2, 2.4, 0.15, 2.4, 1.5, rotation: 90),
    _furn(ids, 'Шкаф', 9.3, 0.5, 0.6, 2.4, 2.0),
  ];
  return LocationTemplate(
    id: 'office',
    name: 'Офис',
    description: 'Открытое пространство 10×6 м: ряды столов, перегородка.',
    locationType: 'interior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _cafe() {
  final ids = _Ids('tpl-cafe');
  final walls = _rect(ids, 0, 0, 8, 5);
  final openings = [
    for (final x in [1.5, 4.0, 6.5])
      _opening(ids, walls[0], OpeningType.window, x, 1.8,
          height: 1.8, sill: 0.6),
    _opening(ids, walls[2], OpeningType.door, 2.0, 1.2, height: 2.1),
  ];
  final furniture = <Furniture>[
    for (final dx in [1.2, 3.4, 5.6])
      for (final dy in [1.6, 3.4]) ...[
        _furn(ids, 'Стол', dx, dy, 0.9, 0.9, 0.75),
        _furn(ids, 'Стул', dx - 0.7, dy, 0.45, 0.45, 0.9, rotation: 90),
        _furn(ids, 'Стул', dx + 1.3, dy, 0.45, 0.45, 0.9, rotation: 270),
      ],
    _furn(ids, 'Стойка бара', 7.2, 2.0, 0.7, 3.0, 1.1),
  ];
  return LocationTemplate(
    id: 'cafe',
    name: 'Кафе',
    description: 'Зал 8×5 м: столики со стульями и стойка бара у стены.',
    locationType: 'interior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _villageYard() {
  final ids = _Ids('tpl-village-yard');
  final fence = _rect(ids, 0, 0, 12, 10, height: 1.2, thickness: 0.05);
  final house = _rect(ids, 1, 1, 5, 4, height: 3.0);
  final walls = [...fence, ...house];
  final openings = [
    _opening(ids, fence[2], OpeningType.door, 8.0, 2.4, height: 1.2),
    _opening(ids, house[2], OpeningType.door, 2.0, 1.0, height: 2.1),
    _opening(ids, house[2], OpeningType.window, 3.8, 1.2,
        height: 1.3, sill: 0.9),
  ];
  final furniture = [
    _furn(ids, 'Блок (дрова)', 10.8, 1.2, 1.0, 1.5, 1.0),
    _furn(ids, 'Стол садовый', 7.5, 5.0, 1.4, 0.8, 0.75),
    _furn(ids, 'Бочка', 0.6, 8.8, 0.6, 0.6, 0.9),
  ];
  return LocationTemplate(
    id: 'village-yard',
    name: 'Деревенский двор',
    description: 'Огороженный двор 12×10 м с домом и воротами.',
    locationType: 'exterior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _cityStreet() {
  final ids = _Ids('tpl-city-street');
  final west = _wall(ids, -4, -10, -4, 10, height: 9, thickness: 0.3);
  final east = _wall(ids, 4, -10, 4, 10, height: 9, thickness: 0.3);
  final cross1 = _wall(ids, -4, -10, 4, -10, height: 9, thickness: 0.3);
  final cross2 = _wall(ids, -4, 10, 4, 10, height: 9, thickness: 0.3);
  final walls = [west, east, cross1, cross2];
  final openings = <Opening>[
    for (final y in [-7.0, -3.0, 1.0, 5.0]) ...[
      _opening(ids, west, OpeningType.window, y + 10, 1.8,
          height: 2.0, sill: 1.2),
      _opening(ids, east, OpeningType.window, y + 10, 1.8,
          height: 2.0, sill: 1.2),
    ],
    _opening(ids, west, OpeningType.door, 8.0, 1.4, height: 2.4),
    _opening(ids, east, OpeningType.door, 12.0, 1.4, height: 2.4),
  ];
  final furniture = [
    _furn(ids, 'Киоск', -3.2, -1.0, 1.2, 2.4, 2.6),
    _furn(ids, 'Блок (припаркованное авто)', 2.8, 3.0, 1.8, 4.2, 1.5),
    _furn(ids, 'Скамейка', -3.3, 4.0, 0.5, 1.8, 0.45),
  ];
  return LocationTemplate(
    id: 'city-street',
    name: 'Центральная улица',
    description: 'Улица 8×20 м между фасадами домов с окнами и дверями.',
    locationType: 'exterior',
    walls: walls,
    openings: openings,
    furniture: furniture,
  );
}

LocationTemplate _studioPavilion() {
  final ids = _Ids('tpl-studio');
  final walls = _rect(ids, 0, 0, 12, 8, height: 5.5, thickness: 0.2);
  final openings = [
    _opening(ids, walls[2], OpeningType.door, 6.0, 3.5, height: 3.2),
    _opening(ids, walls[1], OpeningType.window, 4.0, 2.0,
        height: 1.5, sill: 2.5),
  ];
  final stands = [
    _stand(ids, 'combo', 3.0, 2.0, 4.5),
    _stand(ids, 'combo', 9.0, 2.0, 4.5),
    _stand(ids, 'combo', 3.0, 5.5, 4.5),
    _stand(ids, 'combo', 9.0, 5.5, 4.5),
    _stand(ids, 'c-stand', 5.5, 1.2, 3.0),
  ];
  final flags = [
    Flag(
      id: ids.next('fl'),
      position: const Point(6, 2.0),
      width: 5.5,
      height: 2.0,
      type: FlagType.silkDiff,
    ),
    Flag(
      id: ids.next('fl'),
      position: const Point(6, 5.5),
      width: 5.5,
      height: 2.0,
      type: FlagType.silkDiff,
    ),
  ];
  final furniture = [
    _furn(ids, 'Циклорама', 6.0, 0.6, 7.0, 0.4, 3.5),
  ];
  return LocationTemplate(
    id: 'studio-pavilion',
    name: 'Павильон студии',
    description:
        'Зал 12×8 м, высота 5.5 м; наверху стойки и шёлковые рамы под приборы '
        '(ферма и подвес настраиваются в «Сетапах»). Ворота в торце.',
    locationType: 'studio',
    walls: walls,
    openings: openings,
    furniture: furniture,
    stands: stands,
    flags: flags,
  );
}

/// Все встроенные шаблоны локаций (R7).
final List<LocationTemplate> locationTemplates = [
  _khrushchevka(),
  _entrance(),
  _office(),
  _cafe(),
  _villageYard(),
  _cityStreet(),
  _studioPavilion(),
];
