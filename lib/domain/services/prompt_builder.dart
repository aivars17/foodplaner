import '../models/chat.dart';
import '../models/dish.dart';
import '../models/household.dart';
import '../models/ingredient.dart';
import '../models/meal_plan.dart';

/// A system+user prompt pair ready to send to Ollama.
class Prompt {
  final String system;
  final String user;
  final bool json;

  /// Optional JSON schema of the expected answer. Claude gets it as
  /// structured outputs (`output_config.format`) and Ollama as `format`, so
  /// the reply always has this shape instead of "JSON, hopefully".
  final Map<String, dynamic>? schema;

  const Prompt({
    required this.system,
    required this.user,
    this.json = true,
    this.schema,
  });
}

/// Builds structured prompts that ask Ollama to return JSON. The model is
/// configured with `format: json`, so we ask for strict JSON shapes.
class PromptBuilder {
  const PromptBuilder();

  static const _mealTypes = ['breakfast', 'lunch', 'dinner', 'snack'];

  String _dietaryLine(HouseholdSettings s) {
    final diet = <String>{...s.dietary};
    for (final m in s.members) {
      diet.addAll(m.dietary);
    }
    if (diet.isEmpty) return 'Jokių dietos apribojimų.';
    return 'Dietos apribojimai: ${diet.join(", ")}.';
  }

  /// Generate a full week plan.
  Prompt mealPlan({
    required HouseholdSettings settings,
    int days = 7,
    List<String> mealTypes = _mealTypes,
  }) {
    final mealTypeText = mealTypes.join(", ");
    final onHand = settings.onHand.isEmpty
        ? 'nėra'
        : settings.onHand.join(', ');

    final system = [
      'Tu — profesionalus mitybos planuotojas. Atsakink TIK vienu galiojančiu JSON objektu.',
      'JSON struktūra:',
      r'{"meals":[{"dayOfWeek":0,"mealType":"dinner","dishes":[{"kind":"main|side","name":"","covers":4,"kcal":450,"recipe":{"ingredients":[{"name":"","amount":"","unit":"","storeCategory":""}],"steps":[""]}],"notes":""}]}]}',
      'Taisyklės:',
      '- dayOfWeek: 0=pradžia (pvz. pirmadienis) ... ${days - 1}.',
      '- Kiekvienam valgio laikui duok 1 pagrindinį patiekalą (kind="main") ir 2 garnyrų variantus (kind="side").',
      '- kiekvieno patiekalo "covers" = ${settings.defaultServings} (males).',
      '- ingredientų unit naudoju: "g", "kg", "ml", "l", "tsk.", "vnt.", "sv.".',
      '- "storeCategory" vienas iš: "Daržovės","Mėsos","Saldyklevė","Drovė / Prieskoniai","Kita".',
      '- "steps" — aiškūs, trumpi ruošimo žingsniai lietuviškai.',
      _kcalRule,
    ].join('\n');

    final user = [
      'Sukurk $days dienų savaitės mitybos planą.',
      'Valgio laikai: $mealTypeText.',
      'Šeimos narių skaičius: ${settings.memberCount}.',
      'Numatytos porcijos: ${settings.defaultServings}.',
      _dietaryLine(settings),
      'Jau turimi ingredientai (nesudėk jų, jei tinka): $onHand.',
      'Atsakymą sukurk tik JSON. Nebeparašyk nieko daugiau.',
    ].join('\n');

    return Prompt(system: system, user: user, json: true);
  }

  /// Step 1 of the AI flow: a SHORT week outline — dish names only, no
  /// recipes — so the user sees the whole week fast. Each day is detailed
  /// afterwards with [dayDetails].
  Prompt weekOutline({
    required HouseholdSettings settings,
    List<String> preferences = const [],
    int days = 7,
    List<String> mealTypes = _mealTypes,
  }) {
    final system = [
      'Tu — profesionalus mitybos planuotojas. Atsakyk TIK vienu galiojančiu JSON objektu.',
      'JSON struktūra:',
      r'{"days":[{"dayOfWeek":0,"meals":[{"mealType":"breakfast","name":""}]}]}',
      'Taisyklės:',
      '- dayOfWeek: 0=pirmadienis ... ${days - 1}.',
      '- Kiekvienai dienai po vieną patiekalą kiekvienam valgio laikui: ${mealTypes.join(", ")}.',
      '- "mealType" — tiksliai vienas iš: ${mealTypes.join(", ")} (angliškai, neversk).',
      '- "name" — tik trumpas patiekalo pavadinimas lietuviškai (2–5 žodžiai), be recepto.',
      '- Patiekalai savaitėje neturi kartotis.',
    ].join('\n');
    final user = [
      'Sudaryk trumpą $days dienų savaitės planą.',
      'Šeimos narių skaičius: ${settings.memberCount}.',
      _dietaryLine(settings),
      _preferencesLine(preferences),
      _onHandLine(settings),
      'Atsakymą pateik tik JSON.',
    ].join('\n');
    return Prompt(
        system: system, user: user, json: true, schema: outlineSchema(mealTypes));
  }

  /// Step 2: full recipes for ONE day. [planned] maps mealType → the dish
  /// name from the outline. With [instruction] this is the day correction
  /// ("vakarienę padaryti vegetarišką"): only this day changes.
  Prompt dayDetails({
    required HouseholdSettings settings,
    required int dayOfWeek,
    required Map<String, String> planned,
    List<String> preferences = const [],
    List<String> avoid = const [],
    String? instruction,
  }) {
    final covers = settings.memberCount;
    // The keys the app matches the answer against: the planned slots plus the
    // standard ones, so a correction may add e.g. a snack.
    final mealTypes = {...planned.keys, ..._mealTypes}.toList();
    final system = [
      'Tu — profesionalus mitybos planuotojas. Atsakyk TIK vienu galiojančiu JSON objektu.',
      'JSON struktūra:',
      r'{"meals":[{"mealType":"dinner","dishes":[{"kind":"main","name":"","covers":1,"kcal":450,"recipe":{"ingredients":[{"name":"","amount":"","unit":"","storeCategory":""}],"steps":[""]},"notes":""}]}]}',
      'Taisyklės:',
      '- Kiekvienam valgio laikui vienas pagrindinis patiekalas (kind="main"), covers=$covers.',
      '- Kiekvienas ingredientas su kiekiu: amount — skaičius, unit vienas iš "g","kg","ml","l","a. š.","v. š.","vnt.","skilt.". Prieskoniams galima amount="" ir unit="pagal skonį".',
      '- "storeCategory" vienas iš: "Daržovės","Mėsa ir žuvis","Pieno produktai","Kruopos ir makaronai","Prieskoniai","Kita".',
      '- "steps" — numeruoti nereikia; vienas veiksmas žingsnyje, liepiamąja nuosaka lietuviškai.',
      '- "mealType" — tiksliai vienas iš: ${mealTypes.join(", ")} (angliškai, kaip užklausoje; neversk į lietuvių kalbą).',
      _kcalRule,
    ].join('\n');
    final plannedLines = [
      for (final e in planned.entries) '- ${e.key}: ${e.value}',
    ];
    final user = [
      'Diena: ${_dayName(dayOfWeek)}.',
      if (instruction == null || instruction.trim().isEmpty) ...[
        'Parašyk pilnus receptus šiems suplanuotiems patiekalams:',
        ...plannedLines,
      ] else ...[
        'Dabartiniai šios dienos patiekalai:',
        ...plannedLines,
        'Vartotojo prašoma korekcija: ${instruction.trim()}',
        'Pakeisk tik tai, ko prašoma; kitus patiekalus palik. Grąžink visus šios dienos valgius su pilnais receptais.',
      ],
      'Šeimos narių skaičius: $covers.',
      _dietaryLine(settings),
      _preferencesLine(preferences),
      _onHandLine(settings),
      if (avoid.isNotEmpty)
        'Kitomis savaitės dienomis jau suplanuota — nekartok šių patiekalų: ${avoid.join(", ")}.',
      'Atsakymą pateik tik JSON.',
    ].join('\n');
    return Prompt(
        system: system, user: user, json: true, schema: daySchema(mealTypes));
  }

  /// Same wording everywhere a dish is written, so kcal always means one
  /// portion (the app multiplies by "covers" for the family).
  static const _kcalRule =
      '- "kcal" — VIENOS porcijos kalorijos (kcal), apytikslis sveikas skaičius pagal ingredientų kiekius.';

  // --- JSON schemas (structured outputs) ---

  static const units = [
    'g', 'kg', 'ml', 'l', 'a. š.', 'v. š.', 'vnt.', 'skilt.', 'pagal skonį'
  ];
  static const storeCategories = [
    'Daržovės', 'Mėsa ir žuvis', 'Pieno produktai', 'Kruopos ir makaronai',
    'Prieskoniai', 'Kita'
  ];

  static const Map<String, dynamic> _str = {'type': 'string'};

  static Map<String, dynamic> _enum(List<String> values) =>
      {'type': 'string', 'enum': values};

  static Map<String, dynamic> _arr(Map<String, dynamic> items) =>
      {'type': 'array', 'items': items};

  /// Every property required and no extra keys, as structured outputs expect.
  static Map<String, dynamic> _obj(Map<String, dynamic> props) => {
        'type': 'object',
        'properties': props,
        'required': props.keys.toList(),
        'additionalProperties': false,
      };

  /// Shape of [weekOutline]'s answer.
  static Map<String, dynamic> outlineSchema(List<String> mealTypes) => _obj({
        'days': _arr(_obj({
          'dayOfWeek': {'type': 'integer'},
          'meals': _arr(_obj({
            'mealType': _enum(mealTypes),
            'name': _str,
          })),
        })),
      });

  /// Shape of [dayDetails]' answer.
  static Map<String, dynamic> daySchema(List<String> mealTypes) => _obj({
        'meals': _arr(_obj({
          'mealType': _enum(mealTypes),
          'dishes': _arr(_obj({
            'kind': _enum(const ['main', 'side']),
            'name': _str,
            'covers': {'type': 'integer'},
            'kcal': {'type': 'integer'},
            'recipe': _obj({
              'ingredients': _arr(_obj({
                'name': _str,
                'amount': _str,
                'unit': _enum(units),
                'storeCategory': _enum(storeCategories),
              })),
              'steps': _arr(_str),
            }),
            'notes': _str,
          })),
        })),
      });

  String _preferencesLine(List<String> preferences) => preferences.isEmpty
      ? 'Ypatingų pageidavimų nėra.'
      : 'Pageidavimai savaitei: ${preferences.join("; ")}.';

  String _onHandLine(HouseholdSettings s) => s.onHand.isEmpty
      ? 'Namuose jau turimų produktų nenurodyta.'
      : 'Namuose jau turime (naudok pirmiausia): ${s.onHand.join(", ")}.';

  /// Generate a single dish for the remaining family members of a slot.
  Prompt dishForRemaining({
    required HouseholdSettings settings,
    required int dayOfWeek,
    required String mealType,
    required int covers,
  }) {
    final system = [
      'Tu — profesionalus virtuvės patarėjas. Atsakink TIK vienu galiojančiu JSON objektu.',
      'Struktūra: {"kind":"main","name":"","covers":$covers,"kcal":450,"recipe":{"ingredients":[{"name":"","amount":"","unit":"","storeCategory":""}],"steps":[""]},"notes":""}.',
      '- "covers" turi būti $covers.',
      '- ingredientų unit: "g","kg","ml","l","tsk.","vnt.","sv.".',
      '- "steps" — aiškūs ruošimo žingsniai lietuviškai.',
      _kcalRule,
    ].join('\n');

    final user = [
      'Sukurk $covers žmonių $mealType patiekalą ${_dayName(dayOfWeek)}.',
      'Šeima: ${settings.memberCount} žmonės. Numatyta: ${settings.defaultServings}.',
      _dietaryLine(settings),
      'Jau turimi: ${settings.onHand.isEmpty ? "nėra" : settings.onHand.join(", ")}.',
      'Atsakymą sukurk tik JSON.',
    ].join('\n');

    return Prompt(system: system, user: user, json: true);
  }

  /// Generate extra side-dish variants for a main dish.
  Prompt sideVariants({required String mainName, int count = 2}) {
    final system = [
      'Atsakink TIK vienu galiojančiu JSON masyvu.',
      'Kiekvienas elementas: {"kind":"side","name":"","covers":1,"kcal":150,"recipe":{"ingredients":[{"name":"","amount":"","unit":"","storeCategory":""}],"steps":[""]}}.',
    ].join('\n');
    final user = [
      'Sugeneruok $count skirtingų garnyrų variantų patiekalui: "$mainName".',
      'Kiekvienas garnyras — savarankiškas patiekalas su pilnu ingredientų sąrašu ir žingsniais.',
      'Atsakymą sukurk tik JSON masyvą.',
    ].join('\n');
    return Prompt(system: system, user: user, json: true);
  }

  /// Build a cooking schedule that sequences dishes to minimize total time.
  Prompt cookingSchedule(List<String> dishNames) {
    final system = [
      'Atsakink TIK vienu JSON objektu: {"schedule":[{"startMinutes":0,"dish":"","action":""}]}',
      '- "startMinutes" — minutes nuo pradžios, kada pradėti; "action" — trumpa instrukcija.',
    ].join('\n');
    final user = [
      'Sudėk šiuos patiekalus optimalią ruošimo eilę (kad bendras laikas būtų kuo mažesnis, krosnys nenaudotų vienu metu):',
      for (var i = 0; i < dishNames.length; i++) '${i + 1}. ${dishNames[i]}',
      'Atsakymą sukurk tik JSON.',
    ].join('\n');
    return Prompt(system: system, user: user, json: true);
  }

  /// The AI chat about the whole week ([day] null) or one day. The plan,
  /// the household and the conversation so far go into one request, so it
  /// works the same on Ollama, the relay and Claude. The answer is a reply
  /// plus optional per-day changes the user can apply with one tap.
  Prompt chat({
    required HouseholdSettings settings,
    required MealPlan plan,
    int? day,
    List<ChatMessage> history = const [],
    required String message,
  }) {
    final scope = day == null
        ? 'visą savaitės planą'
        : '${_dayName(day).toLowerCase()} (tik šią dieną)';
    final system = [
      'Tu — šeimos mitybos planavimo asistentas programėlėje „Savaitės stalas“. Kalbi lietuviškai, trumpai ir konkrečiai.',
      'Šis pokalbis yra apie $scope.',
      'Atsakyk TIK vienu galiojančiu JSON objektu:',
      r'{"reply":"","changes":[{"dayOfWeek":0,"instruction":""}]}',
      'Taisyklės:',
      '- "reply" — atsakymas vartotojui, 1–6 sakiniai (galima sąrašas su „•“).',
      '- "changes" — tik kai vartotojas prašo pakeisti planą: kiekvienai keičiamai dienai vienas aiškus nurodymas, pvz. "Vakarienę pakeisk vegetariška". Kitaip — tuščias masyvas [].',
      if (day == null)
        '- dayOfWeek: 0=pirmadienis ... 6=sekmadienis.'
      else
        '- Keisti galima tik šią dieną: dayOfWeek visada $day.',
      '- Plano pats nekeisk ir nerašyk, kad jau pakeitei: vartotojas pakeitimus patvirtins mygtuku. Siūlydamas pakeitimą „reply“ trumpai paaiškink, kas pasikeis.',
      '- kcal plane yra VIENOS porcijos.',
    ].join('\n');
    final user = [
      'Šeimos narių skaičius: ${settings.memberCount}.',
      _dietaryLine(settings),
      _preferencesLine(plan.preferences),
      _onHandLine(settings),
      '',
      if (day == null) 'Savaitės planas:' else 'Dienos planas (${_dayName(day)}):',
      ...planLines(plan, day: day),
      if (history.isNotEmpty) ...[
        '',
        'Pokalbis iki šiol:',
        for (final m in history) '${_speaker(m)}: ${m.text}',
      ],
      '',
      'Naujas vartotojo klausimas: ${message.trim()}',
    ].join('\n');
    return Prompt(system: system, user: user, json: true, schema: chatSchema());
  }

  /// The plan as text for the chat: the week as one line per day, or one
  /// day in full (products and steps), so the AI can answer about recipes.
  static List<String> planLines(MealPlan plan, {int? day}) {
    final lines = <String>[];
    for (var d = 0; d < 7; d++) {
      if (day != null && d != day) continue;
      final meals =
          plan.mealsForDay(d).where((m) => m.dishes.isNotEmpty).toList();
      if (day == null) {
        if (meals.isEmpty) {
          lines.add('- ${_dayName(d)}: nesuplanuota');
          continue;
        }
        final parts = <String>[];
        for (final m in meals) {
          final dishes = m.dishes.map(_dishShort).join(' + ');
          parts.add('${_mealName(m.mealType)} — $dishes');
        }
        lines.add('- ${_dayName(d)}: ${parts.join('; ')}');
        continue;
      }
      if (meals.isEmpty) lines.add('- Patiekalų dar nėra.');
      for (final m in meals) {
        for (final dish in m.dishes) {
          lines.add('- ${_mealName(m.mealType)}: ${_dishShort(dish)}, ${dish.covers} porc.');
          final ings = dish.recipe.ingredients;
          if (ings.isNotEmpty) {
            final products = ings.map(_ingredientShort).join(', ');
            lines.add('  Produktai: $products');
          }
          final steps = dish.recipe.steps;
          for (var i = 0; i < steps.length; i++) {
            lines.add('  ${i + 1}. ${steps[i]}');
          }
        }
      }
    }
    return lines;
  }

  static String _speaker(ChatMessage m) => m.isUser ? 'Vartotojas' : 'Asistentas';

  static String _ingredientShort(Ingredient i) => [i.name, i.amount, i.unit]
      .where((e) => e.trim().isNotEmpty)
      .join(' ');

  static String _dishShort(Dish d) =>
      d.kcal == null ? d.name : '${d.name} (${d.kcal} kcal/porc.)';

  static String _mealName(String t) => switch (t) {
        'breakfast' => 'Pusryčiai',
        'lunch' => 'Pietūs',
        'dinner' => 'Vakarienė',
        'snack' => 'Užkandis',
        _ => t,
      };

  /// Shape of [chat]'s answer.
  static Map<String, dynamic> chatSchema() => _obj({
        'reply': _str,
        'changes': _arr(_obj({
          'dayOfWeek': {'type': 'integer'},
          'instruction': _str,
        })),
      });

  static String _dayName(int dayOfWeek) {
    const days = ['Pirmadienis', 'Antradienis', 'Trečiadienis',
      'Ketvirtadienis', 'Penktadienis', 'Šeštadienis', 'Sekmadienis'];
    if (dayOfWeek < 0 || dayOfWeek >= days.length) return 'dieną';
    return days[dayOfWeek];
  }
}
