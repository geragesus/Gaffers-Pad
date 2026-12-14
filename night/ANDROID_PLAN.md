# ANDROID_PLAN.md — план порта на Android (2026-12-14)

## Обзор рисков (из STATE.md)
| Риск | Описание | Сложность | Приоритет |
|------|----------|-----------|-----------|
| WebView | `webview_flutter_windows` → `webview_flutter` | Средняя | P0 |
| 3D жесты | OrbitControls (mouse) → touch (pinch/pan/rotate) | Высокая | P0 |
| Hover/Tooltip | MouseRegion, onHover, Tooltip → long-press/tap | Средняя | P1 |
| Right-click | onSecondaryTap → long-press context menu | Низкая | P1 |
| Клавиатура | F-keys, shortcuts → toolbar / gestures | Высокая | P1 |
| Пути | Windows `\` в view3d_server → cross-platform | Низкая | P0 |
| Safe area | Notch, system bars, keyboard | Средняя | P1 |
| 3D perf | WebView + three.js на Android | Высокая | P0 |
| Гизмо | TransformControls drag → touch | Средняя | P1 |

---

## Этап 1: Базовая совместимость (P0) — недели 1-2

### 1.1 WebView плагин
```yaml
# pubspec.yaml
dependencies:
  webview_flutter: ^4.4.0  # вместо webview_flutter_windows
  # webview_flutter_windows: ^1.3.2  # убрать или оставить через platform interface
```
- Создать platform-aware wrapper: `lib/views/view3d/webview_factory.dart`
- Windows: `webview_flutter_windows.WebviewController`
- Android/iOS: `webview_flutter.WebViewController`
- Общий интерфейс: `loadUrl`, `webMessage`, `initialize`, `setPopupWindowPolicy`

### 1.2 view3d_server.dart — кроссплатформенные пути
```dart
// Заменить ручные \\ на path.join
final dir = Directory(path.join(Directory.systemTemp.path, 'gafferspad_web3d'));
final file = File(path.join(dir.path, rel));
// HttpServer.bind работает на Android (loopback)
```

### 1.3 assets/web3d/index.html — TouchControls
- Заменить `OrbitControls` на кастомный touch-контроллер
- Жесты:
  - 1 палец: orbit (вращение камеры)
  - 2 пальца: pinch zoom + pan
  - 3 пальца: pan (или long-press + drag)
- Добавить кнопки UI для режимов: Orbit / Fly / Camera View
- TransformControls gizmo: touch-drag (уже работает через pointer events, проверить)

### 1.3 AndroidManifest.xml / build.gradle
- `android:hardwareAccelerated="true"` (уже в Flutter)
- `android:usesCleartextTraffic="true"` для локального HTTP сервера
- `android:configChanges="orientation|screenSize|keyboardHidden"` (Flutter управляет)
- Разрешения: INTERNET (для WebView локального сервера)

---

## Этап 2: UI адаптация под тач (P1) — недели 2-3

### 2.1 Замена hover/right-click
| Desktop | Android |
|---------|---------|
| `MouseRegion(onHover)` | `GestureDetector(onLongPress)` / `onTap` для показа тултипа |
| `Tooltip` | `Tooltip` (работает на long-press) + кастомные оверлеи |
| `onSecondaryTap` | `onLongPress` → `showModalBottomSheet` / `AlertDialog` |
| `MouseRegion(cursor)` | Убрать (курсора нет) |

**Файлы к изменению:**
- `lib/views/canvas/canvas_view.dart` — `onHover` для курсора мира → `onPanUpdate` при drag
- `lib/views/widgets/mise_timeline.dart` — `MouseRegion` на resize handle → `GestureDetector` + `onPanUpdate`
- `lib/views/widgets/resize_handle.dart` — hover визуал → всегда виден или при drag
- `lib/views/home_view.dart` — `onSecondaryTap` → `onLongPress`
- `lib/views/panels/floor_selector_panel.dart` — `onLongPress` уже есть, оставить

### 2.2 Виртуальный toolbar для инструментов
**Проблема:** Горячие клавиши (W/O/A/C/F/M/S, Delete, Ctrl+Z/Y, +/-/0) не работают без клавиатуры.

**Решение:** Нижняя/боковая панель с иконками инструментов (Material 3 `NavigationBar` или `SegmentedButton`):
- Select / Wall / Opening / Fixture / Actor / Camera / Path tools
- Undo / Redo / Delete / Duplicate
- Zoom In / Out / Fit / Pan mode
- Play/Pause таймлайн
- View mode: Plan / 3D / Both (F4)

**Расположение:**
- Телефон: BottomNavigationBar (5 табов) + FloatingActionButton для "More"
- Планшет: Side NavigationRail или BottomAppBar

### 2.3 SafeArea и ориентации
- Обёртка `SafeArea` вокруг `HomeView` body
- `MediaQuery.of(context).orientation` для адаптивной раскладки панелей
- `resizeToAvoidBottomInset: true` в `Scaffold` (по умолчанию)
- Панель свойств справа: на телефоне — BottomSheet / Drawer

### 2.4 Тач-жесты на таймлайне и плане
- Таймлайн (`mise_timeline.dart`): pinch-to-zoom (zoomPxPerSec), two-finger pan
- План (`canvas_view.dart`): two-finger pan/zoom, one-finger drag объекта
- Таймлайн: long-press на блоке → контекстное меню (дублировать, удалить, свойства)

---

## Этап 3: 3D на Android (P0) — недели 3-4

### 3.1 TouchControls в three.js (assets/web3d/index.html)
```javascript
// Замена OrbitControls на кастомный
function setupTouchControls() {
  let touches = [];
  renderer.domElement.addEventListener('touchstart', e => {
    touches = Array.from(e.touches);
    // запомнить стартовые позиции
  });
  renderer.domElement.addEventListener('touchmove', e => {
    e.preventDefault();
    const newTouches = Array.from(e.touches);
    if (newTouches.length === 1 && touches.length === 1) {
      // orbit: delta X/Y → rotate camera
    } else if (newTouches.length === 2) {
      // pinch: расстояние между пальцами → zoom
      // центр двух пальцев → pan
    }
    touches = newTouches;
  });
}
```

### 3.2 UI кнопки управления 3D
- Добавить в HUD (`#hud`) кнопки: Orbit / Fly / Camera / Reset View
- Кнопки большие (min 48dp), touch-friendly
- Fly режим: виртуальный джойстик (левый — движение, правый — осмотр)

### 3.3 Производительность и память
- `renderer.setPixelRatio(Math.min(devicePixelRatio, 2))` — ограничить DPR
- `renderer.shadowMap.autoUpdate = false` — уже есть
- Мониторинг FPS/памяти через `postMessage` → Dart
- Fallback: если WebView падает / FPS < 15 → показать 2D-план с уведомлением

### 3.4 Загрузка GLB моделей
- `GLTFLoader` работает в WebView Android
- Проверить `meshopt_decoder` (WASM) — может быть медленно на старых устройствах
- Опционально: предупредить `.glb` без DRACO/meshopt для Android

---

## Этап 4: Сборка, тесты, релиз (P1) — недели 4-5

### 4.1 Debug APK
```bash
flutter build apk --debug
adb install build/app/outputs/flutter-apk/app-debug.apk
```

### 4.2 Release APK (подпись)
```bash
# keystore.properties (НЕ в git)
storePassword=...
keyPassword=...
keyAlias=...
storeFile=../keystore.jks

flutter build apk --release --obfuscate --split-debug-info=build/debug_info
```

### 4.3 Тесты на эмуляторах
**AVD конфигурации:**
- Phone: Pixel 7 Pro, API 34, 1440p, 8GB RAM
- Tablet: Pixel Tablet, API 34, 2560x1600, 8GB RAM
- Low-end: Pixel 4a, API 30, 1080p, 4GB RAM (стресс-тест)

**Integration tests (`integration_test/`):**
- Запуск приложения, открытие проекта, вкладки
- Тач-жесты: pinch zoom таймлайн, drag на плане
- 3D: orbit, fly, gizmo, загрузка сцены
- Поворот экрана (portrait ↔ landscape)
- Сворачивание/восстановление приложения
- Low memory: `adb shell am kill-all` → restore state
- Старые .gpd файлы (v1, v2) — загрузка/миграция

### 4.4 Golden tests
- Каждый экран на 3 DPI: ldpi, mdpi, hdpi, xhdpi, xxhdpi, xxxhdpi
- Обе ориентации
- Сравнение с эталонными PNG (tolerance 2-3 пикселя)

### 4.5 Fuzz/Property тесты (цель 10 000 прогонов)
- JSON мутации .gpd → fromJson не падает
- Случайные тач-события → нет крашей
- Быстрые повторные нажатия (debounce)
- Большие проекты (1000+ объектов) — FPS, память

---

## Этап 5: Долги R8 (параллельно) — неделя 2+

- [ ] Применить ключи света в 3D проигрывании (`lightPowerAt` в JS)
- [ ] Ферма: балка, стыковка, клампы (где есть GLB модели)
- [ ] Живые проверки: сетап из панели, точка маршрута, ключ на ползунок
- [ ] Документировать в REPORT.md

---

## Риски и митигации

| Риск | Вероятность | Влияние | Митигация |
|------|-------------|---------|-----------|
| WebView three.js падает на слабых устройствах | Высокая | Критическое | Fallback к 2D-плану, отключение теней/постпроцесса |
| TouchControls неинтуитивны | Средняя | Высокое | Добавить туториал / хинты в HUD, тестировать с пользователями |
| Виртуальный toolbar занимает экран | Высокая | Среднее | Скрывающийся при скролле, FAB на телефоне |
| Клавиатура перекрывает панели | Высокая | Среднее | `resizeToAvoidBottomInset`, BottomSheet для свойств |
| GLB модели не грузятся (CORS/MIME) | Низкая | Высокое | `Access-Control-Allow-Origin: *`, правильные MIME в сервере |
| HTTP сервер на loopback блокируется | Низкая | Критическое | `usesCleartextTraffic`, проверить `HttpServer.bind` на Android |

---

## Чекпоинты (Definition of Done по этапам)

### Этап 1 ✓
- [ ] `flutter run -d android` запускается без ошибок WebView
- [ ] 3D вид открывается, three.js грузится, сцена рендерится
- [ ] Локальный HTTP сервер отдаёт ассеты на Android

### Этап 2 ✓
- [ ] Все hover/right-click заменены на long-press/tap
- [ ] Виртуальный toolbar работает на телефоне и планшете
- [ ] SafeArea, ориентации, клавиатура — без перекрытий

### Этап 3 ✓
- [ ] TouchControls: orbit, pinch zoom, pan работают
- [ ] Gizmo (перемещение/вращение) работает пальцем
- [ ] FPS ≥ 30 на Pixel 7 Pro, ≥ 20 на Pixel 4a

### Этап 4 ✓
- [ ] Debug APK устанавливается и запускается
- [ ] Release APK собирается, подписывается (keystore вне git)
- [ ] Integration tests проходят на 3 AVD
- [ ] Golden tests проходят на 6 DPI × 2 ориентации

### Этап 5 ✓
- [ ] Ключи света анимируются в 3D
- [ ] Ферма собирается и работает
- [ ] REPORT.md обновлён

---

## Файлы для изменений (предварительный список)

### Новые файлы
- `lib/views/view3d/webview_factory.dart` — platform wrapper
- `lib/views/view3d/touch_controls.js` — или встроить в index.html
- `lib/widgets/touch_toolbar.dart` — виртуальный toolbar
- `lib/widgets/adaptive_layout.dart` — phone/tablet breakpoints
- `integration_test/` — integration tests
- `test/golden/` — golden tests

### Изменяемые файлы
- `pubspec.yaml` — webview_flutter
- `lib/views/view3d/view3d_widget.dart` — platform WebView
- `lib/services/view3d_server.dart` — cross-platform paths
- `assets/web3d/index.html` — TouchControls, UI buttons
- `lib/views/canvas/canvas_view.dart` — touch gestures
- `lib/views/widgets/mise_timeline.dart` — touch zoom/pan
- `lib/views/home_view.dart` — SafeArea, toolbar, long-press
- `lib/views/widgets/resize_handle.dart` — remove hover
- `lib/services/keyboard_shortcuts.dart` — fallback для touch
- `android/app/src/main/AndroidManifest.xml` — permissions
- `android/app/build.gradle.kts` — signing config

---

## Следующий шаг прямо сейчас
1. Зафиксировать этот план в git
2. Заменить `webview_flutter_windows` на `webview_flutter` в pubspec.yaml
3. Создать `lib/views/view3d/webview_factory.dart` с platform interface
3. Адаптировать `view3d_widget.dart` под новый wrapper
4. Поправить `view3d_server.dart` пути
5. Запустить на эмуляторе, проверить WebView