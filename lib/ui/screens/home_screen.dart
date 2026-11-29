// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../domain/models/meal_plan.dart';
import 'dish_detail_screen.dart';
import 'shopping_list_screen.dart';
import 'settings_screen.dart';
import 'meal_plan_screen.dart';
import 'new_plan_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/stalas.dart' show PlanMode;

/// The main navigation shell: Planas / Pirkimai / Nustatymai at the bottom,
/// plus a plans menu (new week, AI week, switch, delete) in the app bar.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(const ['Savaitės stalas', 'Pirkiniai', 'Nustatymai'][_tab]),
        actions: [
          if (store.aiRunning)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Tooltip(
                message: 'AI dirba',
                child: Icon(Icons.auto_awesome, color: context.tokens.saffronInk),
              ),
            ),
          if (_tab == 0) _PlansMenu(store: store),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          MealPlanScreen(
            onOpenDish: (meal) => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    DishDetailScreen(mealId: meal.id, planId: meal.planId),
              ),
            ),
          ),
          const ShoppingListScreen(),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.restaurant_outlined),
              selectedIcon: Icon(Icons.restaurant),
              label: 'Planas'),
          NavigationDestination(
              icon: Icon(Icons.shopping_basket_outlined),
              selectedIcon: Icon(Icons.shopping_basket),
              label: 'Pirkiniai'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Nustatymai'),
        ],
      ),
    );
  }
}

class _PlansMenu extends StatelessWidget {
  final AppStore store;
  const _PlansMenu({required this.store});

  @override
  Widget build(BuildContext context) {
    final current = store.activePlan;
    return PopupMenuButton<String>(
      tooltip: 'Planai',
      icon: const Icon(Icons.calendar_month),
      onSelected: (v) => _onSelected(context, v),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'new',
          child: ListTile(leading: Icon(Icons.add), title: Text('Nauja savaitė')),
        ),
        PopupMenuItem(
          value: 'ai',
          enabled: !store.aiRunning,
          child: const ListTile(
              leading: Icon(Icons.auto_awesome), title: Text('Sugeneruoti su AI')),
        ),
        if (current != null)
          const PopupMenuItem(
            value: 'confirm_all',
            child: ListTile(
                leading: Icon(Icons.done_all), title: Text('Patvirtinti visus valgius')),
          ),
        if (current != null)
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
                leading: Icon(Icons.delete_outline), title: Text('Ištrinti šį planą')),
          ),
        if (store.plans.length > 1) const PopupMenuDivider(),
        if (store.plans.length > 1)
          for (final p in store.plans)
            PopupMenuItem(
              value: 'open:${p.id}',
              child: ListTile(
                leading: Icon(p.id == current?.id
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                title: Text(p.name),
              ),
            ),
      ],
    );
  }

  Future<void> _onSelected(BuildContext context, String v) async {
    if (v == 'new') {
      await openNewPlan(context,
          mode: store.aiConfigured ? PlanMode.ai : PlanMode.manual);
    } else if (v == 'ai') {
      await generatePlanWithAi(context, store);
    } else if (v == 'confirm_all') {
      await store.confirmAllWithDishes();
      if (context.mounted) showMessage(context, 'Valgiai su patiekalais patvirtinti');
    } else if (v == 'delete') {
      final plan = store.activePlan;
      if (plan != null) await _confirmDelete(context, plan);
    } else if (v.startsWith('open:')) {
      await store.setActivePlan(v.substring(5));
    }
  }

  Future<void> _confirmDelete(BuildContext context, MealPlan plan) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ištrinti planą?'),
        content: Text('„${plan.name}“ ir jo pirkinių sąrašas bus ištrinti.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Atšaukti')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: context.tokens.tomato,
                foregroundColor: context.tokens.onTomato),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ištrinti'),
          ),
        ],
      ),
    );
    if (ok == true) await store.deletePlan(plan.id);
  }
}
