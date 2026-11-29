import '../models/dish.dart';

/// Calories of a day (or any set of meals). A dish's kcal is per portion, so
/// it adds `kcal × covers` for the people it feeds.
class DayKcal {
  /// kcal of every dish that has a value, for everyone it covers.
  final int total;

  /// How many people the day is for (the household size).
  final int people;

  /// Dishes counted in [total].
  final int counted;

  /// Dishes with no kcal yet (manual dish, or recipe not written).
  final int missing;

  const DayKcal({
    required this.total,
    required this.people,
    required this.counted,
    required this.missing,
  });

  /// Average per person, rounded.
  int get perPerson => people <= 1 ? total : (total / people).round();

  bool get hasAny => counted > 0;
}

class KcalService {
  const KcalService();

  /// kcal of [dish] for everyone it covers, or null when unknown.
  int? dishTotal(Dish dish) {
    final kcal = dish.kcal;
    return kcal == null ? null : kcal * dish.covers;
  }

  /// Sum over [meals] for a household of [people].
  DayKcal forMeals(Iterable<Meal> meals, {required int people}) {
    var total = 0;
    var counted = 0;
    var missing = 0;
    for (final m in meals) {
      for (final d in m.dishes) {
        final t = dishTotal(d);
        if (t == null) {
          missing++;
        } else {
          total += t;
          counted++;
        }
      }
    }
    return DayKcal(
      total: total,
      people: people < 1 ? 1 : people,
      counted: counted,
      missing: missing,
    );
  }
}

/// "1 850": thousands split by a non-breaking space, as Lithuanian writes
/// numbers.
String formatKcal(int kcal) {
  final digits = kcal.abs().toString();
  final b = StringBuffer(kcal < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(' ');
    b.write(digits[i]);
  }
  return b.toString();
}
