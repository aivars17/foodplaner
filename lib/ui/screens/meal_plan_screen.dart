// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../domain/models/dish.dart';
import '../../domain/models/meal_plan.dart';
import '../../domain/services/kcal_service.dart';
import '../theme/app_theme.dart';
import '../widgets/stalas.dart';
import 'chat_screen.dart' show openChat;
import 'dish_editor_screen.dart';
import 'new_plan_screen.dart';

export '../widgets/stalas.dart' show dayNames, mealTypeLabel;

const mealTypes = ['breakfast', 'lunch', 'dinner', 'snack'];

/// Show a SnackBar with [message].
void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Open the dish editor for a new dish in [meal] and persist the result.
Future<void> addDishManually(BuildContext context, AppStore store, Meal meal,
    {int? covers}) async {
  final remaining =
      store.coverage.analyze(meal, store.household?.memberCount ?? 1).remainingCovers;
  final dish = await Navigator.of(context).push<Dish>(MaterialPageRoute(
    builder: (_) => DishEditorScreen(
      newId: store.newId(),
      defaultCovers: covers ?? (remaining > 0 ? remaining : 1),
    ),
  ));
  if (dish != null) await store.addDish(meal.id, dish);
}

/// Start a new week with AI: opens the new-plan flow on "Su AI", or says
/// AI is off.
Future<void> generatePlanWithAi(BuildContext context, AppStore store) async {
  if (!store.aiConfigured) {
    showMessage(context, AppStore.aiNotConfiguredMessage);
    return;
  }
  await openNewPlan(context, mode: PlanMode.ai);
}

enum _View { week, day }

/// The active weekly plan: the short week outline ("Savaitė") and one day at
/// a time ("Diena") with a day picker and AI day correction.
class MealPlanScreen extends StatefulWidget {
  final void Function(Meal) onOpenDish;
  const MealPlanScreen({super.key, required this.onOpenDish});

  @override
  State<MealPlanScreen> createState() => _MealPlanScreenState();
}

class _MealPlanScreenState extends State<MealPlanScreen> {
  _View _view = _View.week;
  int? _day;
  String? _planId;

  int _defaultDay(MealPlan plan) {
    final start = DateTime.tryParse(plan.weekStart);
    if (start == null) return 0;
    final diff = DateTime.now().difference(start).inDays;
    return diff >= 0 && diff < 7 ? diff : 0;
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final plan = store.activePlan;
    if (plan == null) return const _EmptyPlan();
    if (_planId != plan.id) {
      _planId = plan.id;
      _day = _defaultDay(plan);
    }
    final day = _day ?? 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Space.s4, Space.s2, Space.s4, 96),
      children: [
        _Header(plan: plan, onRename: () => _rename(context, store, plan)),
        const SizedBox(height: Space.s4),
        SegmentedButton<_View>(
          segments: const [
            ButtonSegment(
                value: _View.week, label: Text('Savaitė'), icon: Icon(Icons.view_agenda_outlined)),
            ButtonSegment(
                value: _View.day, label: Text('Diena'), icon: Icon(Icons.today_outlined)),
          ],
          selected: {_view},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _view = s.first),
        ),
        const SizedBox(height: Space.s4),
        _ProgressBanner(store: store),
        if (_view == _View.week)
          _WeekView(
            store: store,
            plan: plan,
            selected: day,
            onSelect: (d) => setState(() {
              _day = d;
              _view = _View.day;
            }),
          )
        else
          _DayView(
            store: store,
            plan: plan,
            day: day,
            onDay: (d) => setState(() => _day = d),
            onOpenDish: widget.onOpenDish,
          ),
      ],
    );
  }

  Future<void> _rename(BuildContext context, AppStore store, MealPlan plan) async {
    final c = TextEditingController(text: plan.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Plano pavadinimas'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Atšaukti')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Išsaugoti')),
        ],
      ),
    );
    c.dispose();
    if (name != null) await store.renamePlan(name);
  }
}

class _Header extends StatelessWidget {
  final MealPlan plan;
  final VoidCallback onRename;
  const _Header({required this.plan, required this.onRename});

  @override
  Widget build(BuildContext context) {
    final first = dayDate(plan.weekStart, 0);
    final last = dayDate(plan.weekStart, 6);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(plan.name,
                  style: context.text.headlineSmall, overflow: TextOverflow.ellipsis),
              if (first != null && last != null)
                Text('${shortDate(first)} – ${shortDate(last)}',
                    style: context.text.bodySmall),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Pervadinti',
          icon: const Icon(Icons.edit_outlined),
          onPressed: onRename,
        ),
      ],
    );
  }
}

/// "AI kuria dienas po vieną" while days are generated, or the last error
/// with a retry.
class _ProgressBanner extends StatelessWidget {
  final AppStore store;
  const _ProgressBanner({required this.store});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final plan = store.activePlan;
    if (plan == null) return const SizedBox.shrink();
    final planned = [
      for (var d = 0; d < 7; d++)
        if (plan.mealsForDay(d).any((m) => m.dishes.isNotEmpty)) d,
    ];
    final done = planned
        .where((d) => store.dayStatus(d) == DayStatus.ready || store.dayStatus(d) == DayStatus.edited)
        .length;
    final generating =
        [for (var d = 0; d < 7; d++) if (store.dayStatus(d) == DayStatus.generating) d];

    if (generating.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.s4),
        child: StalasCard(
          color: t.saffronSoft,
          border: BorderSide(color: t.saffronInk),
          child: Row(
            children: [
              StatusDot(status: DayStatus.generating, color: t.saffronInk),
              const SizedBox(width: Space.s3),
              Expanded(
                child: Text(
                  'AI kuria ${dayNames[generating.first].toLowerCase()} receptus · '
                  'paruošta $done iš ${planned.length}',
                  style: context.text.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final waiting = planned.where((d) => store.dayStatus(d) == DayStatus.waiting).length;
    final error = store.lastError;
    if (error != null && waiting > 0 && store.aiConfigured && !store.busy) {
      return Padding(
        padding: const EdgeInsets.only(bottom: Space.s4),
        child: StalasCard(
          color: t.tomatoSoft,
          border: BorderSide(color: t.tomato),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nepavyko sukurti dienos', style: context.text.titleSmall?.copyWith(color: t.tomato)),
              const SizedBox(height: Space.s1),
              Text(error, style: context.text.bodySmall?.copyWith(color: t.ink)),
              const SizedBox(height: Space.s3),
              AiButton(
                compact: true,
                label: 'Bandyti dar kartą',
                onPressed: () => store.generateAllDays(),
              ),
            ],
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

/// "Pokalbis apie dieną (4)" — the count shows a chat already has messages.
String _chatLabel(String label, int messages) =>
    messages == 0 ? label : '$label ($messages)';

class _WeekView extends StatelessWidget {
  final AppStore store;
  final MealPlan plan;
  final int selected;
  final ValueChanged<int> onSelect;
  const _WeekView({
    required this.store,
    required this.plan,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final days = [
      for (var d = 0; d < 7; d++)
        WeekOutlineDay(
          d,
          [
            for (final m in plan.mealsForDay(d))
              for (final dish in m.dishes)
                if (dish.isMain) dish.name,
          ],
          store.dayStatus(d),
          kcal: store.dayKcal(d).hasAny ? store.dayKcal(d).perPerson : null,
        ),
    ];
    final waiting = days
        .where((d) => d.dishes.isNotEmpty && d.status == DayStatus.waiting)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WeekOutline(
          days: days,
          weekStart: plan.weekStart,
          selected: null,
          onSelect: onSelect,
        ),
        if (waiting > 0 && store.aiConfigured && !store.aiRunning) ...[
          const SizedBox(height: Space.s2),
          AiButton(
            label: 'Sukurti receptus likusioms dienoms ($waiting)',
            onPressed: () => store.generateAllDays(),
          ),
        ],
        if (store.aiConfigured) ...[
          const SizedBox(height: Space.s2),
          OutlinedButton.icon(
            onPressed: () => openChat(context),
            icon: const Icon(Icons.forum_outlined, size: 18),
            label: Text(_chatLabel('Pokalbis apie savaitę', store.chatMessages().length)),
          ),
        ],
      ],
    );
  }
}

class _DayView extends StatelessWidget {
  final AppStore store;
  final MealPlan plan;
  final int day;
  final ValueChanged<int> onDay;
  final void Function(Meal) onOpenDish;
  const _DayView({
    required this.store,
    required this.plan,
    required this.day,
    required this.onDay,
    required this.onOpenDish,
  });

  @override
  Widget build(BuildContext context) {
    final meals = plan.mealsForDay(day);
    final status = store.dayStatus(day);
    final date = dayDate(plan.weekStart, day);
    final title = date == null ? dayNames[day] : '${dayNames[day]}, ${shortDate(date)}';
    final household = store.household?.memberCount ?? 1;
    final hasDishes = meals.any((m) => m.dishes.isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayPicker(
          selected: day,
          onChanged: onDay,
          weekStart: plan.weekStart,
          statusOf: store.dayStatus,
        ),
        const SizedBox(height: Space.s6),
        Row(
          children: [
            Expanded(child: Text(title, style: context.text.titleLarge)),
            StatusBadge(status: status),
          ],
        ),
        if (hasDishes) ...[
          const SizedBox(height: Space.s1),
          DayKcalLine(kcal: store.dayKcal(day)),
        ],
        const SizedBox(height: Space.s3),
        if (store.aiConfigured)
          Wrap(
            spacing: Space.s2,
            runSpacing: Space.s2,
            children: [
              if (hasDishes && status == DayStatus.waiting)
                AiButton(
                  label: 'Sukurti dienos receptus',
                  onPressed: store.aiRunning ? null : () => _run(context, () => store.generateDay(day)),
                ),
              AiButton(
                label: 'Koreguoti su AI',
                onPressed: store.aiRunning ? null : () => _correct(context, title),
              ),
              OutlinedButton.icon(
                onPressed: () => openChat(context, day: day),
                icon: const Icon(Icons.forum_outlined, size: 18),
                label: Text(_chatLabel('Pokalbis apie dieną', store.chatMessages(day: day).length)),
              ),
            ],
          ),
        const SizedBox(height: Space.s4),
        if (meals.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s6),
            child: Text('Šiai dienai valgių nėra.',
                textAlign: TextAlign.center, style: context.text.bodySmall),
          ),
        for (final meal in meals) ...[
          _MealTile(
            meal: meal,
            store: store,
            household: household,
            generating: status == DayStatus.generating,
            onOpenDish: onOpenDish,
          ),
          const SizedBox(height: Space.s3),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _addMeal(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Pridėti valgį'),
          ),
        ),
      ],
    );
  }

  Future<void> _correct(BuildContext context, String title) async {
    final text = await showDayAiPanel(context, day: title);
    if (text == null || !context.mounted) return;
    await _run(context, () => store.generateDay(day, instruction: text),
        done: '${dayNames[day]} pakoreguota');
  }

  Future<void> _run(BuildContext context, Future<void> Function() f, {String? done}) async {
    try {
      await f();
      if (done != null && context.mounted) showMessage(context, done);
    } catch (e) {
      if (context.mounted) showMessage(context, AppStore.describeError(e));
    }
  }

  Future<void> _addMeal(BuildContext context) async {
    final type = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Pridėti valgį: ${dayNames[day]}'),
        children: [
          for (final t in mealTypes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(mealTypeLabel(t)),
              ),
            ),
        ],
      ),
    );
    if (type != null) await store.addMeal(day, type);
  }
}

class _MealTile extends StatelessWidget {
  final Meal meal;
  final AppStore store;
  final int household;
  final bool generating;
  final void Function(Meal) onOpenDish;

  const _MealTile({
    required this.meal,
    required this.store,
    required this.household,
    required this.generating,
    required this.onOpenDish,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final cov = store.coverage.analyze(meal, household);
    final onHand = store.household?.onHand ?? const <String>[];
    return StalasCard(
      onTap: () => onOpenDish(meal),
      padding: const EdgeInsets.fromLTRB(Space.s4, Space.s3, Space.s1, Space.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MealLabel(meal.mealType),
              const Spacer(),
              _CoverageChip(covered: cov.covered, household: household),
              PopupMenuButton<String>(
                tooltip: 'Daugiau',
                onSelected: (v) {
                  if (v == 'delete') _confirmDelete(context);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('Pašalinti valgį')),
                ],
              ),
            ],
          ),
          if (meal.dishes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s1),
              child: Text('Patiekalų dar nėra', style: context.text.bodySmall),
            ),
          for (final dish in meal.dishes)
            Padding(
              padding: const EdgeInsets.only(right: Space.s3, bottom: Space.s1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dish.name,
                      style: dish.isMain ? context.text.titleLarge : context.text.titleSmall),
                  Text(_dishMeta(dish, onHand, generating), style: context.text.bodySmall),
                ],
              ),
            ),
          const SizedBox(height: Space.s2),
          Wrap(
            spacing: Space.s2,
            runSpacing: Space.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('Patvirtintas'),
                selected: meal.confirmed,
                side: BorderSide(color: meal.confirmed ? t.herb : t.borderControl),
                onSelected: (v) => store.setMealConfirmed(meal.id, v),
              ),
              TextButton.icon(
                onPressed: () => addDishManually(context, store, meal),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Patiekalas'),
              ),
              if (cov.needsMore && meal.dishes.isNotEmpty && store.aiConfigured)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: t.saffronInk),
                  onPressed: store.aiRunning ? null : () => _generateForRemaining(context),
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: Text('AI likusiems ${cov.remainingCovers}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _dishMeta(Dish dish, List<String> onHand, bool generating) {
    final ings = dish.recipe.ingredients;
    final String base;
    if (ings.isEmpty) {
      base = generating ? 'Receptas kuriamas…' : 'Recepto dar nėra';
    } else {
      final have = ings.where((i) => haveProduct(i.name, onHand)).length;
      base = '${ings.length} produktai · ${dish.recipe.steps.length} žingsniai · turime $have';
    }
    final kcal = dish.kcal;
    return kcal == null ? base : '$base · ${formatKcal(kcal)} kcal/porc.';
  }

  Future<void> _confirmDelete(BuildContext context) async {
    if (meal.dishes.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Pašalinti valgį?'),
          content: Text('Bus pašalinti ir ${meal.dishes.length} patiekalai.'),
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
      if (ok != true) return;
    }
    await store.removeMeal(meal.id);
  }

  Future<void> _generateForRemaining(BuildContext context) async {
    try {
      await store.generateForRemaining(meal);
      if (context.mounted) showMessage(context, 'Suplanuota likusiems');
    } catch (e) {
      if (context.mounted) showMessage(context, AppStore.describeError(e));
    }
  }
}

/// "Dienos kcal: ~2 100 žmogui · 8 400 visai šeimai" under the day title.
class DayKcalLine extends StatelessWidget {
  final DayKcal kcal;
  const DayKcalLine({super.key, required this.kcal});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final String text;
    if (!kcal.hasAny) {
      text = 'Dienos kcal: nenurodyta';
    } else if (kcal.people <= 1) {
      text = 'Dienos kcal: ${formatKcal(kcal.total)}';
    } else {
      text = 'Dienos kcal: ~${formatKcal(kcal.perPerson)} žmogui · '
          '${formatKcal(kcal.total)} visai šeimai';
    }
    final missing = kcal.hasAny && kcal.missing > 0
        ? ' (be kcal: ${kcal.missing} patiek.)'
        : '';
    return Row(
      children: [
        Icon(Icons.local_fire_department_outlined, size: 16, color: t.inkMuted),
        const SizedBox(width: Space.s1),
        Expanded(
          child: Text('$text$missing',
              style: context.text.bodySmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ],
    );
  }
}

class _CoverageChip extends StatelessWidget {
  final int covered;
  final int household;
  const _CoverageChip({required this.covered, required this.household});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final complete = covered >= household && household > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s2, vertical: 2),
      decoration: BoxDecoration(
        color: complete ? t.herbSoft : t.tomatoSoft,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(
        complete ? '$covered / $household žm.' : 'Trūksta: $covered / $household žm.',
        style: context.text.labelMedium?.copyWith(color: complete ? t.herb : t.tomato),
      ),
    );
  }
}

/// No plan yet: a quick manual week always works; AI is optional.
class _EmptyPlan extends StatelessWidget {
  const _EmptyPlan();

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final t = context.tokens;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.s6),
        child: StalasCard(
          padding: const EdgeInsets.all(Space.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.restaurant_menu, size: 40, color: t.herb),
              const SizedBox(height: Space.s3),
              Text('Dar nėra plano',
                  textAlign: TextAlign.center, style: context.text.headlineSmall),
              const SizedBox(height: Space.s2),
              Text(
                'Sukurkite savaitės planą: su AI arba patys įrašykite patiekalus.',
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(color: t.inkMuted),
              ),
              const SizedBox(height: Space.s6),
              if (store.aiConfigured) ...[
                AiButton(
                  label: 'Sugeneruoti su AI',
                  onPressed: store.aiRunning ? null : () => generatePlanWithAi(context, store),
                ),
                const SizedBox(height: Space.s2),
              ],
              FilledButton.icon(
                onPressed: () => store.createManualPlan(),
                icon: const Icon(Icons.add),
                label: const Text('Sukurti planą'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
