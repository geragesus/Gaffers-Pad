# AUDIT — Gaffer's Pad (Этап 1)

**Дата:** 2026-12-11 · **Код в ходе аудита не менялся** (кроме `.gitignore` на Этапе 0 и самого этого файла).
**Git:** `git init` на ветку `main`, первый коммит `53bbaaa` («chore: initial commit — snapshot before Stage 1 audit», 200 файлов). В `.gitignore` добавлены: `flutter/` (вендоренный SDK), `*.zip` (дистрибутив SDK на 1.8 ГБ), секреты (`.env*`, `*.pem`, `*.key`, `credentials*`, `*secret*`, `*token*.json`), `.flutter_reload_trigger`, `test_dxf_debug.dart`. Секретов в репозитории не найдено.

## Что реально запускалось

| Команда | Результат |
|---|---|
| `flutter doctor` | OK по Windows/VS2022/Chrome; единственная жалоба — Android toolchain (cmdline-tools, лицензии) — к Windows-разработке не относится |
| `flutter pub get` | OK. Предупреждения плагина `file_picker` 6.2.1 (нет inline-implementation для linux/macos/windows) — на Windows сборка проходит |
| `flutter pub outdated` | 34 зависимости можно обновить в пределах разрешения, 20 упираются в ограничения pubspec (см. §Зависимости) |
| `flutter analyze` (без аргументов) | **Непригоден**: анализатор уходит в вендоренный `flutter/` внутри корня проекта — тысячи ошибок в самом SDK (`flutter/packages/flutter/.../add_event.g.dart`). Причина: `analysis_options.yaml:28-30` исключает только `*.g.dart`/`*.freezed.dart`, а `flutter/` не исключён |
| `dart analyze lib test` | **0 errors**, 4 warnings, 593 info (из них 489 — `public_member_api_docs`). Exit code 2 |
| `flutter test` | **267 тестов, все прошли** (exit 0, ~5 c) |
| `flutter build windows` | **1-я попытка: FAIL** — сначала `PathExistsException` на stale symlink `windows/flutter/ephemeral/.plugin_symlinks/jni` (errno 183, краш-репорт `flutter_01.log`), после чистки — CMake-ошибка «CMakeCache.txt directory F:/… is different than e:/…» (кэш от сборки на диске E:). После `flutter clean` + `pub get` повторная сборка **OK за 83 c**: `build/windows/x64/runner/Release/gaffers_pad.exe` |

## Проблемы

Важность: **критично** — потеря данных / неверное редактирование сцены; **важно** — видимый баги/неверные результаты; **мелочь** — техдолг, не ломает работу. Объём: XS <1 ч, S 1–3 ч, M ~полдня, L 1–2 дня.

| # | Важность | Файл:строка | Проблема и воспроизведение | Предлагаемое исправление | Объём |
|---|---|---|---|---|---|
| C1 | **критично** | `lib/services/keyboard_shortcuts.dart:203-222` | **Multi-delete пропускает объекты.** Удаление идёт по сохранённым индексам в порядке выбора: выбраны стены 1 и 2 → `removeWallAt(1)`, старая 2 становится 1-й, `removeWallAt(2)` удаляет старую 3-ю. Воспроизведение: поставить 3+ стены одного типа, выделить две соседние (shift-клик), нажать Delete — удалится не та пара. Краша нет (`remove*At` проверяет границы, `lib/models/scene_state.dart:221` и аналоги), поэтому тихо | Группировать выбранное по типу, удалять по убыванию индекса (или по id одним проходом). Сначала падающий тест | S |
| C2 | **критично** | `lib/services/keyboard_shortcuts.dart:194-227` + потребители индекса | **Selection — (type, index) без проверки id.** `SelectedObject{id,type,index}` (`selection_controller.dart:19-27`), но ни один потребитель не проверяет `scene.list[index].id == sel.id` и не проверяет `index >= 0`: drag (`canvas_view.dart:500,510,520,529`), wheel-rotate (`:184,195,206`), inspector (`home_view.dart:1378-1399`). Воспроизведение: выбрать fixture №2, удалить fixture №1 из инспектора (тот не сбрасывает selection, см. C3) — инспектор и драги теперь правят чужой объект | При каждом использовании индекса валидировать id; при рассинхроне — сбрасывать/перемапывать selection. Среднесрочно: адресовать объекты по id | M |
| C3 | **критично** | `lib/views/properties/*_properties_panel.dart` (fixture `:353`, camera `:355`, actor `:126`, wall `:348`, opening `:194`, note `:152`) | **Удаление из инспектора не сбрасывает selection** (в отличие от Delete с клавиатуры, `keyboard_shortcuts.dart:226`). После удаления выбранный индекс указывает на следующий объект или висит вне списка (пустая панель) | `clearSelection()` после удаления в каждой панели (или централизованно в сервисе удаления) | XS |
| C4 | **критично** | `lib/services/project_serializer.dart:226-228,284-286`; `lib/views/home_view.dart:202-211`; `project_serializer.dart:51-52` | **Потеря данных при сохранении .gpd.** `save()` при любой ошибке возвращает `false` молча (`catch (_)`), а UI `_saveProject` результат игнорирует и **всегда** показывает «Project saved». Плюс запись — прямой `writeAsString` без temp+rename и без `flush:`: краш посреди записи обрежет проект. Воспроизведение: сохранить в недоступную папку / при занятом файле — UI скажет «saved», файл не запишется или будет битым | Пробрасывать ошибку в UI (не «Project saved», а текст исключения); атомарная запись temp+rename; `flush:true`. Формат .gpd не меняется | S |
| C5 | **критично** | `lib/services/undo_manager.dart:52-68,71-100` (весь файл) | **Undo не работает для большинства операций.** Запись в историю — только ручные вызовы `recordAction` (~27 мест), слушателя на `sceneControllerProvider` нет. Не записываются: drag-move на холсте (`canvas_view.dart:495-542`), DXF-импорт (`home_view.dart:387-393`), все этажи (`floor_selector_panel.dart:41,52,151,192,262`), правки в панелях wall/opening/note/background и слайдеры fixture/camera/actor, wheel-rotate (`canvas_view.dart:188-214`), воспроизведение анимации (`animation_engine.dart:133` — пишет сцену на каждом тике!). Следствия: (а) перетаскивание нельзя отменить; (б) нередактируемые правки не чистят redo → Ctrl+Y затирает свежую работу старым снимком | Минимально: записывать перед drag-start (не на move), DXF, этажами, панелями. Правильно: подписка на изменения сцены с дедупликацией (см. C6) — но это ближе к рефакторингу, согласовать | M–L |
| C6 | **важно** | `lib/views/canvas/canvas_view.dart:604-608`; `lib/services/tools/wall_tool.dart:43,70,88`; `sketch_tool.dart:64,85,100,125` | **Undo flooding**: инструмент записи в `updateScene` зовёт `recordAction` на **каждое pointer-move** при рисовании стены/скетча — один жест съедает почти весь лимит 50 шагов, в историю попадают preview-состояния (`__preview__`). NoteTool записывает дважды (`canvas_view.dart:241` + `:606`) | Записывать один раз на жест (pointer-down), а не на move; убрать дубль NoteTool | S |
| C7 | **важно** | `lib/services/undo_manager.dart:83,99`; `project_serializer.dart:240,301`; `shot_controller.dart:185` | **Undo хранит только SceneState.** Selection, анимация, расписание, структура шотов не снапшотятся. Открытие/создание проекта пишет снимок старой сцены в undo (`project_serializer.dart:240,301`), но заменяет и структуру/версии/анимацию — Ctrl+Z воскрешает старую сцену поверх нового пустого проекта. `UndoManager.clear()` существует (`:103-105`), но **никем не вызывается** | При load/newProject вызывать `clear()` (или не записывать); при undo/redo сбрасывать selection; как минимум документировать ограничение | S |
| C8 | **важно** | `lib/services/stand_service.dart:55` + `lib/models/scene_objects/fixture.dart:90,92` | **Отвязка прибора от стойки — no-op.** `detachFixture` делает `copyWith(standId: null)`, но `Fixture.copyWith` использует `standId ?? this.standId` (и так же `gelId`, `pan`, `headTilt`, `zoomAngle`) — null никогда не применяется. Прибор остаётся привязан, хотя undo-шаг записан. Та же болезнь, вероятно, во всех моделях: `copyWith` не умеет очищать nullable-поля (исключения: `clearFloorId`, `clearBackgroundImage`, `clearActiveFloorId`, `clearLens` в camera) | Добавить `clearStandId/clearGelId/…` флаги по образцу существующих; тест на detach | S |
| C9 | **важно** | `lib/services/stand_service.dart:21,25` (аналогично `:50,53`, `:64,67`); `dmx_service.dart:45` | **Фантомные undo-шаги**: `recordAction` вызывается **до** валидации — при несуществующем id метод выходит, но шаг в истории создан и redo уже очищен (`undo_manager.dart:64-67`). `autoAddress` записывает шаг даже при нуле приборов | Валидация до `recordAction` | XS |
| C10 | **важно** | `lib/models/scene_state.dart:521-537`; все scene_objects (`fixture.dart:144` и аналоги); панели: `wall_properties_panel.dart:70`, `opening_properties_panel.dart:49`, `note_properties_panel.dart:38`, `actor_properties_panel.dart:46`, `camera_properties_panel.dart:60`, `fixture_properties_panel.dart:97` | **Equality сломана в обе стороны.** (а) `SceneState.==` сравнивает списки по identity (`walls == other.walls` — в Dart это проверка одного объекта) и не включает поля фона (`backgroundImageScale/Offset*/Opacity`, `:54-63`) ни в `==`, ни в `hashCode`. Гард `if (newScene != scene)` в `canvas_view.dart:605-607` фактически проверяет «тот ли это экземпляр списка», а не равенство значений. (б) Объекты сцены сравниваются **только по id**, поэтому `copyWith`-отредактированный объект равен старому, и все шесть инспекторов не обновляют свои контроллеры после внешних правок (undo, анимация, drag) — в панелях остаются протухшие значения | (а) списки через `listEquals` + включить поля фона; (б) полная value-equality или явное сравнение по версии/хэшу в панелях. Осторожно: полная equality может изменить поведение дедупликации в selection — нужен тест-сьют | M |
| C11 | **важно** | `lib/services/selection_controller.dart` (нет remap-API); `project_serializer.dart:240-243`; `undo_manager.dart:83,99`; `shot_controller.dart:188`; `version_manager.dart:101` | **Selection не сбрасывается и не перемапывается** при load проекта, undo/redo, смене шота, restore версии. Итог в паре с C2: инспектор показывает чужой объект, подсветка на холсте (по id) исчезает, а drag правит не тот объект | Сбрасывать selection во всех точках смены сцены (load/new/undo/redo/switch/restore) | S |
| C12 | **важно** | `lib/services/dxf_importer.dart:103-118,228-243` | **DXF POLYLINE импортируется битой**: на каждом code-0 текущий entity флашится и `vertices.clear()`, а в `_flushEntity` нет ветки `VERTEX` — вершины POLYLINE выбрасываются до SEQEND. Поддерживаются только LINE/LWPOLYLINE (+POLYLINE формально). Нет ARC/CIRCLE/SPLINE/INSERT/BLOCK, бинарного DXF и `$INSUNITS` (единицы — из текста диалога). Битые пары group-code тихо пропускаются (`:64-68`), непарсируемые координаты роняют сегмент молча (`:163-187`). Высота/толщина стен захардкожены 2.7/0.1 м (`dxf_wall_converter.dart:68-69`) | Починить VERTEX-накопление; остальное — известное ограничение, задокументировать в UI-диалоге | S |
| C13 | **важно** | `lib/services/excel_exporter.dart:79-82,117-120,174-177`; `shot_list_exporter.dart:78-81`; `rental_cost_panel.dart:151-171` | **Экспорт Excel может молча не записать файл**: если `excel.save()` вернул null, экспорта нет и ошибки нет, а вызывающий код показывает «экспортировано». Аналогичный паттерн в `plan_exporter.dart`: ранние `return` при `boundary == null`/`byteData == null` (`:28-33,48,92,96`), tiled print возвращает пустой `Uint8List(0)` (`:248`) — пользователь не видит ничего | Возвращать результат/бросать исключение; показывать ошибку в UI вместо тишины | S |
| C14 | **важно** | `lib/services/project_serializer.dart:124-129` | **Версионирование .gpd отсутствует**: версия пишется (`'1.1'`, `:19,43`), но при загрузке проверяется только наличие, не значение; миграций нет (`migrat` — 0 совпадений в `lib/`). Любое изменение формата в будущем молча сломает старые файлы. Сейчас формат не трогаем — это риск на будущее | При первом изменении формата: сравнение версии + путь миграции, старые файлы обязаны открываться | S (когда дойдёт) |
| C15 | **важно** | `lib/services/project_serializer.dart:255-257,266-268,277-279,290-295` | При загрузке битые секции (schedule/bundles/versions/structure) **игнорируются молча**, `load` возвращает успех — пользователь теряет часть проекта, не зная об этом. Главная сцена при этом может загрузиться успешно | Хотя бы `dev.log` + статус в UI («загружено частично») | S |
| C16 | **важно** | `lib/services/ies_parser.dart:378-380,358-360,404,416,432,437,492,507` | **IES-парсер подменяет данные**: непарсируемые числа тихо выпадают из матрицы (сдвиг значений); TILT=INCLUDE обрабатывается эвристикой с подстановкой 0; «распаршенные» люмены при отсутствии — `1000.0`, угол пучка — `45.0`, CCT — `3200`, CRI — `95.0`. Берётся только первый горизонтальный профиль — асимметричные приборы неточны | Честно помечать дефолты (или не подставлять); битые токены — в ошибку/лог, не в матрицу | S |
| C17 | **важно** | `lib/services/cloud_sync/cloud_sync_manager.dart:41`; `stub_cloud_sync_manager.dart:1-15,38-77`; `cloud_sync_provider.dart:154-157,213-215` | **Cloud sync — фейковый бэкенд**: фабрика безусловно возвращает `StubCloudSyncManager`, состояние целиком in-memory, `signIn` фабрикует `stub-user-<uuid>`. Реальной сети/персистенции нет, после рестарта всё теряется. UI при этом показывает статус синхронизации как настоящий. `signOut` и `flushOfflineQueue` в провайдере без try/catch; `setOffline()` из UI никогда не вызывается — offline-очередь недостижима. По ограничению задачи — не доделываем, только фиксируем | Решение за пользователем: либо честная пометка «демо/локальная заглушка» в UI, либо настоящая интеграция отдельным этапом | S (пометка) / L (реализация) |
| C18 | **важно** | `lib/services/animation_engine.dart:44,49-52,133,282-284`; `shot_controller.dart:130,206-209`; `project_serializer.dart:209-218,243-247` | **Несколько источников правды**: кэш анимации в `AnimationEngine` дублирует `sceneAnimationProvider`; `Shot.sceneState` — полный снимок сцены внутри `shotControllerProvider`, синхронизация только при переключении шота (`_saveCurrentShot`). Живые правки не видны шоту до переключения, а при загрузке сцена и структура восстанавливаются раздельно — текущий шот может разойтись с живой сценой | Документировать; выровнять при ближайшем касании shot-логики (не рефакторить в этом этапе) | M |
| C19 | **важно** | `lib/models/scene_state.dart:21-89,465-498` и др. модели | **Списки моделей публичны и не обёрнуты**: конструктор хранит переданные списки как есть, `visibleWalls()` при `activeFloorId == null` возвращает сам хранимый список. Прямых мутаций через эти списки в коде сегодня нет (grep по `scene.walls.add` и т.п. пуст), но алиасинг реален: `location_service.dart:69-71,89-91,106-110` и `shot_controller.dart:130` передают те же списки между владельцами; undo-снимки делят списки с живой сценой. Любая будущая in-place мутация тихо перепишет историю и чужие объекты | `List.unmodifiable` при создании копий в точках передачи (location/shot/undo), не обязательно везде сразу | M |
| C20 | **мелочь** | `lib/services/google_calendar_service.dart:45-49,74,81-84` | **Google Calendar — чистая заглушка**: `syncSchedule`/`isAvailable` всегда `false`, вызывающих мест вне файла нет (grep — только определение провайдера), зависимостей `googleapis` в pubspec нет. Работает только экспорт `.ics` (`calendar_exporter.dart`). По ограничению — не реализуем | Оставить как есть; убрать из документации обещание прямой синхронизации | XS |
| C21 | **мелочь** | `analysis_options.yaml:27-30` | `flutter analyze` непригоден из-за вендоренного `flutter/` в корне (см. «Что запускалось»). Лечится добавлением `flutter/**` в `analyzer.exclude` | Добавить exclude | XS |
| C22 | **мелочь** | `lib/services/report_generator.dart:131-133` (+ вызывающих нет); `lib/models/schedule/production_schedule.dart` против `lib/services/production_schedule.dart:95` | Мёртвый код: `report_generator` не имеет вызывающих (PDF/CSV-световая ведомость ниоткуда не экспортируется); две разные модели `ProductionSchedule`/`ShootingDay` (модельная нигде не импортируется) — гарантированная путаница | Удалить или подключить report_generator к меню (решение пользователя) | S |
| C23 | **мелочь** | `pubspec.yaml:9-36,38-49` | Неиспользуемые зависимости (см. §Зависимости): `riverpod_annotation`, `json_annotation`, `vector_math` в рантайме; `build_runner`, `riverpod_generator`, `json_serializable`, `mockito` в dev. 0 импортов, 0 аннотаций `@JsonSerializable`/`@riverpod`, 0 `.g.dart` | Удалить из pubspec (отдельным коммитом, после подтверждения) | XS |
| C24 | **мелочь** | `lib/views/canvas/canvas_painter.dart:461`; `test/property/*.dart` (3 unused imports); deprecated API (`report_generator.dart:68 Table.fromTextArray`, `DropdownButtonFormField.value` в `camera_properties_panel.dart:281,385`, `timeline_widget.dart:1471,1491,1581`) | 4 warnings + 6 deprecated-member-use info. На текущую сборку не влияет; `Table.fromTextArray` и `value` устареют в будущих Flutter | По ходу следующих правок | XS |
| C25 | **мелочь** | `lib/services/calendar_exporter.dart:162-167`; корень проекта | ICS: line folding считает символы, а не UTF-8 байты — кириллические строки могут превысить лимит 75 октетов RFC5545 (комментарий в коде это признаёт). В корне лежит `test_dxf_debug.dart` — отладочный main с одной захардкоженной линией, не тест (теперь в .gitignore) | Считать байты при folding; debug-файл удалить | XS |
| C26 | **мелочь** | окружение | Первая сборка после переноса проекта падает на stale-кэше (симлинки + CMakeCache от диска E:) — лечится `flutter clean`. Не баг кода, но любой новый разработчик споткнётся | Заметка в SETUP.md: «при смене диска/пути — flutter clean» | XS |

## Зависимости (pub outdated, ничего не обновлялось)

Прямые — всё разрешено в текущих ограничениях, но отстаёт от latest заметно: `file_picker 6.2.1` (latest 13.6.1; resolvable тоже 13.6.1 — major, может ломать API), `flutter_riverpod/riverpod_annotation 2.6.1` (latest 3.5.0 — major!), `json_annotation 4.9.0` (4.12.0), `pdf 3.12.0` (3.13.1), `printing 5.14.3` (5.15.1), `uuid 4.5.3` (4.7.0), `vector_math 2.2.0` (2.4.4). Dev: `flutter_lints 3.0.2` (6.0.0), `mockito 5.4.6` (5.9.0), `build_runner 2.5.4` (2.17.1), `riverpod_generator` (4.0.10). Транзитивно discontinued: `build_resolvers`, `build_runner_core`. Конфликтов, блокирующих сборку, нет. **Вывод:** major-апгрейды riverpod/file_picker — отдельная задача с тестами, в Этапе 2 не трогаем без отдельного подтверждения.

## Внешние интеграции и IO — итоговая картина

| Интеграция | Статус | Комментарий |
|---|---|---|
| Google Calendar | ❌ заглушка, не вызывается | C20. Работает только .ics-экспорт |
| Cloud sync | ⚠️ фейковый бэкенд, UI настоящий | C17 |
| HTTP/сеть вообще | ❌ отсутствует в `lib/` | Нет `http`/`Socket`/`WebSocket`; единственный сабпроцесс — ffmpeg |
| DXF-импорт | ⚠️ частично | C12 (POLYLINE сломан) |
| IES-импорт | ⚠️ частично | C16 (подстановки дефолтов) |
| .gpd open/save | ⚠️ работает, хрупко | C4, C14, C15 |
| Экспорты PDF/печать | ✅ в целом | C13 (тихие no-op при ошибках рендера) |
| Экспорты Excel/CSV/XML | ✅ генерация реальная | C13 (Excel null-save), DMX — честные CSV/grandMA2/grandMA3 XML, но число каналов захардкожено в 1 (`dmx_patch_exporter.dart:84-86`) |
| Экспорт .ics | ✅ реальный RFC5545 | C25 (folding по символам) |
| Экспорт анимации MP4 | ✅ реальный, через внешний ffmpeg | Ошибки честно возвращаются в диалог; если ffmpeg не найден — сообщение есть. Доступность ffmpeg на целевой машине не проверялась |
| Световая ведомость (report_generator) | ⚠️ код есть, не подключён | C22 |

## Что проверить не удалось / требует ручной проверки

- **GUI не запускался.** `flutter run -d windows` не выполнялся — поведение приложения (drag-and-drop из библиотеки fixtures, онбординг, split view, timeline, все панели свойств, диалоги экспорта) проверено только по коду. Первый ручной прогон стоит сделать до Этапа 2.
- **Реальные файлы не подставлялись:** открытие/сохранение настоящего `.gpd` (включая `docs/examples/basic-interior-scene.gpd`), DXF-файл из CAD, IES-файл от прибора, generated Excel/PDF/XLSX — открываются ли в целевых программах, не проверялось.
- **Печать** (физический принтер + tiled print) и **ffmpeg-доступность** на машине — не проверялись. Экспорт MP4 целиком не гонялся.
- **Производительность** на больших сценах (сотни объектов; в constants целевой лимит — 100 объектов при 30 FPS) — не измерялась.
- `flutter analyze` по всему проекту в исходной конфигурации непригоден (C21) — цифры выше по `dart analyze lib test`; чужие 597 issue включают 489 чисто документационных `info`.
- Воспроизведения C1/C2/C5 в аудитe — по коду (пути чтения проверены вручную), не кликами в запущенном приложении; на Этапе 2 каждое начну с падающего теста.

## Рекомендуемый порядок Этапа 2 (после подтверждения)

1. C1 multi-delete тест → фикс (XS/S) → коммит
2. C3 сброс selection в панелях + C11 сброс при смене сцены (XS/S)
3. C2 проверка id при использовании индекса (S)
4. C8 `clear*` в copyWith + detach (S)
5. C9 валидация до recordAction (XS)
6. C4 честные ошибки сохранения + atomic write (S)
7. C6 undo на жест, а не на move (S)
8. C5/C7 минимальный набор recordAction (drag/DXF/этажи/панели) + clear истории при load/new (M)
9. Остальное — по приоритету таблицы.

---
**Остановлено на Этапе 1. Код не изменён, жду подтверждения перед Этапом 2.**

---

## Перепроверка 2026-12-14 (Фаза 1 плана работ, п. 1.5)

Метод: сверка каждого пункта с текущим кодом ветки `windows-work` и прогонами
(`flutter test` 501/501, analyze 0 errors / 0 warnings). «Не перепроверялось» —
честно не смотрелось в этом проходе, а не «закрыто».

| # | Статус | Доказательство / остаток |
|---|---|---|
| C1 | закрыто | Индексы разрешаются по id до удалений, удаление по убыванию (`selection_controller.dart:195-221`), комментарий ссылается на C1 |
| C2 | закрыто | `resolveSelectionIndex` / `_indexOfId` по каждому типу (`selection_controller.dart:145-168`) |
| C3 | закрыто | Тест `wall panel delete clears selection`; сброс при удалении в панелях (HANDOFF) |
| C4 | закрыто | Атомарная запись temp+rename+flush, ошибки пробрасываются (`project_serializer.dart:61-85`) |
| C5–C7 | закрыто | Общая undo-история, одна запись на жест, `clear()` при load/new (`project_serializer.dart:337,403`); тесты unified/floor/panel/animation undo — 44 теста зелёные |
| C8 | закрыто | `clearStandId/clearGelId` (`fixture.dart:86-103`), detach работает (`stand_service.dart:55`) |
| C9 | **открыто** | `recordAction` по-прежнему до валидации: `stand_service.dart:21,50,64` — фантомные шаги undo при несуществующих id. Фикс XS, разделён с 1.5-таблицей по правилу «доработки по решению» |
| C10 | частично | (а) `SceneState ==` — `listEquals` + поля фона (`scene_state.dart:712-738`); (б) равенство объектов сцены по-прежнему только по id (`fixture.dart:158`) |
| C11 | закрыто | Сброс истории + разрешение selection по id при смене сцены; тест «loadFromJson очищает общую историю» |
| C12 | закрыто | POLYLINE/VERTEX накапливаются до SEQEND (`dxf_importer.dart:145-190`), тест `dxf_polyline_test.dart`. ARC/CIRCLE/INSERT по-прежнему нет |
| C13 | частично | Excel: null-save теперь `throw StateError` (`excel_exporter.dart:13-14`). Тихие ранние return в `plan_exporter.dart` в этом проходе не перепроверялись |
| C14 | закрыто | Версионирование v1.1→v2.0 с миграцией, .bak, тестами (`project_migration_test.dart`, фаза 1 п. 1.2) |
| C15 | частично | Типы битых секций теперь дают `ProjectLoadException` (фикс фазы 1.3, fuzz 300 мутаций). Отсутствие целых опциональных секций по-прежнему грузится молча |
| C16 | частично | Дефолты IES (1000 лм / 45° / 3200 K) остались (`ies_parser.dart:421,437,455,520`), но теперь с `_warnOnce`-предупреждениями; тест `ies_warnings_test.dart` |
| C17 | открыто (решение) | Cloud sync — stub; UI честно помечает («используется локальная заглушка», `cloud_sync_status_widget.dart:458`) |
| C18, C19 | не перепроверялось | Несколько источников правды анимации/шотов; алиасинг списков моделей |
| C20 | открыто (решение) | Google Calendar — заглушка, работает только экспорт .ics |
| C21 | не перепроверялось | Исключение `flutter/` в analyzer — правка лежит в незакоммиченном дереве Android-агента |
| C22–C26 | не перепроверялось | Мёртвый `report_generator`, неиспользуемые зависимости, deprecated API, ICS folding по байтам, stale-кэш |

Новое важное из фазы 1: гонка тестов на `docs/examples/kitchen-example.gpd`
(перегенерируется параллельно с прогонами) — фикстуры заморожены в `test/fixtures/`.
