import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ключ в SharedPreferences для отслеживания первого запуска.
const _kHasSeenOnboarding = 'has_seen_onboarding_v1';

/// Показывает обучающий диалог при первом запуске приложения.
///
/// Использует SharedPreferences для хранения факта просмотра.
/// После закрытия не показывается снова.
/// [forceShow] = true показывает диалог независимо от сохранённого состояния.
Future<void> showOnboardingIfNeeded(BuildContext context,
    {bool forceShow = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final hasSeen = prefs.getBool(_kHasSeenOnboarding) ?? false;
  if (hasSeen && !forceShow) return;
  if (!context.mounted) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => const _OnboardingDialog(),
  );

  await prefs.setBool(_kHasSeenOnboarding, true);
}

/// Диалог с пошаговым обучением для новых пользователей.
class _OnboardingDialog extends StatefulWidget {
  const _OnboardingDialog();

  @override
  State<_OnboardingDialog> createState() => _OnboardingDialogState();
}

class _OnboardingDialogState extends State<_OnboardingDialog> {
  int _step = 0;

  static const _steps = [
    _OnboardingStep(
      icon: Icons.waving_hand_outlined,
      title: 'Добро пожаловать в Gaffer\'s Spark',
      description:
          'Профессиональный редактор световых схем для кино и телевидения.\n\n'
          'Создавайте точные планы локаций, расставляйте оборудование и '
          'получайте готовые световые ведомости за 5–10 минут.',
      hint: null,
    ),
    _OnboardingStep(
      icon: Icons.straighten,
      title: 'Шаг 1: Рисование стен',
      description: 'Нажмите кнопку «Стена» на левой панели (или клавишу W).\n\n'
          'Кликните на холст — это начало стены. '
          'Тяните мышь и отпустите — стена готова.\n\n'
          'Стены автоматически привязываются к углам 0°, 45° и 90°. '
          'Зажмите Shift для свободного угла.',
      hint: '💡 Соединяйте стены — кликайте на конец предыдущей.',
    ),
    _OnboardingStep(
      icon: Icons.door_front_door_outlined,
      title: 'Шаг 2: Двери и окна',
      description: 'Выберите инструмент «Дверь» или «Окно» на левой панели.\n\n'
          'Кликните прямо на стену — проём появится в месте клика.\n\n'
          'Важно: курсор должен быть на стене (не дальше 50 см от неё).',
      hint: '💡 Выберите проём и измените параметры в правой панели.',
    ),
    _OnboardingStep(
      icon: Icons.lightbulb_outline,
      title: 'Шаг 3: Световые приборы',
      description: 'Выберите инструмент «Прибор» (F) и кликните на холст '
          'для быстрого размещения.\n\n'
          'Или нажмите «Библиотека приборов» для выбора конкретной модели '
          '(ARRI, Kino Flo, Aputure и др.).',
      hint: '💡 Настройте мощность, гель и угол в правой панели.',
    ),
    _OnboardingStep(
      icon: Icons.open_with,
      title: 'Шаг 4: Перемещение и выбор',
      description: 'Переключитесь на инструмент «Выбор» (V или Escape).\n\n'
          'Кликните на объект для выделения. '
          'Ctrl+клик — несколько объектов. '
          'Тяните мышь по пустому месту — панорамирование.\n\n'
          'Ctrl+Z — отменить, Ctrl+Y — повторить.',
      hint: '💡 Delete — удалить выбранный объект. Ctrl+D — дублировать.',
    ),
    _OnboardingStep(
      icon: Icons.save_outlined,
      title: 'Шаг 5: Сохранение и экспорт',
      description: 'Ctrl+S — сохранить проект (.gpd).\n\n'
          'Используйте кнопки в верхней панели для экспорта:\n'
          '• 🖨 Печать — распечатать план\n'
          '• 📋 Список шотов — экспорт в Excel или PDF\n'
          '• 🔌 DMX-патч — для светового пульта',
      hint: '💡 Это руководство всегда доступно в меню Помощь.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final step = _steps[_step];
    final isLast = _step == _steps.length - 1;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: const Color(0xFF252525),
      child: SizedBox(
        width: 480,
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Индикатор шагов
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_steps.length, (i) {
                  final isActive = i == _step;
                  final isDone = i < _step;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: isActive ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: isActive
                          ? Theme.of(context).colorScheme.primary
                          : isDone
                              ? Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.4)
                              : Colors.white12,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 28),

              // Иконка
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  step.icon,
                  size: 36,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 20),

              // Заголовок
              Text(
                step.title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),

              // Описание
              Text(
                step.description,
                style: const TextStyle(
                  fontSize: 14,
                  color: Color(0xFFB0B0B0),
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),

              // Подсказка
              if (step.hint != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF38332A)),
                  ),
                  child: Text(
                    step.hint!,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFFFFD9A0),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],

              const SizedBox(height: 28),

              // Кнопки навигации
              Row(
                children: [
                  if (_step > 0)
                    TextButton(
                      onPressed: () => setState(() => _step--),
                      child: const Text('Назад'),
                    ),
                  const Spacer(),
                  if (!isLast)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white38),
                      child: const Text('Пропустить'),
                    ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: () {
                      if (isLast) {
                        Navigator.of(context).pop();
                      } else {
                        setState(() => _step++);
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    child: Text(isLast ? 'Начать работу' : 'Далее'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Данные одного шага обучения.
class _OnboardingStep {
  final IconData icon;
  final String title;
  final String description;
  final String? hint;

  const _OnboardingStep({
    required this.icon,
    required this.title,
    required this.description,
    required this.hint,
  });
}
