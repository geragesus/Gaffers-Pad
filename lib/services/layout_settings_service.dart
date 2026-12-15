/// Сохраняемая раскладка рабочего пространства: видимость панелей и их
/// размеры (toggles из ряда вкладок + resize-ручки) в layout.json рядом
/// с данными приложения. Применяется при старте (main), пишется с дебаунсом
/// при любых изменениях. Битый файл — тихий откат к значениям по умолчанию.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Снапшот раскладки: тумблеры панелей и размеры.
class LayoutSettings {
  final bool showLeft;
  final bool showRight;
  final bool showBottom;
  final double leftWidth;
  final double rightWidth;
  final double timelineHeight;

  const LayoutSettings({
    this.showLeft = true,
    this.showRight = true,
    this.showBottom = true,
    this.leftWidth = 260,
    this.rightWidth = 300,
    this.timelineHeight = 224,
  });

  Map<String, dynamic> toJson() => {
        'showLeft': showLeft,
        'showRight': showRight,
        'showBottom': showBottom,
        'leftWidth': leftWidth,
        'rightWidth': rightWidth,
        'timelineHeight': timelineHeight,
      };

  factory LayoutSettings.fromJson(Map<String, dynamic> json) {
    bool asBool(Object? v, bool dflt) => v is bool ? v : dflt;
    double asDouble(Object? v, double dflt) =>
        v is num ? v.toDouble() : dflt;
    return LayoutSettings(
      showLeft: asBool(json['showLeft'], true),
      showRight: asBool(json['showRight'], true),
      showBottom: asBool(json['showBottom'], true),
      leftWidth: asDouble(json['leftWidth'], 260).clamp(150, 600),
      rightWidth: asDouble(json['rightWidth'], 300).clamp(180, 600),
      timelineHeight: asDouble(json['timelineHeight'], 224).clamp(80, 600),
    );
  }
}

/// Чтение/запись layout.json в каталоге поддержки приложения.
class LayoutSettingsService {
  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}layout.json');
  }

  static Future<LayoutSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const LayoutSettings();
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return LayoutSettings.fromJson(decoded);
    } catch (_) {
      return const LayoutSettings();
    }
  }

  static Future<void> save(LayoutSettings settings) async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(settings.toJson()), flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // Сохранение раскладки — best effort, приложение не падаем из-за него.
    }
  }
}
