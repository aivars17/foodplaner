// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../app.dart';
import '../theme/app_theme.dart';
import '../widgets/stalas.dart';
import 'meal_plan_screen.dart' show showMessage;

/// Open the new-week flow. On success the new plan is the active plan; with
/// AI its days keep being written one by one after this screen closes.
Future<void> openNewPlan(BuildContext context, {PlanMode mode = PlanMode.ai}) =>
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => NewPlanScreen(initialMode: mode),
    ));

/// New week: choose "Su AI" or "Rankiniu būdu"; with AI, say roughly what to
/// include and list the products already at home.
class NewPlanScreen extends StatefulWidget {
  final PlanMode initialMode;
  const NewPlanScreen({super.key, this.initialMode = PlanMode.ai});

  static const suggestions = [
    'Žuvis 2 k. per savaitę',
    'Vegetariška vakarienė',
    'Greiti pusryčiai',
    'Sriuba pietums',
    'Be grybų',
    'Vaikams tinka',
    'Vakarienė iki 30 min.',
    'Pigiau',
  ];

  @override
  State<NewPlanScreen> createState() => _NewPlanScreenState();
}

class _NewPlanScreenState extends State<NewPlanScreen> {
  late PlanMode _mode;
  final _selected = <String>{};
  final _note = TextEditingController();
  List<String>? _pantry;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreProvider.of(context);
    final ai = store.aiConfigured;
    final mode = ai ? _mode : PlanMode.manual;
    final pantry = _pantry ?? store.household?.onHand ?? const <String>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Nauja savaitė')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.s4, Space.s2, Space.s4, Space.s8),
        children: [
          Text('Kaip kursite planą?', style: context.text.headlineSmall),
          const SizedBox(height: Space.s4),
          ModeChoice(
            value: mode,
            aiAvailable: ai,
            onChanged: (m) => setState(() => _mode = m),
          ),
          if (mode == PlanMode.ai) ...[
            const SizedBox(height: Space.s8),
            PreferenceChips(
              suggestions: NewPlanScreen.suggestions,
              selected: _selected,
              note: _note,
              onToggle: (s) => setState(
                  () => _selected.contains(s) ? _selected.remove(s) : _selected.add(s)),
            ),
            const SizedBox(height: Space.s8),
            PantryEditor(
              items: pantry,
              onChanged: (items) {
                setState(() => _pantry = items);
                store.savePantry(items);
              },
            ),
            const SizedBox(height: Space.s8),
            Text(
              'AI pirmiausia sudarys trumpą savaitės planą, o tada sukurs '
              'kiekvienos dienos receptus po vieną.',
              style: context.text.bodySmall,
            ),
            const SizedBox(height: Space.s3),
            store.busy
                ? _Working()
                : AiButton(
                    label: 'Kurti planą su AI',
                    onPressed: store.aiRunning ? null : () => _createWithAi(store),
                  ),
          ] else ...[
            const SizedBox(height: Space.s8),
            Text(
              'Sukursime tuščią savaitę su pusryčiais, pietumis ir vakariene. '
              'Patiekalus įrašysite patys.',
              style: context.text.bodySmall,
            ),
            const SizedBox(height: Space.s3),
            FilledButton.icon(
              onPressed: () async {
                await store.createManualPlan();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.add),
              label: const Text('Kurti tuščią savaitę'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _createWithAi(AppStore store) async {
    final prefs = [
      ..._selected,
      ..._note.text.split(RegExp(r'[,;\n]')).map((e) => e.trim()).where((e) => e.isNotEmpty),
    ];
    try {
      await store.generateWeekOutline(preferences: prefs);
      if (!mounted) return;
      Navigator.pop(context);
      // Days are written one at a time; the plan screen shows each one's
      // status as it changes. Errors land in store.lastError.
      store.generateAllDays();
    } catch (e) {
      if (mounted) showMessage(context, AppStore.describeError(e));
    }
  }
}

class _Working extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(Space.s4),
      decoration: BoxDecoration(
        color: t.saffronSoft,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: t.saffronInk),
      ),
      child: Row(
        children: [
          StatusDot(status: DayStatus.generating, color: t.saffronInk),
          const SizedBox(width: Space.s3),
          Expanded(
            child: Text('Kuriamas trumpas savaitės planas…', style: context.text.bodyMedium),
          ),
        ],
      ),
    );
  }
}
