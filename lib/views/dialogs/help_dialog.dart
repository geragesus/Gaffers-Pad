/// Встроенная справка (шаг 6.3): горячие клавиши, файлы, честные ограничения.
library;

import 'package:flutter/material.dart';

/// Диалог справки приложения.
class HelpDialog extends StatelessWidget {
  const HelpDialog({super.key});

  Widget _section(String title, List<String> lines) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(line, style: const TextStyle(fontSize: 12.5)),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Справка — Gaffer\'s Spark'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _section('Горячие клавиши', const [
                'Tab — полёт камеры в 3D (WASD, Q/E — вниз/вверх, Shift — быстрее)',
                'K — вернуться к камере кадра; Enter из полёта — записать позу в кадр',
                'R — повернуть выбранное на 15°; в 3D-призраке мебели R — призрак, Shift+R — на 45°',
                'Shift+клик в 3D-призраке — поставить несколько предметов подряд',
                'Ctrl+Z / Ctrl+Shift+Z — отмена и повтор (общая история)',
                'Esc — выйти из инструментов и полёта',
              ]),
              _section('Файлы проекта', const [
                '.gpd — проект (JSON v2.0). Файлы 1.1 открываются автоматически: '
                    'при первой записи рядом ложится бэкап .v1.1.bak.<дата>.',
                'cards/ рядом с файлом проекта — референс-картинки карточек. '
                    'Без папки проекта картинки хранятся абсолютными путями.',
                'Примеры: docs/examples/kitchen-example.gpd и basic-interior-scene.gpd.',
              ]),
              _section('Что где делается', const [
                'Сценарий → импорт txt/fdx/docx и «Собрать сцену из сценария».',
                'Раскадровка → кадры, траектории камеры, миниатюры из 3D.',
                'Свет → приборы, DMX, свет по кадрам (база + дельта, ключи анимации).',
                'Экспорт → режиссёрский PDF, shot list, световая ведомость, DMX, '
                    'аниматик из камеры (нужен ffmpeg), промпты для нейросетей, ИИ-агент.',
              ]),
              _section('Честные ограничения', const [
                'Синхронизация в облако и Google Calendar — заглушки (работает .ics).',
                'Импорт .kitsp не реализован.',
                'Каталог сборок: статичные GLB-модели без ползунков рига '
                    '(полноценные риги ждут Blender 5.x).',
                'ИИ-агент работает только при заданных GP_LLM_* в окружении '
                    'или локальном Strata; без них честно отвечает отказом.',
                'Аниматик и миниатюры требуют открытого 3D-вида и установленного '
                    'WebView2; без ffmpeg аниматик сохраняет PNG-кадры.',
              ]),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Понятно')),
      ],
    );
  }
}
