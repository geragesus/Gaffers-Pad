# Прототипы Этапа 3а (вне основного приложения)

Три изолированных Flutter-проекта Windows. Общее приложение в `lib/` они не затрагивают.
Подробный отчёт: `docs/3d-prototype-report.md`. Скрины: `docs/screenshots/stage3a/`.

Общий тест: `fixture.glb` (Blender 4.2, стойка + головка прибора), типовая сцена —
комната 5×4 м, два прибора, два актёра, два spot-источника с тенями.

## webview2 (WebView2 + three.js r180)

```
flutter build windows --release   (в папке prototypes/3d/webview2)
copy web_content build\windows\x64\runner\Release\
build\windows\x64\runner\Release\proto_webview2.exe
```

Dart раздаёт `web_content` с локального HTTP-сервера (127.0.0.1, эфемерный порт).
Файлы three.js лежат в `web_content/` (нужны `three.module.js`, `three.core.js`,
`addons/controls/OrbitControls.js`, `addons/loaders/GLTFLoader.js`,
`addons/utils/BufferGeometryUtils.js`, `addons/libs/meshopt_decoder.module.js`).

## thermion (Thermion 0.8.0 / Filament)

```
flutter build windows --release   (в папке prototypes/3d/thermion)
build\windows\x64\runner\Release\proto_thermion.exe
```

Первая сборка качает бинарники Filament ( ~5 мин). Процедурная геометрия собирается
с `uvs: false` — с UV по умолчанию Thermion 0.8.0 падает на sphere/cylinder.

## flutter_scene (0.20.0)

Не собирается на Flutter 3.44.1 — пакет использует GPU API, отсутствующие в стабильном
Flutter. Лог ошибки: `docs/screenshots/stage3a/03-flutter-scene-build-failed.txt`.
Код прототипа написан под API 0.20.0 и проходит `dart analyze`; запускать нечего.

## Скриншот окна прототипа

`capture.ps1` в этой папке запускает exe, ждёт, снимает окно через PrintWindow и убивает процесс:

```
powershell -ExecutionPolicy Bypass -File prototypes\3d\capture.ps1 `
  -Exe <путь к exe> -Out <путь к png> -WaitSec 11
```
