import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';
import 'package:foodplaner/core/config/app_config.dart';
import 'package:foodplaner/core/local/document_store.dart';
import 'package:foodplaner/core/network/ollama_client.dart';
import 'package:foodplaner/domain/services/prompt_builder.dart';
import 'package:foodplaner/ui/screens/home_screen.dart';
import 'package:foodplaner/ui/theme/app_theme.dart';

/// Answers the outline prompt with a 7-day outline and every day prompt with
/// full recipes; records each prompt it was sent.
class FakeAi extends AiClient {
  final prompts = <Prompt>[];
  FakeAi() : super(ollamaUrl: 'http://localhost', model: 'test');

  @override
  Future<String> generate(Prompt p) async {
    prompts.add(p);
    if (p.system.contains('"days"')) {
      return jsonEncode({
        'days': [
          for (var d = 0; d < 7; d++)
            {
              'dayOfWeek': d,
              'meals': [
                {'mealType': 'breakfast', 'name': 'Košė $d'},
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
              'covers': 2,
              'recipe': {
                'ingredients': [
                  {'name': 'Morkos', 'amount': '2', 'unit': 'vnt.', 'storeCategory': 'Daržovės'},
                ],
                'steps': ['Supjaustykite morkas.'],
              },
            },
          ],
        },
        {
          'mealType': 'breakfast',
          'dishes': [
            {
              'kind': 'main',
              'name': 'Avižinė košė',
              'covers': 2,
              'recipe': {
                'ingredients': [
                  {'name': 'Avižos', 'amount': '100', 'unit': 'g'},
                ],
                'steps': ['Išvirkite.'],
              },
            },
          ],
        },
      ],
    });
  }
}

void main() {
  test('outline first: names only, every day waits', () async {
    final ai = FakeAi();
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig(), ai: ai);
    await store.load();

    final plan = await store.generateWeekOutline(preferences: ['Be grybų']);

    expect(plan.meals.length, 14);
    expect(plan.preferences, ['Be grybų']);
    expect(plan.meals.first.dishes.single.recipe.ingredients, isEmpty);
    for (var d = 0; d < 7; d++) {
      expect(store.dayStatus(d), DayStatus.waiting);
    }
    expect(ai.prompts.single.user, contains('Be grybų'));
  });

  test('generateAllDays details the days one at a time, in order', () async {
    final ai = FakeAi();
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig(), ai: ai);
    await store.load();
    await store.generateWeekOutline();

    final seen = <List<DayStatus>>[];
    store.addListener(() => seen.add([for (var d = 0; d < 7; d++) store.dayStatus(d)]));
    await store.generateAllDays();

    // 1 outline + 7 day prompts, one per day, Monday first.
    expect(ai.prompts.length, 8);
    expect(ai.prompts[1].user, contains('Pirmadienis'));
    expect(ai.prompts[7].user, contains('Sekmadienis'));
    // Never more than one day "Kuriama" at a time.
    for (final s in seen) {
      expect(s.where((x) => x == DayStatus.generating).length, lessThanOrEqualTo(1));
    }
    for (var d = 0; d < 7; d++) {
      expect(store.dayStatus(d), DayStatus.ready);
    }
    expect(store.activePlan!.meals.every((m) => m.confirmed), isTrue);
  });

  test('a day correction changes only that day', () async {
    final ai = FakeAi();
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig(), ai: ai);
    await store.load();
    await store.generateWeekOutline();
    await store.generateAllDays();

    final before = store.activePlan!.mealsForDay(1).map((m) => m.dishes.first.name).toList();
    await store.generateDay(2, instruction: 'Vegetariška vakarienė');

    final plan = store.activePlan!;
    final dinner2 = plan.mealsForDay(2).firstWhere((m) => m.mealType == 'dinner');
    expect(dinner2.dishes.single.name, 'Lęšių troškinys');
    expect(store.dayStatus(2), DayStatus.edited);
    expect(plan.mealsForDay(1).map((m) => m.dishes.first.name).toList(), before);
    expect(ai.prompts.last.user, contains('Vegetariška vakarienė'));
  });

  testWidgets('day view: tapping a day opens it, "Koreguoti su AI" opens the panel',
      (tester) async {
    final ai = FakeAi();
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig(), ai: ai);
    await store.load();
    await store.generateWeekOutline();
    await store.generateDay(0);

    await tester.pumpWidget(StoreProvider(
      store: store,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const HomeScreen()),
    ));
    await tester.pump();

    // Week view: the short plan with statuses.
    expect(find.text('Pirmadienis'), findsOneWidget);
    expect(find.text('PARUOŠTA'), findsOneWidget);

    await tester.tap(find.text('Pirmadienis'));
    await tester.pumpAndSettle();
    expect(find.text('Koreguoti su AI'), findsOneWidget);
    expect(find.text('Vištienos troškinys'), findsOneWidget);

    await tester.tap(find.text('Koreguoti su AI'));
    await tester.pumpAndSettle();
    expect(find.text('Keičiama tik ši diena. Kitos dienos lieka nepakeistos.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
