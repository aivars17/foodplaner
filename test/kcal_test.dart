// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foodplaner/app.dart';
import 'package:foodplaner/core/config/app_config.dart';
import 'package:foodplaner/core/local/document_store.dart';
import 'package:foodplaner/domain/models/dish.dart';
import 'package:foodplaner/domain/models/household.dart';
import 'package:foodplaner/domain/services/ai_parser.dart';
import 'package:foodplaner/domain/services/kcal_service.dart';
import 'package:foodplaner/domain/services/prompt_builder.dart';
import 'package:foodplaner/ui/screens/home_screen.dart';
import 'package:foodplaner/ui/theme/app_theme.dart';

const _ts = '2026-01-01T00:00:00Z';

Dish _dish(String id, {int covers = 1, int? kcal}) => Dish(
      id: id,
      name: 'Patiekalas $id',
      kind: 'main',
      covers: covers,
      kcal: kcal,
      updatedAt: _ts,
      version: 1,
    );

Meal _meal(String type, List<Dish> dishes) => Meal(
      id: 'm-$type',
      planId: 'p',
      dayOfWeek: 0,
      mealType: type,
      order: 0,
      dishes: dishes,
      updatedAt: _ts,
      version: 1,
    );

void main() {
  const svc = KcalService();

  group('Dish.parseKcal', () {
    test('accepts ints, numeric strings and decimals', () {
      expect(Dish.parseKcal(450), 450);
      expect(Dish.parseKcal('450'), 450);
      expect(Dish.parseKcal(' 450 '), 450);
      expect(Dish.parseKcal(449.6), 450);
      expect(Dish.parseKcal('449,6'), 450);
    });

    test('missing, zero, negative or junk is null; huge is capped', () {
      expect(Dish.parseKcal(null), isNull);
      expect(Dish.parseKcal(''), isNull);
      expect(Dish.parseKcal(0), isNull);
      expect(Dish.parseKcal(-10), isNull);
      expect(Dish.parseKcal('daug'), isNull);
      expect(Dish.parseKcal(99999), 5000);
    });

    test('kcal survives JSON; old documents without it still load', () {
      final d = _dish('a', kcal: 520);
      expect(Dish.fromJson(d.toJson()).kcal, 520);
      final old = d.toJson()..remove('kcal');
      expect(Dish.fromJson(old).kcal, isNull);
    });
  });

  group('KcalService', () {
    test('a dish counts kcal × covers; per person divides by the household', () {
      final k = svc.forMeals([
        _meal('breakfast', [_dish('a', covers: 4, kcal: 300)]),
        _meal('dinner', [
          _dish('b', covers: 2, kcal: 600),
          _dish('c', covers: 2, kcal: 400),
        ]),
      ], people: 4);
      expect(k.total, 1200 + 1200 + 800);
      expect(k.perPerson, 800);
      expect(k.counted, 3);
      expect(k.missing, 0);
    });

    test('dishes without kcal are reported, not counted', () {
      final k = svc.forMeals([
        _meal('lunch', [_dish('a', kcal: 500), _dish('b')]),
      ], people: 1);
      expect(k.total, 500);
      expect(k.perPerson, 500);
      expect(k.missing, 1);
      expect(k.hasAny, isTrue);
    });

    test('an empty day has no kcal', () {
      final k = svc.forMeals(const [], people: 3);
      expect(k.hasAny, isFalse);
      expect(k.total, 0);
    });
  });

  test('formatKcal groups thousands with a non-breaking space', () {
    expect(formatKcal(950), '950');
    expect(formatKcal(1850), '1 850');
    expect(formatKcal(12400), '12 400');
  });

  test('AI day answer: kcal is read per dish', () {
    final byType = AiParser().parseDayMeals('''
{"meals":[{"mealType":"dinner","dishes":[
  {"kind":"main","name":"Troškinys","covers":2,"kcal":"610","recipe":{"ingredients":[],"steps":[]},"notes":""},
  {"kind":"side","name":"Salotos","covers":2,"recipe":{"ingredients":[],"steps":[]}}
]}]}''');
    final dishes = byType['dinner']!;
    expect(dishes.first.kcal, 610);
    expect(dishes.last.kcal, isNull);
  });

  test('day prompt asks for kcal per portion and the schema requires it', () {
    final p = const PromptBuilder().dayDetails(
      settings: const HouseholdSettings(updatedAt: '0', version: 0),
      dayOfWeek: 0,
      planned: const {'dinner': 'Troškinys'},
    );
    expect(p.system, contains('"kcal"'));
    expect(p.system, contains('VIENOS porcijos'));
    final meal = ((p.schema!['properties'] as Map)['meals'] as Map)['items'] as Map;
    final dish = ((meal['properties'] as Map)['dishes'] as Map)['items'] as Map;
    expect((dish['properties'] as Map)['kcal'], {'type': 'integer'});
    expect(dish['required'], contains('kcal'));
  });

  testWidgets('day view shows dish kcal and the day sum', (tester) async {
    final store = AppStore(docs: LocalDocumentStore(), config: AppConfig());
    await store.load();
    await store.saveHousehold(const HouseholdSettings(
      members: [FamilyMember(id: 'a', name: 'A'), FamilyMember(id: 'b', name: 'B')],
      updatedAt: _ts,
      version: 1,
    ));
    await store.createManualPlan();
    final meals = store.activePlan!.mealsForDay(0);
    await store.addDish(meals[0].id, _dish('x', covers: 2, kcal: 400));
    await store.addDish(meals[2].id, _dish('y', covers: 2, kcal: 700));

    expect(store.dayKcal(0).total, 2200);
    expect(store.dayKcal(0).perPerson, 1100);

    await tester.pumpWidget(StoreProvider(
      store: store,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const HomeScreen()),
    ));
    await tester.pump();

    // Week outline: kcal per person under Monday's date.
    expect(find.text('1 100 kcal'), findsOneWidget);

    await tester.tap(find.text('Pirmadienis'));
    await tester.pumpAndSettle();
    expect(find.text('Dienos kcal: ~1 100 žmogui · 2 200 visai šeimai'),
        findsOneWidget);
    expect(find.textContaining('400 kcal/porc.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
