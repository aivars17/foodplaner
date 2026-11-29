// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../domain/models/dish.dart';
import '../../domain/models/ingredient.dart';

/// Store categories offered for ingredients (matches the PromptBuilder set).
const storeCategories = [
  'Daržovės',
  'Mėsos',
  'Saldyklevė',
  'Drovė / Prieskoniai',
  'Kita',
];

/// Creates or edits a [Dish] by hand. Pops with the resulting [Dish] on save,
/// or `null` when cancelled; the caller persists it via the AppStore.
class DishEditorScreen extends StatefulWidget {
  /// The dish to edit, or null to create a new one.
  final Dish? dish;

  /// Id to use for a new dish.
  final String newId;

  /// Default `covers` for a new dish (e.g. the remaining people in a slot).
  final int defaultCovers;

  const DishEditorScreen({
    super.key,
    this.dish,
    required this.newId,
    this.defaultCovers = 1,
  });

  @override
  State<DishEditorScreen> createState() => _DishEditorScreenState();
}

class _IngredientRow {
  final TextEditingController amount;
  final TextEditingController unit;
  final TextEditingController name;
  String category;

  _IngredientRow({String amount = '', String unit = '', String name = '', String? category})
      : amount = TextEditingController(text: amount),
        unit = TextEditingController(text: unit),
        name = TextEditingController(text: name),
        category = storeCategories.contains(category) ? category! : 'Kita';

  void dispose() {
    amount.dispose();
    unit.dispose();
    name.dispose();
  }
}

class _DishEditorScreenState extends State<DishEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _covers;
  late final TextEditingController _kcal;
  late final TextEditingController _notes;
  late String _kind;
  final _ingredients = <_IngredientRow>[];
  final _steps = <TextEditingController>[];

  bool get _isNew => widget.dish == null;

  @override
  void initState() {
    super.initState();
    final d = widget.dish;
    _name = TextEditingController(text: d?.name ?? '');
    _covers = TextEditingController(
        text: '${d?.covers ?? (widget.defaultCovers > 0 ? widget.defaultCovers : 1)}');
    _kcal = TextEditingController(text: d?.kcal == null ? '' : '${d!.kcal}');
    _notes = TextEditingController(text: d?.notes ?? '');
    _kind = d?.kind == 'side' ? 'side' : 'main';
    for (final i in d?.recipe.ingredients ?? const <Ingredient>[]) {
      _ingredients.add(_IngredientRow(
          amount: i.amount, unit: i.unit, name: i.name, category: i.storeCategory));
    }
    for (final s in d?.recipe.steps ?? const <String>[]) {
      _steps.add(TextEditingController(text: s));
    }
    if (_ingredients.isEmpty) _ingredients.add(_IngredientRow(unit: 'g'));
    if (_steps.isEmpty) _steps.add(TextEditingController());
  }

  @override
  void dispose() {
    _name.dispose();
    _covers.dispose();
    _kcal.dispose();
    _notes.dispose();
    for (final r in _ingredients) {
      r.dispose();
    }
    for (final c in _steps) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final ingredients = [
      for (final r in _ingredients)
        if (r.name.text.trim().isNotEmpty)
          Ingredient(
            name: r.name.text.trim(),
            amount: r.amount.text.trim().isEmpty ? '1' : r.amount.text.trim(),
            unit: r.unit.text.trim().isEmpty ? 'vnt.' : r.unit.text.trim(),
            storeCategory: r.category,
          ),
    ];
    final steps = [
      for (final c in _steps)
        if (c.text.trim().isNotEmpty) c.text.trim(),
    ];
    final notes = _notes.text.trim();
    final dish = Dish(
      id: widget.dish?.id ?? widget.newId,
      name: _name.text.trim(),
      kind: _kind,
      covers: int.tryParse(_covers.text.trim()) ?? 1,
      recipe: Recipe(ingredients: ingredients, steps: steps),
      notes: notes.isEmpty ? null : notes,
      kcal: Dish.parseKcal(_kcal.text),
      updatedAt: DateTime.now().toUtc().toIso8601String(),
      version: (widget.dish?.version ?? 0) + 1,
    );
    Navigator.of(context).pop(dish);
  }

  @override
  Widget build(BuildContext context) {
    final bold = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Naujas patiekalas' : 'Redaguoti patiekalą'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Išsaugoti')),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            TextFormField(
              controller: _name,
              autofocus: _isNew,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Pavadinimas'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Įveskite pavadinimą' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _kind,
                    decoration: const InputDecoration(labelText: 'Tipas'),
                    items: const [
                      DropdownMenuItem(value: 'main', child: Text('Pagrindinis')),
                      DropdownMenuItem(value: 'side', child: Text('Garnyras / priedas')),
                    ],
                    onChanged: (v) => setState(() => _kind = v ?? 'main'),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 110,
                  child: TextFormField(
                    controller: _covers,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Žmonėms'),
                    validator: (v) {
                      final n = int.tryParse(v?.trim() ?? '');
                      return (n == null || n < 1) ? '≥ 1' : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _kcal,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'kcal vienai porcijai (nebūtina)',
                helperText: 'Dienos suma skaičiuojama: kcal × žmonių skaičius',
              ),
              validator: (v) {
                final text = v?.trim() ?? '';
                if (text.isEmpty) return null;
                return Dish.parseKcal(text) == null ? 'Įveskite skaičių, pvz. 450' : null;
              },
            ),
            const SizedBox(height: 20),
            Text('Ingredientai', style: bold),
            const SizedBox(height: 8),
            for (var i = 0; i < _ingredients.length; i++) _ingredientRow(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _ingredients.add(_IngredientRow(unit: 'g'))),
                icon: const Icon(Icons.add),
                label: const Text('Pridėti ingredientą'),
              ),
            ),
            const SizedBox(height: 12),
            Text('Ruošimo žingsniai', style: bold),
            const SizedBox(height: 8),
            for (var i = 0; i < _steps.length; i++) _stepRow(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _steps.add(TextEditingController())),
                icon: const Icon(Icons.add),
                label: const Text('Pridėti žingsnį'),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'Pastabos (nebūtina)'),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.save),
              label: const Text('Išsaugoti'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ingredientRow(int i) {
    final r = _ingredients[i];
    return Card(
      key: ObjectKey(r),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 5,
                  child: TextField(
                    controller: r.name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Ingredientas'),
                  ),
                ),
                IconButton(
                  tooltip: 'Pašalinti',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() {
                    _ingredients.removeAt(i).dispose();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: r.amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Kiekis'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: r.unit,
                      decoration: const InputDecoration(labelText: 'Vnt.'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 4,
                    child: DropdownButtonFormField<String>(
                      initialValue: r.category,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Skyrius'),
                      items: [
                        for (final c in storeCategories)
                          DropdownMenuItem(
                              value: c, child: Text(c, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => r.category = v ?? 'Kita'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepRow(int i) {
    return Padding(
      key: ObjectKey(_steps[i]),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12, right: 8),
            child: Text('${i + 1}.'),
          ),
          Expanded(
            child: TextField(
              controller: _steps[i],
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Žingsnio aprašymas'),
            ),
          ),
          IconButton(
            tooltip: 'Aukštyn',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_upward),
            onPressed: i == 0
                ? null
                : () => setState(() {
                      final c = _steps.removeAt(i);
                      _steps.insert(i - 1, c);
                    }),
          ),
          IconButton(
            tooltip: 'Žemyn',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_downward),
            onPressed: i == _steps.length - 1
                ? null
                : () => setState(() {
                      final c = _steps.removeAt(i);
                      _steps.insert(i + 1, c);
                    }),
          ),
          IconButton(
            tooltip: 'Pašalinti',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
            onPressed: () => setState(() => _steps.removeAt(i).dispose()),
          ),
        ],
      ),
    );
  }
}
