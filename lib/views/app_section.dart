import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Раздел приложения — этап препродакшна (Этап 1 редизайна, см. DESIGN.md §3).
enum AppSection {
  /// 1. Сценарий: сцены, действия, реплики.
  script,

  /// 2. Локация: конструктор площадки.
  location,

  /// 2a. Персонажи (R5, C1): параметры внешности и связь с актёрами.
  characters,

  /// 3. Мизансцена: актёры, маршруты, таймлайн.
  mise,

  /// 4. Раскадровка: кадры и камеры.
  board,

  /// 4a. Сетапы (R8): конструктор световых сборок и ферм.
  setups,

  /// 5. Свет: световая схема под каждый кадр.
  light,

  /// 6. Экспорт: документы и печать.
  export,
}

/// Подписи и подсказки разделов для вкладок и строки «Сейчас».
extension AppSectionX on AppSection {
  /// Человеческое название вкладки.
  String get label => switch (this) {
        AppSection.script => 'Сценарий',
        AppSection.location => 'Локация',
        AppSection.characters => 'Персонажи',
        AppSection.mise => 'Мизансцена',
        AppSection.board => 'Раскадровка',
        AppSection.setups => 'Сетапы',
        AppSection.light => 'Свет',
        AppSection.export => 'Экспорт',
      };

  /// Номер этапа в пути препродакшна (1–6).
  int get number => index + 1;

  /// Подсказка строки «Сейчас» для непустого состояния.
  String get hint => switch (this) {
        AppSection.script => 'выберите сцену слева; она связана с локацией и кадрами.',
        AppSection.location => 'нарисуйте стены или создайте комнату по размерам.',
        AppSection.characters => 'создайте персонажа и свяжите его с актёром в мизансцене.',
        AppSection.mise => 'добавьте актёра и нарисуйте его маршрут по плану.',
        AppSection.board => 'выберите кадр и поставьте камеру.',
        AppSection.setups => 'соберите сетап слева и добавьте его в сцену.',
        AppSection.light => 'настройте свет выбранного кадра; база сцены не трогается.',
        AppSection.export => 'выберите документ для создания.',
      };
}

/// Текущий раздел приложения. По умолчанию — «Локация» (основной рабочий экран).
final appSectionProvider = StateProvider<AppSection>(
  (ref) => AppSection.location,
);

/// Онбординг «Добро пожаловать» закрыт пользователем (или автоматизацией).
final welcomeDismissedProvider = StateProvider<bool>((ref) => false);

/// Видимость панелей (тумблеры в ряду вкладок, как в монтажных программах):
/// левая контекстная панель, правая панель свойств, нижняя область
/// (таймлайн мизансцены / лента кадров). Только сессионное состояние.
final showLeftPanelProvider = StateProvider<bool>((ref) => true);
final showRightPanelProvider = StateProvider<bool>((ref) => true);
final showBottomPanelProvider = StateProvider<bool>((ref) => true);
