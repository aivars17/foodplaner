import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/chat.dart';
import '../models/dish.dart';
import '../models/ingredient.dart';
import '../models/meal_plan.dart';

/// Parses JSON returned by Ollama into domain models, assigning fresh ids and
/// sync fields. Tolerant of minor shape drift from the model.
class AiParser {
  final Uuid _uuid = const Uuid();

  String _now() => DateTime.now().toUtc().toIso8601String();

  MealPlan _emptyPlan(String name) => MealPlan(
        id: _uuid.v4(),
        name: name,
        weekStart: DateTime.now().toIso8601String().substring(0, 10),
        isCurrent: true,
        meals: [],
        updatedAt: _now(),
        version: 1,
      );

  /// Parse a full-week plan. Returns an empty plan on malformed JSON.
  MealPlan parseMealPlan(String raw) {
    final plan = _emptyPlan('AI planas');
    var map = _safeMap(raw);
    if (map == null) return plan;

    final meals = <Meal>[];
    final list = map['meals'];
    if (list is List) {
      for (final e in list) {
        final mj = _asMap(e);
        if (mj == null) continue;
        meals.add(_parseMeal(mj, plan.id));
      }
    }
    return plan.copyWith(meals: meals, updatedAt: _now());
  }

  Meal _parseMeal(Map<String, dynamic> j, String planId) {
    var dishes = <Dish>[];
    final dl = j['dishes'];
    if (dl is List) {
      for (final e in dl) {
        final dj = _asMap(e);
        if (dj == null) continue;
        dishes.add(_parseDish(dj));
      }
    }
    return Meal(
      id: _uuid.v4(),
      planId: planId,
      dayOfWeek: _int(j['dayOfWeek'], fallback: 0),
      mealType: mealTypeKey(j['mealType']),
      order: _int(j['dayOfWeek'], fallback: 0),
      dishes: dishes,
      confirmed: false,
      updatedAt: _now(),
      version: 1,
    );
  }

  Dish _parseDish(Map<String, dynamic> j) => Dish(
        id: _uuid.v4(),
        name: (j['name'] ?? 'Be pavadinimo').toString(),
        kind: (j['kind'] ?? 'main').toString(),
        // `as int` threw on "4" or 4.0 and lost the whole day.
        covers: _int(j['covers'], fallback: 1).clamp(1, 99).toInt(),
        recipe: _parseRecipe(j['recipe']),
        notes: j['notes']?.toString(),
        kcal: Dish.parseKcal(j['kcal']),
        updatedAt: _now(),
        version: 1,
      );

  Recipe _parseRecipe(dynamic raw) {
    final m = _asMap(raw);
    if (m == null) return const Recipe();
    var ingredients = <Ingredient>[];
    final il = m['ingredients'];
    if (il is List) {
      for (final e in il) {
        final ij = _asMap(e);
        if (ij != null) ingredients.add(Ingredient.fromJson(ij));
      }
    }
    final steps = <String>[];
    final sl = m['steps'];
    if (sl is List) {
      for (final e in sl) {
        steps.add(e.toString());
      }
    }
    return Recipe(ingredients: ingredients, steps: steps);
  }

  /// Parse the short week outline `{"days":[{"dayOfWeek","meals":[{"mealType","name"}]}]}`
  /// into a plan whose meals each hold one named main dish with no recipe
  /// yet (status "Laukia" until the day is detailed).
  MealPlan parseWeekOutline(String raw, {required int covers}) {
    final plan = _emptyPlan('AI planas');
    final map = _safeMap(raw);
    if (map == null) return plan;
    final meals = <Meal>[];
    final days = map['days'];
    if (days is List) {
      for (final d in days) {
        final dj = _asMap(d);
        if (dj == null) continue;
        final day = _int(dj['dayOfWeek']);
        if (day < 0 || day > 6) continue;
        final ml = dj['meals'];
        if (ml is! List) continue;
        var order = 0;
        for (final m in ml) {
          final mj = _asMap(m);
          final name = mj?['name']?.toString().trim() ?? '';
          if (mj == null || name.isEmpty) continue;
          meals.add(Meal(
            id: _uuid.v4(),
            planId: plan.id,
            dayOfWeek: day,
            mealType: mealTypeKey(mj['mealType']),
            order: order++,
            dishes: [
              Dish(
                id: _uuid.v4(),
                name: name,
                kind: 'main',
                covers: covers,
                updatedAt: _now(),
                version: 1,
              ),
            ],
            updatedAt: _now(),
            version: 1,
          ));
        }
      }
    }
    return plan.copyWith(meals: meals, updatedAt: _now());
  }

  /// Parse one detailed day `{"meals":[{"mealType","dishes":[…]}]}` into
  /// mealType → dishes.
  Map<String, List<Dish>> parseDayMeals(String raw) {
    final out = <String, List<Dish>>{};
    final map = _safeMap(raw);
    final list = map?['meals'];
    if (list is! List) return out;
    for (final e in list) {
      final mj = _asMap(e);
      if (mj == null) continue;
      final type = mealTypeKey(mj['mealType']);
      final dl = mj['dishes'];
      if (dl is! List) continue;
      final dishes = [
        for (final d in dl)
          if (_asMap(d) != null) _parseDish(_asMap(d)!),
      ];
      // Two entries for the same slot are merged, not overwritten.
      if (dishes.isNotEmpty) (out[type] ??= []).addAll(dishes);
    }
    return out;
  }

  /// The app's slot keys are English (breakfast, lunch, dinner, snack). A
  /// model writing in Lithuanian may answer "pusryčiai" or "Vakarienė";
  /// without this the day got extra slots and its planned ones stayed empty.
  static String mealTypeKey(dynamic raw) {
    final t = (raw ?? '').toString().trim().toLowerCase();
    if (t.isEmpty) return 'dinner';
    if (t.startsWith('pusry') || t == 'breakfast') return 'breakfast';
    if (t.startsWith('piet') || t == 'lunch') return 'lunch';
    if (t.startsWith('vakar') || t == 'dinner') return 'dinner';
    if (t.startsWith('užkand') || t.startsWith('uzkand') || t == 'snack') {
      return 'snack';
    }
    return t;
  }

  int _int(dynamic v, {int fallback = -1}) {
    if (v is int) return v;
    if (v is num) return v.round();
    final s = v?.toString().trim() ?? '';
    return int.tryParse(s) ?? double.tryParse(s)?.round() ?? fallback;
  }

  /// Parse one dish for the "plan for the remaining" flow.
  Dish parseDish(String raw) {
    final m = _safeMap(raw);
    if (m == null) {
      return Dish(
        id: _uuid.v4(),
        name: 'Be pavadinimo',
        kind: 'main',
        covers: 1,
        updatedAt: _now(),
        version: 1,
      );
    }
    return _parseDish(m);
  }

  /// Parse a chat answer `{"reply","changes":[{"dayOfWeek","instruction"}]}`.
  /// A model that ignored the JSON format still has its text shown as the
  /// reply (with no changes). [onlyDay] pins every change to that day (the
  /// day chat may change only its own day); two changes for one day merge.
  ChatReply parseChatReply(String raw, {int? onlyDay}) {
    final map = _safeMap(raw);
    if (map == null) {
      final text = raw.trim();
      return ChatReply(reply: text.isEmpty ? chatEmptyReply : text);
    }
    final changes = <ChatChange>[];
    final list = map['changes'];
    if (list is List) {
      for (final e in list) {
        final cj = _asMap(e);
        if (cj == null) continue;
        final instruction = (cj['instruction'] ?? '').toString().trim();
        if (instruction.isEmpty) continue;
        final day = onlyDay ?? _int(cj['dayOfWeek']);
        if (day < 0 || day > 6) continue;
        final i = changes.indexWhere((c) => c.dayOfWeek == day);
        if (i >= 0) {
          changes[i] = changes[i]
              .copyWith(instruction: '${changes[i].instruction}; $instruction');
        } else {
          changes.add(ChatChange(dayOfWeek: day, instruction: instruction));
        }
      }
    }
    changes.sort((a, b) => a.dayOfWeek.compareTo(b.dayOfWeek));
    var reply = (map['reply'] ?? map['answer'] ?? '').toString().trim();
    if (reply.isEmpty) {
      reply = changes.isEmpty ? chatEmptyReply : chatChangesOnlyReply;
    }
    return ChatReply(reply: reply, changes: changes);
  }

  static const chatEmptyReply = 'AI atsakymo negavau. Pabandykite dar kartą.';
  static const chatChangesOnlyReply =
      'Siūlau pakeisti planą — peržiūrėkite ir pritaikykite.';

  /// Parse a cooking schedule returned as {"schedule":[{startMinutes,dish,action}]}.
  List<CookingScheduleStep> parseCookingSchedule(String raw) {
    final decoded = _safeDecode(raw);
    if (decoded is! Map) return const [];
    final arr = decoded['schedule'];
    if (arr is! List) return const [];
    final out = <CookingScheduleStep>[];
    for (final e in arr) {
      final m = _asMap(e);
      if (m == null) continue;
      out.add(CookingScheduleStep(
        startMinutes: (m['startMinutes'] ?? 0) is int
            ? m['startMinutes'] as int
            : double.tryParse(m['startMinutes']?.toString() ?? '0')?.round() ?? 0,
        dish: (m['dish'] ?? '').toString(),
        action: (m['action'] ?? '').toString(),
      ));
    }
    return out..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
  }

  /// Parse side-dish variants returned as a JSON array.
  List<Dish> parseSideVariants(String raw) {
    final decoded = _safeDecode(raw);
    if (decoded is List) {
      return decoded
          .map(_asMap)
          .whereType<Map>()
          .map((m) => _parseDish(Map<String, dynamic>.from(m)))
          .toList();
    }
    return [];
  }

  // --- helpers ---

  Map<String, dynamic>? _safeMap(String raw) {
    final decoded = _safeDecode(raw);
    return _asMap(decoded);
  }

  Map<String, dynamic>? _asMap(dynamic v) {
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  }

  dynamic _safeDecode(String raw) {
    var text = raw.trim();
    // Strip code fences the model sometimes adds despite JSON mode.
    if (text.startsWith('```')) {
      final nl = text.indexOf('\n');
      if (nl > 0) text = text.substring(nl + 1);
      if (text.endsWith('```')) text = text.substring(0, text.length - 3);
      text = text.trim();
    }
    try {
      return jsonDecode(text);
    } catch (_) {
      // Some models add a sentence around the JSON: take the outermost
      // object or array.
      for (final (open, close) in [('{', '}'), ('[', ']')]) {
        final a = text.indexOf(open);
        final b = text.lastIndexOf(close);
        if (a >= 0 && b > a) {
          try {
            return jsonDecode(text.substring(a, b + 1));
          } catch (_) {}
        }
      }
      return null;
    }
  }
}

/// A single step in a cooking schedule.
class CookingScheduleStep {
  final int startMinutes;
  final String dish;
  final String action;
  const CookingScheduleStep({
    required this.startMinutes,
    required this.dish,
    required this.action,
  });
}
