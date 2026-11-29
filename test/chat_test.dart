import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';
import 'package:foodplaner/core/config/app_config.dart';
import 'package:foodplaner/core/local/document_store.dart';
import 'package:foodplaner/core/network/ollama_client.dart';
import 'package:foodplaner/domain/models/chat.dart';
import 'package:foodplaner/domain/models/dish.dart';
import 'package:foodplaner/domain/models/household.dart';
import 'package:foodplaner/domain/services/ai_parser.dart';
import 'package:foodplaner/domain/services/prompt_builder.dart';
import 'package:foodplaner/ui/screens/home_screen.dart';
import 'package:foodplaner/ui/theme/app_theme.dart';

/// Outline: one dinner a day. Day prompt: a full dinner (vegetarian when it
/// is a correction). Chat: proposes a Wednesday change when asked for
/// something vegetarian, otherwise just answers. Records every prompt.
class ChatFakeAi extends AiClient {
  final prompts = <Prompt>[];
  ChatFakeAi() : super(ollamaUrl: 'http://localhost', model: 'test');

  @override
  Future<String> generate(Prompt p) async {
    prompts.add(p);
    if (p.system.contains('"reply"')) {
      final question = p.user.split('Naujas vartotojo klausimas:').last;
      if (question.toLowerCase().contains('vegetarišk')) {
        return jsonEncode({
          'reply': 'Pakeisiu trečiadienio vakarienę į vegetarišką.',
          'changes': [
            {'dayOfWeek': 2, 'instruction': 'Vakarienę padaryk vegetarišką'},
          ],
        });
      }
      return jsonEncode({'reply': 'Savaitė subalansuota.', 'changes': []});
    }
    if (p.system.contains('"days"')) {
      return jsonEncode({
        'days': [
          for (var d = 0; d < 7; d++)
            {
              'dayOfWeek': d,
              'meals': [
                {'mealType': 'dinner', 'name': 'Troškinys $d'},
              ],
            },
        ],
      });
    }
    final veg = p.user.contains('korekcija');
    return jsonEncode({
      'meals': [
        {
          'mealType': 'dinner',
          'dishes': [
            {
              'kind': 'main',
              'name': veg ? 'Lęšių troškinys' : 'Vištienos troškinys',
              'covers': 1,
              'kcal': 520,
              'recipe': {
                'ingredients': [
                  {'name': 'Morkos', 'amount': '2', 'unit': 'vnt.', 'storeCategory': 'Daržovės'},
                ],
                'steps': ['Supjaustykite morkas.'],
              },
              'notes': '',
            },
          ],
        },
      ],
    });
  }
}

Future<AppStore> _plannedStore(ChatFakeAi ai, {LocalDocumentStore? docs}) async {
  final store = AppStore(docs: docs ?? LocalDocumentStore(), config: AppConfig(), ai: ai);
  await store.load();
  await store.generateWeekOutline();
  await store.generateAllDays();
  return store;
}

Meal _dinner(AppStore store, int day) =>
    store.activePlan!.mealsForDay(day).firstWhere((m) => m.mealType == 'dinner');

void main() {
  group('AiParser.parseChatReply', () {
    final parser = AiParser();

    test('reads the reply and the proposed changes, sorted by day', () {
      final r = parser.parseChatReply(jsonEncode({
        'reply': 'Gerai.',
        'changes': [
          {'dayOfWeek': 4, 'instruction': 'Žuvis vakarienei'},
          {'dayOfWeek': '1', 'instruction': 'Greiti pietūs'},
        ],
      }));
      expect(r.reply, 'Gerai.');
      expect(r.changes.map((c) => c.dayOfWeek), [1, 4]);
      expect(r.changes.first.instruction, 'Greiti pietūs');
    });

    test('drops bad days and empty instructions; merges one day', () {
      final r = parser.parseChatReply(jsonEncode({
        'reply': 'Taip.',
        'changes': [
          {'dayOfWeek': 9, 'instruction': 'x'},
          {'dayOfWeek': 3, 'instruction': ''},
          {'dayOfWeek': 3, 'instruction': 'Be grybų'},
          {'dayOfWeek': 3, 'instruction': 'Lengvesni pusryčiai'},
        ],
      }));
      expect(r.changes.single.dayOfWeek, 3);
      expect(r.changes.single.instruction, 'Be grybų; Lengvesni pusryčiai');
    });

    test('the day chat pins every change to its own day', () {
      final r = parser.parseChatReply(
          '{"reply":"Gerai","changes":[{"dayOfWeek":0,"instruction":"Vegetariška"}]}',
          onlyDay: 5);
      expect(r.changes.single.dayOfWeek, 5);
    });

    test('plain text (model ignored JSON) is shown as the reply', () {
      final r = parser.parseChatReply('Taip, ši diena tinka vaikams.');
      expect(r.reply, 'Taip, ši diena tinka vaikams.');
      expect(r.changes, isEmpty);
      expect(parser.parseChatReply('  ').reply, AiParser.chatEmptyReply);
    });
  });

  group('PromptBuilder.chat', () {
    const builder = PromptBuilder();
    const settings = HouseholdSettings(
      dietary: ['be laktozės'],
      onHand: ['ryžiai'],
      updatedAt: '0',
      version: 0,
    );

    test('week chat lists every day; day chat has products and steps', () async {
      final store = await _plannedStore(ChatFakeAi());
      final plan = store.activePlan!;

      final week = builder.chat(settings: settings, plan: plan, message: 'Ar gerai?');
      expect(week.user, contains('Savaitės planas:'));
      expect(week.user, contains('- Pirmadienis: Vakarienė — Vištienos troškinys (520 kcal/porc.)'));
      expect(week.user, contains('Sekmadienis'));
      expect(week.user, contains('be laktozės'));
      expect(week.user, contains('Naujas vartotojo klausimas: Ar gerai?'));
      expect(week.system, contains('0=pirmadienis'));

      final day = builder.chat(settings: settings, plan: plan, day: 3, message: 'Kuo pakeisti?');
      expect(day.user, contains('Dienos planas (Ketvirtadienis):'));
      expect(day.user, contains('Produktai: Morkos 2 vnt.'));
      expect(day.user, contains('1. Supjaustykite morkas.'));
      expect(day.user, isNot(contains('Pirmadienis')));
      expect(day.system, contains('dayOfWeek visada 3'));
    });

    test('history goes in as a transcript; the answer has a strict schema', () async {
      final store = await _plannedStore(ChatFakeAi());
      final p = builder.chat(
        settings: settings,
        plan: store.activePlan!,
        history: const [
          ChatMessage(id: '1', role: ChatMessage.roleUser, text: 'Labas', createdAt: ''),
          ChatMessage(id: '2', role: ChatMessage.roleAssistant, text: 'Sveiki!', createdAt: ''),
        ],
        message: 'Toliau',
      );
      expect(p.user, contains('Vartotojas: Labas\nAsistentas: Sveiki!'));
      expect(p.json, isTrue);
      final props = p.schema!['properties'] as Map;
      expect(props.keys.toList(), ['reply', 'changes']);
      expect(p.schema!['additionalProperties'], isFalse);
    });
  });

  group('AppStore chat', () {
    test('week chat: a proposed change applies only after "Pritaikyti"', () async {
      final ai = ChatFakeAi();
      final docs = LocalDocumentStore();
      final store = await _plannedStore(ai, docs: docs);

      final answer = await store.sendChatMessage('Padaryk vieną vakarienę vegetarišką');
      expect(answer.changes.single.dayOfWeek, 2);
      expect(store.chatMessages().length, 2);
      expect(store.chatMessages().first.isUser, isTrue);
      // Nothing changes until the user applies it.
      expect(_dinner(store, 2).dishes.single.name, 'Vištienos troškinys');

      await store.applyChatChanges(answer.id);
      expect(_dinner(store, 2).dishes.single.name, 'Lęšių troškinys');
      expect(store.dayStatus(2), DayStatus.edited);
      expect(_dinner(store, 1).dishes.single.name, 'Vištienos troškinys');
      expect(store.chatMessages().last.pendingChanges, isEmpty);
      expect(ai.prompts.last.user, contains('Vakarienę padaryk vegetarišką'));

      // Saved: a fresh store on the same documents sees the chat.
      final again = AppStore(docs: docs, config: AppConfig(), ai: ai);
      await again.load();
      expect(again.chatMessages().length, 2);
      expect(again.chatMessages().last.changes.single.applied, isTrue);
    });

    test('day chats are separate, carry their history and can be cleared', () async {
      final ai = ChatFakeAi();
      final store = await _plannedStore(ai);

      await store.sendChatMessage('Kiek kcal?', day: 0);
      await store.sendChatMessage('O vakarienė?', day: 0);
      expect(store.chatMessages(day: 0).length, 4);
      expect(store.chatMessages(), isEmpty);
      expect(store.chatMessages(day: 1), isEmpty);

      final last = ai.prompts.last.user;
      expect(last, contains('Vartotojas: Kiek kcal?'));
      expect(last, contains('Asistentas: Savaitė subalansuota.'));
      expect(last, contains('Dienos planas (Pirmadienis):'));

      // A day chat may only change its own day.
      final veg = await store.sendChatMessage('Vegetariška vakarienė', day: 4);
      expect(veg.changes.single.dayOfWeek, 4);

      await store.clearChat(day: 0);
      expect(store.chatMessages(day: 0), isEmpty);
      expect(store.chatMessages(day: 4), isNotEmpty);
    });

    test('without AI the chat says so; deleting the plan deletes its chats', () async {
      final ai = ChatFakeAi();
      final docs = LocalDocumentStore();
      final store = await _plannedStore(ai, docs: docs);
      final planId = store.activePlan!.id;
      await store.sendChatMessage('Labas');
      expect(docs.get('chats', ChatThread.idFor(planId, null)), isNotNull);

      await store.deletePlan(planId);
      expect(docs.get('chats', ChatThread.idFor(planId, null)), isNull);

      final manual = AppStore(docs: LocalDocumentStore(), config: AppConfig());
      await manual.load();
      await manual.createManualPlan();
      await expectLater(
          manual.sendChatMessage('Labas'), throwsA(isA<AiNotConfiguredError>()));
    });
  });

  testWidgets('day view → "Pokalbis apie dieną" → ask → apply the change',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = await _plannedStore(ChatFakeAi());
    await tester.pumpWidget(StoreProvider(
      store: store,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const HomeScreen()),
    ));
    await tester.pump();
    expect(find.text('Pokalbis apie savaitę'), findsOneWidget);

    await tester.tap(find.text('Trečiadienis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pokalbis apie dieną'));
    await tester.pumpAndSettle();
    expect(find.text('AI pokalbis · Trečiadienis'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Vakarienė vegetariška?');
    await tester.tap(find.byTooltip('Siųsti'));
    await tester.pumpAndSettle();
    expect(find.text('Pakeisiu trečiadienio vakarienę į vegetarišką.'), findsOneWidget);
    expect(find.text('Trečiadienis: Vakarienę padaryk vegetarišką'), findsOneWidget);

    await tester.tap(find.text('Pritaikyti'));
    await tester.pumpAndSettle();
    expect(find.text('Pritaikyta'), findsOneWidget);
    expect(_dinner(store, 2).dishes.single.name, 'Lęšių troškinys');
    expect(tester.takeException(), isNull);
  });
}
