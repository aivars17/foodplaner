// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../domain/models/dish.dart';
import '../../domain/services/prompt_builder.dart';
import 'dish_editor_screen.dart';
import 'meal_plan_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/stalas.dart' show MealCard, AiButton;

/// Shows one meal slot: the main dish + side variants, with full recipes
/// (ingredients + steps). Dishes can be added, edited and removed by hand; an
/// AI cooking schedule is offered when AI is configured.
class DishDetailScreen extends StatelessWidget {
  final String mealId;
  final String planId;
  const DishDetailScreen({super.key, required this.mealId, required this.planId});

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final meal = store.findMeal(mealId);

    return Scaffold(
      appBar: AppBar(
        title: Text(meal == null
            ? 'Patiekalas'
            : '${dayNames[meal.dayOfWeek % 7]} · ${mealTypeLabel(meal.mealType)}'),
      ),
      floatingActionButton: meal == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => addDishManually(context, store, meal),
              icon: const Icon(Icons.add),
              label: const Text('Pridėti patiekalą'),
            ),
      body: meal == null
          ? const Center(child: Text('Valgis nerastas'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                if (meal.dishes.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Šiam valgiui patiekalų dar nėra. Paspauskite '
                      '„Pridėti patiekalą“.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final dish in meal.dishes) ...[
                  MealCard(
                    dish: dish,
                    mealType: meal.mealType,
                    onHand: store.household?.onHand ?? const [],
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Daugiau',
                      onSelected: (v) => v == 'edit'
                          ? _edit(context, store, meal, dish)
                          : _delete(context, store, meal, dish),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Redaguoti')),
                        PopupMenuItem(value: 'delete', child: Text('Pašalinti')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (meal.dishes.isNotEmpty) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Patvirtintas (įtraukti į pirkinių sąrašą)'),
                    value: meal.confirmed,
                    onChanged: (v) => store.setMealConfirmed(meal.id, v),
                  ),
                ],
                if (store.aiConfigured && meal.dishes.isNotEmpty)
                  Center(
                    child: AiButton(
                      label: 'Sudaryti ruošimo eilę',
                      onPressed: () => _generateSchedule(context, store, meal),
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> _edit(
      BuildContext context, AppStore store, Meal meal, Dish dish) async {
    final updated = await Navigator.of(context).push<Dish>(MaterialPageRoute(
      builder: (_) => DishEditorScreen(dish: dish, newId: dish.id),
    ));
    if (updated != null) await store.updateDish(meal.id, updated);
  }

  Future<void> _delete(
      BuildContext context, AppStore store, Meal meal, Dish dish) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pašalinti patiekalą?'),
        content: Text(dish.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Atšaukti')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: context.tokens.tomato,
                foregroundColor: context.tokens.onTomato),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pašalinti'),
          ),
        ],
      ),
    );
    if (ok == true) await store.removeDish(meal.id, dish.id);
  }

  Future<void> _generateSchedule(
      BuildContext context, AppStore store, Meal meal) async {
    showMessage(context, 'Klausiama AI…');
    try {
      final names = meal.dishes.map((d) => d.name).toList();
      final p = const PromptBuilder().cookingSchedule(names);
      final raw = await store.runPrompt(p);
      final schedule = store.parser.parseCookingSchedule(raw);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (schedule.isEmpty) {
        showMessage(context, 'AI negrąžino ruošimo eilės.');
        return;
      }
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ruošimo eilė'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final s in schedule)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('• ${s.startMinutes} min — ${s.dish}: ${s.action}'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Uždaryti')),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) showMessage(context, AppStore.describeError(e));
    }
  }
}

