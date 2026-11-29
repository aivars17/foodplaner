// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../domain/models/dish.dart';
import '../../domain/models/ingredient.dart';
import '../../domain/services/kcal_service.dart';
import '../theme/app_theme.dart';

// Widgets of the "Savaitės stalas" design system (Flutter side). Names follow
// the design system's components: StatusBadge, DayPicker, ModeChoice,
// PreferenceChips, PantryEditor, WeekOutline, MealCard, DayAiPanel.

const dayShort = ['Pr', 'An', 'Tr', 'Kt', 'Pn', 'Še', 'Sk'];
const dayNames = [
  'Pirmadienis',
  'Antradienis',
  'Trečiadienis',
  'Ketvirtadienis',
  'Penktadienis',
  'Šeštadienis',
  'Sekmadienis',
];
const _monthShort = [
  'saus.', 'vas.', 'kov.', 'bal.', 'geg.', 'birž.',
  'liep.', 'rugp.', 'rugs.', 'spal.', 'lapkr.', 'gruod.',
];

/// The date of [day] (0 = Monday) in the week starting at [weekStart].
DateTime? dayDate(String weekStart, int day) {
  final start = DateTime.tryParse(weekStart);
  return start?.add(Duration(days: day));
}

/// "lapkr. 24"
String shortDate(DateTime d) => '${_monthShort[d.month - 1]} ${d.day}';

String mealTypeLabel(String t) => switch (t) {
      'breakfast' => 'Pusryčiai',
      'lunch' => 'Pietūs',
      'dinner' => 'Vakarienė',
      'snack' => 'Užkandis',
      _ => t,
    };

/// Whether [name] is among the products we already have. Matches on a word
/// stem so "Morkos" finds "morka 5 vnt.".
bool haveProduct(String name, List<String> onHand) {
  String stem(String s) {
    final w = s.toLowerCase().trim().split(RegExp(r'\s+')).first;
    return w.length <= 4 ? w : w.substring(0, w.length - 2 < 4 ? 4 : w.length - 2);
  }

  final n = stem(name);
  if (n.length < 3) return false;
  return onHand.any((e) {
    final h = stem(e);
    return h.length >= 3 && (h.startsWith(n) || n.startsWith(h));
  });
}

String formatQty(Ingredient i) {
  final a = i.amount.trim();
  if (a.isEmpty || a == '0') return i.unit;
  return '$a ${i.unit}'.trim();
}

// ---------------------------------------------------------------- buttons

/// The AI button: saffron, spark icon. Use for every action the AI performs.
class AiButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool compact;
  const AiButton({super.key, required this.label, this.onPressed, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: t.saffron,
        foregroundColor: t.onSaffron,
        disabledBackgroundColor: t.saffronSoft,
        disabledForegroundColor: t.inkMuted,
        minimumSize: compact ? const Size(40, 40) : const Size(48, 48),
        padding: EdgeInsets.symmetric(horizontal: compact ? Space.s3 : Space.s4),
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.auto_awesome, size: 18),
      label: Text(label),
    );
  }
}

// ---------------------------------------------------------------- status

/// Status badge: a word AND a shape, never colour alone.
class StatusBadge extends StatelessWidget {
  final DayStatus status;
  const StatusBadge({super.key, required this.status});

  static String label(DayStatus s) => switch (s) {
        DayStatus.ready => 'Paruošta',
        DayStatus.generating => 'Kuriama',
        DayStatus.waiting => 'Laukia',
        DayStatus.edited => 'Pakoreguota',
      };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (bg, fg) = switch (status) {
      DayStatus.ready => (t.herbSoft, t.herb),
      DayStatus.generating || DayStatus.edited => (t.saffronSoft, t.saffronInk),
      DayStatus.waiting => (t.surfaceSunken, t.inkMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s2, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusDot(status: status, color: fg),
          const SizedBox(width: 6),
          Text(label(status).toUpperCase(),
              style: context.text.labelSmall?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// The 8px status mark: filled (ready/edited), ring (waiting), pulsing ring
/// (generating).
class StatusDot extends StatefulWidget {
  final DayStatus status;
  final Color color;
  const StatusDot({super.key, required this.status, required this.color});

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(StatusDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final animate = widget.status == DayStatus.generating;
    if (animate && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!animate && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filled = widget.status == DayStatus.ready || widget.status == DayStatus.edited;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? widget.color : null,
        border: filled ? null : Border.all(color: widget.color, width: 2),
      ),
    );
    if (widget.status != DayStatus.generating || reduce) return dot;
    return ScaleTransition(
      scale: Tween(begin: 1.0, end: 0.6).animate(_c),
      child: dot,
    );
  }
}

// ---------------------------------------------------------------- day picker

/// Seven day cells (Pr–Sk) with the date and a status dot, one row.
class DayPicker extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onChanged;
  final String weekStart;
  final DayStatus Function(int day) statusOf;

  const DayPicker({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.weekStart,
    required this.statusOf,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        for (var d = 0; d < 7; d++) ...[
          if (d > 0) const SizedBox(width: 6),
          Expanded(child: _cell(context, t, d)),
        ],
      ],
    );
  }

  Widget _cell(BuildContext context, StalasTokens t, int d) {
    final on = d == selected;
    final status = statusOf(d);
    final date = dayDate(weekStart, d);
    final fg = on ? t.onHerb : t.ink;
    return Semantics(
      selected: on,
      button: true,
      label: '${dayNames[d]}, ${StatusBadge.label(status)}',
      child: Material(
        color: on ? t.herb : t.surfaceSunken,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          side: BorderSide(color: on ? t.herb : t.borderControl),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(d),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s2 + 2),
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(dayShort[d],
                      style: context.text.titleMedium?.copyWith(color: fg)),
                  Text(date == null ? '' : '${date.day}',
                      style: context.text.bodySmall?.copyWith(
                          color: on ? t.onHerb : t.inkMuted,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(height: 4),
                  StatusDot(
                    status: status,
                    color: on
                        ? t.onHerb
                        : switch (status) {
                            DayStatus.ready => t.herb,
                            DayStatus.waiting => t.inkMuted,
                            _ => t.saffronInk,
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- mode

enum PlanMode { ai, manual }

/// "Su AI" / "Rankiniu būdu" — the first step of a new week.
class ModeChoice extends StatelessWidget {
  final PlanMode value;
  final ValueChanged<PlanMode> onChanged;
  final bool aiAvailable;
  const ModeChoice({
    super.key,
    required this.value,
    required this.onChanged,
    this.aiAvailable = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _option(context, PlanMode.ai, Icons.auto_awesome, 'Su AI',
            aiAvailable
                ? 'Nurodote pageidavimus ir turimus produktus — AI sudaro savaitę ir kiekvieną dieną.'
                : 'AI neįjungtas. Įjunkite jį Nustatymuose.'),
        const SizedBox(height: Space.s3),
        _option(context, PlanMode.manual, Icons.back_hand_outlined, 'Rankiniu būdu',
            'Patys įrašote patiekalus kiekvienai dienai. AI galite pasitelkti bet kada vėliau.'),
      ],
    );
  }

  Widget _option(BuildContext context, PlanMode mode, IconData icon, String title,
      String desc) {
    final t = context.tokens;
    final on = value == mode;
    final enabled = mode == PlanMode.manual || aiAvailable;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      child: Material(
        color: t.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: BorderSide(color: on ? t.herb : t.borderControl, width: on ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? () => onChanged(mode) : null,
          child: Opacity(
            opacity: enabled ? 1 : .55,
            child: Padding(
              padding: const EdgeInsets.all(Space.s4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: mode == PlanMode.ai ? t.saffron : t.surfaceSunken,
                      borderRadius: BorderRadius.circular(Radii.md),
                    ),
                    child: Icon(icon,
                        size: 20, color: mode == PlanMode.ai ? t.onSaffron : t.ink),
                  ),
                  const SizedBox(width: Space.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: context.text.titleLarge),
                        const SizedBox(height: 2),
                        Text(desc, style: context.text.bodySmall),
                      ],
                    ),
                  ),
                  if (on) Icon(Icons.check_circle, color: t.herb),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- chips

/// "Ką norėtumėte įtraukti?" — tappable suggestions plus free text.
class PreferenceChips extends StatelessWidget {
  final List<String> suggestions;
  final Set<String> selected;
  final ValueChanged<String> onToggle;
  final TextEditingController note;

  const PreferenceChips({
    super.key,
    required this.suggestions,
    required this.selected,
    required this.onToggle,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ką norėtumėte įtraukti?', style: context.text.titleSmall),
        const SizedBox(height: Space.s2),
        Wrap(
          spacing: Space.s2,
          runSpacing: Space.s2,
          children: [
            for (final s in suggestions)
              FilterChip(
                label: Text(s),
                selected: selected.contains(s),
                showCheckmark: true,
                avatar: selected.contains(s)
                    ? null
                    : Icon(Icons.add, size: 16, color: t.ink),
                side: BorderSide(
                    color: selected.contains(s) ? t.herb : t.borderControl),
                labelStyle: context.text.labelMedium?.copyWith(
                    color: selected.contains(s) ? t.herb : t.ink),
                onSelected: (_) => onToggle(s),
              ),
          ],
        ),
        const SizedBox(height: Space.s3),
        TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Pvz.: žuvis du kartus, be grybų, vakarienė iki 30 min.',
          ),
        ),
      ],
    );
  }
}

/// "Produktai, kuriuos jau turime" — chips with amounts, add and remove.
class PantryEditor extends StatefulWidget {
  final List<String> items;
  final ValueChanged<List<String>> onChanged;
  const PantryEditor({super.key, required this.items, required this.onChanged});

  @override
  State<PantryEditor> createState() => _PantryEditorState();
}

class _PantryEditorState extends State<PantryEditor> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _add() {
    final parts = _c.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (parts.isEmpty) return;
    widget.onChanged([...widget.items, ...parts]);
    _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Produktai, kuriuos jau turime', style: context.text.titleSmall),
        const SizedBox(height: 2),
        Text('AI juos naudos pirmiausia, o receptuose jie bus pažymėti „Turime“.',
            style: context.text.bodySmall),
        const SizedBox(height: Space.s2),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(Space.s2),
          decoration: BoxDecoration(
            color: t.surfaceSunken,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: widget.items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(Space.s1),
                  child: Text('Dar nieko neįrašyta.', style: context.text.bodySmall),
                )
              : Wrap(
                  spacing: Space.s2,
                  runSpacing: Space.s2,
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      InputChip(
                        label: Text(widget.items[i]),
                        backgroundColor: t.herbSoft,
                        side: BorderSide.none,
                        labelStyle: context.text.labelMedium,
                        deleteIcon: Icon(Icons.close, size: 16, color: t.inkMuted),
                        deleteButtonTooltipMessage: 'Pašalinti ${widget.items[i]}',
                        onDeleted: () => widget.onChanged(
                            [...widget.items]..removeAt(i)),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: Space.s2),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _c,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _add(),
                decoration: const InputDecoration(
                    hintText: 'Produktas ir kiekis, pvz. ryžiai 1 kg'),
              ),
            ),
            const SizedBox(width: Space.s2),
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Pridėti'),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- week

class WeekOutlineDay {
  final int day;
  final List<String> dishes;
  final DayStatus status;

  /// kcal per person for the day, when any dish has kcal.
  final int? kcal;
  const WeekOutlineDay(this.day, this.dishes, this.status, {this.kcal});
}

/// The short week plan: a row per day with its dishes and status.
class WeekOutline extends StatelessWidget {
  final List<WeekOutlineDay> days;
  final String weekStart;
  final int? selected;
  final ValueChanged<int> onSelect;
  const WeekOutline({
    super.key,
    required this.days,
    required this.weekStart,
    required this.onSelect,
    this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      children: [
        for (final d in days) ...[
          Material(
            color: selected == d.day ? t.herbSoft : t.surfaceRaised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Radii.md),
              side: BorderSide(color: selected == d.day ? t.herb : t.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onSelect(d.day),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.s4, vertical: Space.s3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 92,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(dayNames[d.day], style: context.text.titleSmall,
                              overflow: TextOverflow.ellipsis),
                          if (dayDate(weekStart, d.day) case final date?)
                            Text(shortDate(date), style: context.text.bodySmall),
                          if (d.kcal case final kcal?)
                            Text('${formatKcal(kcal)} kcal',
                                style: context.text.bodySmall?.copyWith(
                                    fontFeatures: const [FontFeature.tabularFigures()])),
                        ],
                      ),
                    ),
                    const SizedBox(width: Space.s3),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: d.dishes.isEmpty
                            ? Text('—', style: context.text.bodyMedium
                                ?.copyWith(color: t.inkMuted))
                            : Text(d.dishes.join(' · '),
                                style: context.text.bodyMedium),
                      ),
                    ),
                    const SizedBox(width: Space.s2),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: StatusBadge(status: d.status),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: Space.s2),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- cards

/// A raised card with the design system's radius and single shadow.
class StalasCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final BorderSide? border;
  const StalasCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.s4),
    this.onTap,
    this.color,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.lg),
        boxShadow: border == null ? t.shadowCard : null,
      ),
      child: Material(
        color: color ?? t.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: border ?? BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Uppercase meal-type label in herb (PUSRYČIAI, PIETŪS, VAKARIENĖ).
class MealLabel extends StatelessWidget {
  final String mealType;
  const MealLabel(this.mealType, {super.key});

  @override
  Widget build(BuildContext context) => Text(
        mealTypeLabel(mealType).toUpperCase(),
        style: context.text.labelSmall?.copyWith(color: context.tokens.herb),
      );
}

/// A dish with its products (amounts, "Turime" marks) and cooking steps.
class MealCard extends StatelessWidget {
  final Dish dish;
  final String? mealType;
  final List<String> onHand;
  final Widget? trailing;
  const MealCard({
    super.key,
    required this.dish,
    required this.onHand,
    this.mealType,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ings = dish.recipe.ingredients;
    final have = ings.where((i) => haveProduct(i.name, onHand)).length;
    return StalasCard(
      padding: const EdgeInsets.fromLTRB(Space.s4, Space.s4, Space.s4, Space.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (mealType != null) MealLabel(mealType!),
              if (mealType != null && !dish.isMain) const SizedBox(width: Space.s2),
              if (!dish.isMain)
                Text('PRIEDAS',
                    style: context.text.labelSmall?.copyWith(color: t.inkMuted)),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: Space.s1),
          Text(dish.name, style: context.text.headlineSmall),
          const SizedBox(height: Space.s2),
          Wrap(
            spacing: Space.s4,
            runSpacing: Space.s1,
            children: [
              _meta(context, Icons.people_outline, '${dish.covers} porc.'),
              if (dish.kcal case final kcal?)
                _meta(
                  context,
                  Icons.local_fire_department_outlined,
                  dish.covers > 1
                      ? '${formatKcal(kcal)} kcal/porc. · ${formatKcal(kcal * dish.covers)} viso'
                      : '${formatKcal(kcal)} kcal/porc.',
                ),
              if (ings.isNotEmpty)
                _meta(context, Icons.kitchen_outlined, 'Turime $have iš ${ings.length}'),
            ],
          ),
          const SizedBox(height: Space.s4),
          Text('Produktai', style: context.text.titleLarge),
          const SizedBox(height: Space.s1),
          if (ings.isEmpty)
            Text('Produktų dar nėra.', style: context.text.bodySmall)
          else
            for (final i in ings) _IngredientRow(ingredient: i, have: haveProduct(i.name, onHand)),
          const SizedBox(height: Space.s4),
          Text('Kaip gaminti', style: context.text.titleLarge),
          const SizedBox(height: Space.s2),
          if (dish.recipe.steps.isEmpty)
            Text('Žingsnių dar nėra.', style: context.text.bodySmall)
          else
            for (var i = 0; i < dish.recipe.steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.s2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}.',
                          style: context.text.titleSmall?.copyWith(color: t.herb)),
                    ),
                    Expanded(child: Text(dish.recipe.steps[i], style: context.text.bodyMedium)),
                  ],
                ),
              ),
          if (dish.notes != null && dish.notes!.trim().isNotEmpty) ...[
            const SizedBox(height: Space.s2),
            Text(dish.notes!, style: context.text.bodySmall),
          ],
        ],
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: context.tokens.inkMuted),
          const SizedBox(width: Space.s1),
          Text(text, style: context.text.bodySmall),
        ],
      );
}

class _IngredientRow extends StatelessWidget {
  final Ingredient ingredient;
  final bool have;
  const _IngredientRow({required this.ingredient, required this.have});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: Space.s2),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.line))),
      child: Row(
        children: [
          Expanded(child: Text(ingredient.name, style: context.text.titleSmall)),
          if (have)
            Container(
              margin: const EdgeInsets.only(right: Space.s2),
              padding: const EdgeInsets.symmetric(horizontal: Space.s2, vertical: 2),
              decoration: BoxDecoration(
                  color: t.herbSoft, borderRadius: BorderRadius.circular(Radii.sm)),
              child: Text('TURIME', style: context.text.labelSmall?.copyWith(color: t.herb)),
            ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(formatQty(ingredient),
                textAlign: TextAlign.right,
                style: context.text.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- AI panel

/// Opens the day correction panel as a bottom sheet. Returns the text the
/// user asked for, or null when cancelled.
Future<String?> showDayAiPanel(BuildContext context, {required String day}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.tokens.saffronSoft,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: DayAiPanel(day: day),
    ),
  );
}

/// The day correction: quick suggestions, free text, "Perkurti dieną".
/// Changes only this day.
class DayAiPanel extends StatefulWidget {
  final String day;
  final List<String> suggestions;
  const DayAiPanel({
    super.key,
    required this.day,
    this.suggestions = const [
      'Vegetariška vakarienė',
      'Greitesni pietūs',
      'Pakeisti pusryčius',
      'Panaudoti tai, ką turime',
      'Lengvesnė diena',
    ],
  });

  @override
  State<DayAiPanel> createState() => _DayAiPanelState();
}

class _DayAiPanelState extends State<DayAiPanel> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.s4, 0, Space.s4, Space.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.s2, vertical: 2),
                  decoration: BoxDecoration(
                      color: t.saffron, borderRadius: BorderRadius.circular(Radii.sm)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.auto_awesome, size: 14, color: t.onSaffron),
                    const SizedBox(width: Space.s1),
                    Text('AI KOREKCIJA',
                        style: context.text.labelSmall?.copyWith(color: t.onSaffron)),
                  ]),
                ),
                const SizedBox(width: Space.s3),
                Expanded(child: Text(widget.day, style: context.text.titleLarge)),
              ],
            ),
            const SizedBox(height: Space.s2),
            Text('Keičiama tik ši diena. Kitos dienos lieka nepakeistos.',
                style: context.text.bodySmall),
            const SizedBox(height: Space.s4),
            Wrap(
              spacing: Space.s2,
              runSpacing: Space.s2,
              children: [
                for (final s in widget.suggestions)
                  ActionChip(
                    label: Text(s),
                    backgroundColor: t.surfaceRaised,
                    side: BorderSide(color: t.saffronInk),
                    labelStyle: context.text.labelMedium?.copyWith(color: t.saffronInk),
                    onPressed: () => setState(() {
                      _c.text = _c.text.trim().isEmpty ? s : '${_c.text.trim()}; $s';
                    }),
                  ),
              ],
            ),
            const SizedBox(height: Space.s3),
            TextField(
              controller: _c,
              minLines: 3,
              maxLines: 5,
              autofocus: false,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                fillColor: t.surfaceRaised,
                hintText:
                    'Ką pakeisti? Pvz.: vakarienę padaryti vegetarišką, panaudoti likusią vištieną.',
              ),
            ),
            const SizedBox(height: Space.s4),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: Space.s2,
              runSpacing: Space.s2,
              children: [
                TextButton(
                    onPressed: () => Navigator.pop(context), child: const Text('Atšaukti')),
                AiButton(
                  label: 'Perkurti dieną',
                  onPressed: _c.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, _c.text.trim()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
