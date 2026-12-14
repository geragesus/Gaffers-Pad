# QUEUE.md — очередь задач Android порт

## Приоритет 1: Анализ и планирование
- [ ] Аудит pubspec.yaml: плагины, их Android-версии, permissions
- [ ] Аудит assets/web3d/index.html: WebView + three.js на Android
- [ ] Поиск hover/right-click/мышиных жестов в коде (lib/views, lib/services)
- [ ] Аудит путей к файлам (path_provider, external storage)
- [ ] Составить night/ANDROID_PLAN.md с рисками и приоритетами

## Приоритет 2: Тулчейн и эмуляторы
- [ ] Проверить Android SDK/NDK версии (flutter doctor -v)
- [ ] Создать AVD: телефон (Pixel 7, API 34) и планшет (Pixel Tablet, API 34)
- [ ] flutter build apk --debug на пустом примере
- [ ] Настроить keystore для release (не в git)

## Приоритет 3: Адаптация UI под тач
- [ ] Заменить hover/right-click на long-press / контекстные меню
- [ ] Минимальные таргеты 48dp (Material 3)
- [ ] SafeArea, MediaQuery, обе ориентации
- [ ] Виртуальная клавиатура: resizeToAvoidBottomInset
- [ ] Жесты: pinch-to-zoom на таймлайне/плане, свайп панелей
- [ ] Адаптивная сетка вкладок (BottomNavigationBar на узких)

## Приоритет 4: 3D и WebView на Android
- [ ] Проверить WebView2 → Android System WebView (webview_flutter)
- [ ] three.js в WebView: производительность, память, context loss
- [ ] Жесты 3D: orbit/pan/zoom пальцами (замена мыши)
- [ ] Fallback: упрощённый 2D-план если WebView падает

## Приоритет 5: Сборка и тесты
- [ ] flutter build apk --debug / --release
- [ ] integration_test на эмуляторах
- [ ] Golden tests под разные DPI
- [ ] 10 000 прогонов unit/widget/fuzz

## Приоритет 6: Долги R8 (параллельно)
- [ ] Применить ключи света в 3D проигрывании
- [ ] Ферма: балка, стыковка, клампы (где есть модели)
- [ ] Живые проверки (панель сетапа, точка маршрута, ключ на ползунок)