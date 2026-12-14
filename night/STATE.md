# STATE.md — состояние ночной сессии Android порт

## Сессия начата: 2026-12-14 00:12

## Текущий этап
**Step 1: Анализ проекта под Android — завершён, перехожу к планированию**

## Готово
- [x] Промпт сохранён в night/NIGHT_PROMPT.md
- [x] Создана папка night/ с базовыми файлами
- [x] Анализ pubspec.yaml: найден `webview_flutter_windows` (Windows-only)
- [x] Анализ assets/web3d: three.js + WebView2 (Windows), нужен webview_flutter для Android
- [x] Аудит hover/right-click: MouseRegion, onHover, onSecondaryTap, Tooltip, TransformControls gizmo
- [x] Аудит клавиатуры: Focus + onKeyEvent (AppKeyboardShortcuts) — не работает на тачскринах без клавиатуры
- [x] Аудит путей: Directory.systemTemp + Windows пути (\\) в view3d_server.dart
- [x] Git baseline: тег `baseline` в main, ветка `night-work` запушена
- [x] Локальный бэкап: `C:\Users\gesus\gafferspad-backup-20261213-2331`

## Найденные риски Android
1. **WebView**: `webview_flutter_windows` → нужен `webview_flutter` (cross-platform)
2. **3D жесты**: OrbitControls (ЛКМ/ПКМ/колесо) → pinch/rotate/pan пальцами в JS
3. **Hover/Tooltip**: MouseRegion, onHover, Tooltip → long-press / tap-to-show
4. **Right-click контекстные меню**: onSecondaryTap → long-press
5. **Клавиатура**: F-keys, Ctrl+S/O/Z/Y, Delete, инструменты W/O/A/C/F/M/S → виртуальная клавиатура / toolbar / жесты
6. **Пути**: Windows backslash в view3d_server.dart → path.join / Platform-aware
7. **Тулбар 3D**: TransformControls gizmo (mouse drag) → touch-drag
8. **Safe area / notch / клавиатура**: MediaQuery, resizeToAvoidBottomInset
9. **Производительность 3D**: Android WebView + three.js — память, FPS, context loss
10. **Экранная клавиатура**: TextField в панелях — поднимается, перекрывает UI

## В процессе
- [ ] Составление night/ANDROID_PLAN.md с приоритетами и этапами

## Следующие действия
1. Записать ANDROID_PLAN.md
2. Заменить webview_flutter_windows на webview_flutter (platform interface)
3. Адаптировать view3d_server.dart под Android (пути, HTTP сервер)
4. Адаптировать three.js под touch (OrbitControls → TouchControls или свой)
5. Заменить hover/right-click на long-press / жесты
6. Добавить виртуальный toolbar для инструментов (W/O/A/C/F/M/S)
7. SafeArea, MediaQuery, обе ориентации
8. Сборка APK, тесты на эмуляторах