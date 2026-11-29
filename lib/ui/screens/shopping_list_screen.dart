// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../domain/models/shopping_list.dart';
import 'meal_plan_screen.dart' show showMessage;

/// Shows the shopping list built from the active plan's confirmed dishes,
/// grouped by store category. Items can be checked off; a filter hides bought
/// items.
class ShoppingListScreen extends StatefulWidget {
  const ShoppingListScreen({super.key});

  @override
  State<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends State<ShoppingListScreen> {
  bool _onlyRemaining = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final list = store.currentShoppingList;
    final hasPlan = store.activePlan != null;
    final hasItems = list != null && list.items.isNotEmpty;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: hasItems
                    ? Text('Liko nupirkti: ${list.remainingCount} iš ${list.items.length}',
                        style: Theme.of(context).textTheme.titleSmall)
                    : const SizedBox.shrink(),
              ),
              TextButton.icon(
                onPressed: hasPlan ? () => _build(context, store) : null,
                icon: const Icon(Icons.refresh),
                label: Text(hasItems ? 'Atnaujinti' : 'Sudaryti sąrašą'),
              ),
            ],
          ),
        ),
        if (hasItems)
          SwitchListTile(
            dense: true,
            title: const Text('Rodyti tik nepirktus'),
            value: _onlyRemaining,
            onChanged: (v) => setState(() => _onlyRemaining = v),
          ),
        if (!hasItems)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  hasPlan
                      ? 'Dar nėra pirkinių sąrašo. Patvirtinkite valgius '
                          'ir spauskite „Sudaryti sąrašą“.'
                      : 'Pirmiausia sukurkite planą skirtuke „Planas“.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else
          Expanded(child: _buildList(context, store, list)),
      ],
    );
  }

  Widget _buildList(BuildContext context, AppStore store, ShoppingList list) {
    final visible =
        _onlyRemaining ? list.items.where((i) => !i.bought) : list.items;
    final groups = <String, List<ShoppingItem>>{};
    for (final item in visible) {
      groups.putIfAbsent(item.storeCategory, () => []).add(item);
    }
    final categories = groups.keys.toList()..sort();

    if (categories.isEmpty) {
      return const Center(child: Text('Viskas nupirkta.'));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final cat in categories) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(cat, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final item in groups[cat]!)
            CheckboxListTile(
              key: ValueKey(item.key),
              value: item.bought,
              onChanged: (v) => store.setBought(item, v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                item.name,
                style: item.bought
                    ? TextStyle(
                        decoration: TextDecoration.lineThrough,
                        color: Theme.of(context).colorScheme.onSurfaceVariant)
                    : Theme.of(context).textTheme.titleSmall,
              ),
              subtitle: Text(_subtitle(item)),
            ),
        ],
      ],
    );
  }

  String _subtitle(ShoppingItem item) {
    final a = item.amount == item.amount.roundToDouble()
        ? item.amount.toInt().toString()
        : item.amount.toString().replaceAll('.', ',');
    final amount = item.amount > 0 ? '$a ${item.unit}' : item.unit;
    return item.dishes.isEmpty ? amount : '$amount · ${item.dishes.join(', ')}';
  }

  Future<void> _build(BuildContext context, AppStore store) async {
    try {
      final list = await store.buildShoppingList();
      if (context.mounted && list.items.isEmpty) {
        showMessage(context,
            'Nėra patvirtintų valgių su ingredientais. Patvirtinkite valgius plane.');
      }
    } catch (e) {
      if (context.mounted) showMessage(context, AppStore.describeError(e));
    }
  }
}
