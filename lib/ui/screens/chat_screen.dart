// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../domain/models/chat.dart';
import '../theme/app_theme.dart';
import '../widgets/stalas.dart' show AiButton, dayNames;
import 'meal_plan_screen.dart' show showMessage;

/// Open the AI chat about the week ([day] null) or one day.
Future<void> openChat(BuildContext context, {int? day}) async {
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ChatScreen(day: day),
  ));
}

/// The AI chat about the active plan: the whole week, or one day. Answers
/// may propose changes per day; they apply only after "Pritaikyti".
class ChatScreen extends StatefulWidget {
  final int? day;
  const ChatScreen({super.key, this.day});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _shown = 0;

  static const _weekSuggestions = [
    'Ar savaitė subalansuota?',
    'Daugiau žuvies šią savaitę',
    'Kuri diena kaloringiausia?',
    'Ką galiu paruošti iš anksto?',
  ];

  static const _daySuggestions = [
    'Kuo pakeisti produktą, kurio neturiu?',
    'Lengvesnė vakarienė',
    'Ką paruošti iš vakaro?',
    'Kiek kcal šią dieną?',
  ];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send(AppStore store, [String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty) return;
    if (preset == null) _input.clear();
    try {
      await store.sendChatMessage(text, day: widget.day);
    } catch (e) {
      if (mounted) showMessage(context, AppStore.describeError(e));
    }
  }

  Future<void> _apply(AppStore store, ChatMessage message) async {
    try {
      await store.applyChatChanges(message.id, day: widget.day);
      if (mounted) showMessage(context, 'Pakeitimai pritaikyti');
    } catch (e) {
      if (mounted) showMessage(context, AppStore.describeError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final day = widget.day;
    final messages = store.chatMessages(day: day);
    final busy = store.chatBusy(day: day);
    final canSend = store.aiConfigured && store.activePlan != null && !busy;

    // Keep the newest message in view.
    final count = messages.length + (busy ? 1 : 0);
    if (count != _shown) {
      _shown = count;
      WidgetsBinding.instance.addPostFrameCallback((_) => _toBottom());
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(day == null ? 'AI pokalbis · Savaitė' : 'AI pokalbis · ${dayNames[day]}'),
        actions: [
          if (messages.isNotEmpty)
            IconButton(
              tooltip: 'Išvalyti pokalbį',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: busy ? null : () => store.clearChat(day: day),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? _Intro(
                    day: day,
                    suggestions: day == null ? _weekSuggestions : _daySuggestions,
                    onPick: canSend ? (s) => _send(store, s) : null,
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(Space.s4, Space.s4, Space.s4, Space.s2),
                    itemCount: count,
                    itemBuilder: (context, i) => i >= messages.length
                        ? const _Thinking()
                        : _Bubble(
                            message: messages[i],
                            busy: busy || store.aiRunning,
                            onApply: () => _apply(store, messages[i]),
                          ),
                  ),
          ),
          if (!store.aiConfigured)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s4),
              child: Text(AppStore.aiNotConfiguredMessage,
                  style: context.text.bodySmall?.copyWith(color: context.tokens.tomato)),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.s4, Space.s2, Space.s2, Space.s2),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: canSend,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      textCapitalization: TextCapitalization.sentences,
                      onSubmitted: (_) => _send(store),
                      decoration: InputDecoration(
                        hintText: day == null
                            ? 'Klauskite apie savaitę…'
                            : 'Klauskite apie ${dayNames[day].toLowerCase()}…',
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.s2),
                  IconButton.filled(
                    tooltip: 'Siųsti',
                    onPressed: canSend ? () => _send(store) : null,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown before the first message: what this chat can do, and quick
/// questions.
class _Intro extends StatelessWidget {
  final int? day;
  final List<String> suggestions;
  final ValueChanged<String>? onPick;
  const _Intro({required this.day, required this.suggestions, this.onPick});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final about = day == null
        ? 'Klauskite apie visą savaitę: balansą, kcal, ką paruošti iš anksto. '
            'Paprašius pakeitimų, AI pasiūlys, kurias dienas perkurti, o jūs '
            'pritaikysite vienu mygtuku.'
        : 'Klauskite apie ${dayNames[day!].toLowerCase()}: receptus, produktų '
            'pakaitalus, kcal. Pakeitimai liečia tik šią dieną.';
    return ListView(
      padding: const EdgeInsets.all(Space.s4),
      children: [
        Icon(Icons.forum_outlined, size: 40, color: t.saffronInk),
        const SizedBox(height: Space.s3),
        Text(about, textAlign: TextAlign.center, style: context.text.bodyMedium),
        const SizedBox(height: Space.s4),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: Space.s2,
          runSpacing: Space.s2,
          children: [
            for (final s in suggestions)
              ActionChip(
                label: Text(s),
                backgroundColor: t.surfaceRaised,
                side: BorderSide(color: t.saffronInk),
                labelStyle: context.text.labelMedium?.copyWith(color: t.saffronInk),
                onPressed: onPick == null ? null : () => onPick!(s),
              ),
          ],
        ),
      ],
    );
  }
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: Space.s2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 16, color: t.saffronInk),
            const SizedBox(width: Space.s2),
            Text('AI galvoja…', style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  final bool busy;
  final VoidCallback onApply;
  const _Bubble({required this.message, required this.busy, required this.onApply});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final mine = message.isUser;
    final pending = message.pendingChanges.length;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: Space.s2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: mine ? t.herbSoft : t.surfaceRaised,
              borderRadius: BorderRadius.circular(Radii.lg),
              border: mine ? null : Border.all(color: t.line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(Space.s3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.s1),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome, size: 14, color: t.saffronInk),
                          const SizedBox(width: Space.s1),
                          Text('AI', style: context.text.labelSmall?.copyWith(color: t.saffronInk)),
                        ],
                      ),
                    ),
                  SelectableText(message.text, style: context.text.bodyMedium),
                  if (message.changes.isNotEmpty) ...[
                    const SizedBox(height: Space.s3),
                    Text('Siūlomi pakeitimai', style: context.text.titleSmall),
                    const SizedBox(height: Space.s1),
                    for (final c in message.changes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.s1),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              c.applied ? Icons.check_circle : Icons.radio_button_unchecked,
                              size: 16,
                              color: c.applied ? t.herb : t.inkMuted,
                            ),
                            const SizedBox(width: Space.s2),
                            Expanded(
                              child: Text('${dayNames[c.dayOfWeek]}: ${c.instruction}',
                                  style: context.text.bodySmall),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: Space.s2),
                    if (pending > 0)
                      AiButton(
                        compact: true,
                        label: pending == 1 ? 'Pritaikyti' : 'Pritaikyti ($pending d.)',
                        onPressed: busy ? null : onApply,
                      )
                    else
                      Text('Pritaikyta',
                          style: context.text.labelMedium?.copyWith(color: t.herb)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
