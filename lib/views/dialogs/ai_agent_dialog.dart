/// Диалог ИИ-агента (Фаза 6.1): чат с инструментами проекта.
/// Настройки берутся из GP_LLM_* окружения (ключ никуда не пишется);
/// мутирующие инструменты требуют явного подтверждения здесь же.
library;

import 'dart:async';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/ai_agent_service.dart';

class AiAgentDialog extends ConsumerStatefulWidget {
  const AiAgentDialog({super.key});

  @override
  ConsumerState<AiAgentDialog> createState() => _AiAgentDialogState();
}

class _AiAgentDialogState extends ConsumerState<AiAgentDialog> {
  final _inputCtrl = TextEditingController();
  final _history = <AiChatMessage>[];
  final _display = <({String who, String text})>[];
  bool _busy = false;
  String _preset =
      AiSettings.fromEnvironment().baseUrl.contains('openrouter')
          ? 'openrouter'
          : 'strata';

  AiSettings _presetSettings() {
    final env = AiSettings.fromEnvironment();
    if (_preset == 'strata') {
      return env.baseUrl == 'https://openrouter.ai/api/v1'
          ? AiSettings.strataPreset(Platform.environment['GP_LLM_API_KEY'])
          : env;
    }
    return env.baseUrl == 'https://openrouter.ai/api/v1'
        ? env
        : AiSettings.openRouterPreset(
            Platform.environment['OPENROUTER_API_KEY'], env.model);
  }

  @override
  void initState() {
    super.initState();
    // Контекст между запусками: подхватываем сохранённую историю чата.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final loaded = await AiAgentService.loadPersistedHistory();
      if (!mounted || loaded.isEmpty) return;
      setState(() {
        _history.addAll(loaded);
        for (final m in loaded) {
          if (m.role == 'user') {
            _display.add((who: 'Вы', text: m.content));
          } else if (m.role == 'assistant' && m.content.trim().isNotEmpty) {
            _display.add((who: 'Агент', text: m.content));
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  AiAgentService _service() => AiAgentService(
        ProviderScope.containerOf(context),
        settings: _presetSettings(),
      );

  Future<bool> _confirmTool(AiPendingTool pending) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Инструмент: ${pending.name}'),
        content: Text(pending.previewText),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Запретить')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Разрешить')),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _send(String userText) async {
    final text = userText.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _display.add((who: 'Вы', text: text));
    });
    _inputCtrl.clear();
    _history.add(AiChatMessage.user(text));
    try {
      await _service().sendUserMessage(_history, confirm: _confirmTool);
      if (!mounted) return;
      // Показываем последнее содержательное сообщение агента.
      final last = _history.lastWhere(
        (m) => m.role == 'assistant' && m.content.trim().isNotEmpty,
        orElse: () => const AiChatMessage.assistant('(пустой ответ)'),
      );
      setState(() => _display.add((who: 'Агент', text: last.content)));
    } on AiException catch (e) {
      if (!mounted) return;
      setState(() => _display.add((who: 'Ошибка', text: e.message)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _display.add((who: 'Ошибка', text: '$e')));
    } finally {
      unawaited(_service().persistHistory(_history));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _presetSettings();
    return AlertDialog(
      title: const Text('ИИ-агент проекта'),
      content: SizedBox(
        width: 620,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Text('Модель: ',
                  style: TextStyle(fontSize: 12, color: Color(0xFF9E9E9E))),
              DropdownButton<String>(
                value: _preset,
                isDense: true,
                items: const [
                  DropdownMenuItem(
                      value: 'openrouter',
                      child: Text('Muse Spark 1.1 (OpenRouter)')),
                  DropdownMenuItem(
                      value: 'strata', child: Text('Локальный Strata')),
                ],
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _preset = v);
                      },
              ),
            ]),
            Text(
              settings.looksConfigured
                  ? 'Провайдер: ${settings.baseUrl}'
                      '${settings.model != null ? ' · модель: ${settings.model}' : ''}'
                  : 'Провайдер не настроен: задайте GP_LLM_API_KEY / '
                      'GP_LLM_BASE_URL / GP_LLM_MODEL в окружении или запустите '
                      'локальный Strata (127.0.0.1:47831).',
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF9E9E9E)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _send('Собери текущую сцену из сценария'),
                  icon: const Icon(Icons.auto_fix_high_outlined, size: 15),
                  label: const Text('Собрать сцену из сценария'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _send('Собери промпт для текущего кадра'),
                  icon: const Icon(Icons.description_outlined, size: 15),
                  label: const Text('Промпт текущего кадра'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _send('Что сейчас в проекте? Дай сводку.'),
                  icon: const Icon(Icons.summarize_outlined, size: 15),
                  label: const Text('Сводка проекта'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _send(
                          'Предложи схему света для текущей сцены инструментом suggest_lighting.'),
                  icon: const Icon(Icons.lightbulb_outline, size: 15),
                  label: const Text('Схема света'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _display.isEmpty
                  ? const Center(
                      child: Text(
                          'Спросите что-нибудь по проекту или нажмите быстрые действия выше. '
                          'Изменения агент вносит только после вашего подтверждения.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF9E9E9E))),
                    )
                  : ListView.separated(
                      itemCount: _display.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final m = _display[i];
                        final isUser = m.who == 'Вы';
                        return Align(
                          alignment:
                              isUser ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? const Color(0xFF2A4A73)
                                  : const Color(0xFF26282E),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(m.who,
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF9E9E9E))),
                                const SizedBox(height: 3),
                                Text(m.text,
                                    style: const TextStyle(fontSize: 13)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_busy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
            ],
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _inputCtrl,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    hintText: 'Сообщение агенту…',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: _send,
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _busy ? null : () => _send(_inputCtrl.text),
                child: const Text('Отправить'),
              ),
            ]),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Закрыть')),
      ],
    );
  }
}
