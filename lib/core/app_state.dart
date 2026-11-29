import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'config/app_config.dart';
import 'config/connections.dart';
import 'local/document_store.dart';
import '../core/network/ollama_client.dart';
import '../core/network/sync_client.dart';
import '../domain/models/chat.dart';
import '../domain/models/dish.dart';
import '../domain/models/household.dart';
import '../domain/models/meal_plan.dart';
import '../domain/models/shopping_list.dart';
import '../domain/services/ai_parser.dart';
import '../domain/services/coverage_service.dart';
import '../domain/services/kcal_service.dart';
import '../domain/services/prompt_builder.dart';
import '../domain/services/shopping_list_service.dart';

/// Where a day of the plan stands: shown as "Laukia", "Kuriama", "Paruošta"
/// or "Pakoreguota" on the day picker and the week outline.
enum DayStatus { waiting, generating, ready, edited }

/// Thrown by AI-backed operations when no AI client is configured.
class AiNotConfiguredError extends StateError {
  AiNotConfiguredError() : super(AppStore.aiNotConfiguredMessage);
}

/// The central application state. Holds the in-memory mirror of the document
/// store and orchestrates manual editing, AI generation, coverage,
/// shopping-list building and sync. Injected with [LocalDocumentStore],
/// [SyncClient] and [AiClient] so it can be driven in tests without platform
/// I/O. Every feature has a manual path; AI is an optional accelerator.
class AppStore extends ChangeNotifier {
  static const aiNotConfiguredMessage =
      'AI nekonfigūruotas — Nustatymuose pasirinkite Ollama arba Claude '
      '(su API raktu), arba įveskite rankiniu būdu.';

  static const defaultMealTypes = ['breakfast', 'lunch', 'dinner'];

  final LocalDocumentStore _docs;
  SyncClient? _sync;
  StreamSubscription<DocChange>? _syncSub;
  AiClient? _ai;
  final AppConfig config;
  final CoverageService coverage = const CoverageService();
  final KcalService kcal = const KcalService();
  final ShoppingListService shopping = const ShoppingListService();
  final PromptBuilder prompts = const PromptBuilder();
  final AiParser parser = AiParser();
  final Uuid _uuid = const Uuid();

  HouseholdSettings? household;
  List<MealPlan> plans = [];
  MealPlan? currentPlan;
  ShoppingList? currentShoppingList;

  /// Set to true while an async operation (AI/sync) is in flight.
  bool busy = false;
  String? lastError;

  AppStore({
    required LocalDocumentStore docs,
    required this.config,
    SyncClient? sync,
    AiClient? ai,
  })  : _docs = docs,
        _sync = sync,
        _ai = ai {
    // Remote changes from the sync server flow straight into the store.
    _syncSub = sync?.remoteChanges.listen(applyRemoteChange);
  }

  MealPlan? get activePlan => currentPlan;

  /// Whether AI helpers can be used at all on this device.
  bool get aiConfigured => _ai != null;

  /// Which AI backend is in use right now (null when AI is off).
  AiMode? get aiMode => _ai?.mode;

  /// The model the AI client talks to (null when AI is off).
  String? get aiModel => _ai?.model;

  /// The sync server in use, or null when sync is off.
  String? get syncServerUrl => _sync?.baseUrl;

  /// Re-reads the per-device settings and swaps the AI and sync clients, so
  /// a change in Settings (Ollama ↔ Claude, key, model, server) applies at
  /// once instead of after a restart. A request already running finishes on
  /// the client it started with.
  Future<void> reloadConnections() async {
    _ai = await buildAiClient(config);

    final url = (await config.getServerUrl())?.trim() ?? '';
    if (url != (_sync?.baseUrl ?? '')) {
      final old = _sync;
      await _syncSub?.cancel();
      _syncSub = null;
      _sync = null;
      if (old != null) await old.close();
      if (url.isNotEmpty) {
        final next = SyncClient(baseUrl: url);
        try {
          next.connect();
          _sync = next;
          _syncSub = next.remoteChanges.listen(applyRemoteChange);
        } catch (e) {
          debugPrint('Sync connect failed: $e');
        }
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    _sync?.close();
    super.dispose();
  }

  HouseholdSettings get _household =>
      household ?? const HouseholdSettings(updatedAt: '0', version: 0);

  Future<void> load() async {
    _chats.clear(); // re-read lazily (sync may have changed them)
    final settings = _docs.get('settings', 'default');
    if (settings != null) {
      household = HouseholdSettings.fromJson(settings.data);
    } else {
      household = const HouseholdSettings(updatedAt: '0', version: 0);
    }
    plans = _docs
        .allOfType('plans')
        .map((e) => MealPlan.fromJson(e.data))
        .toList()
      ..sort(_byNewest);
    final current = plans.firstWhereOrNull((p) => p.isCurrent);
    currentPlan = current ?? (plans.isEmpty ? null : plans.first);
    _loadShoppingList();
    notifyListeners();
  }

  Future<void> saveHousehold(HouseholdSettings h) async {
    household = h.copyWith(updatedAt: _now(), version: h.version + 1);
    await _persist('settings', household);
    notifyListeners();
  }

  // --- plans (manual) ---

  /// Create an empty plan with one slot per (day, mealType) and make it the
  /// active plan. Works with no AI at all.
  Future<MealPlan> createManualPlan({
    int days = 7,
    List<String> mealTypes = defaultMealTypes,
    String? name,
  }) async {
    final planId = _uuid.v4();
    final now = _now();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final meals = <Meal>[
      for (var day = 0; day < days; day++)
        for (var i = 0; i < mealTypes.length; i++)
          Meal(
            id: _uuid.v4(),
            planId: planId,
            dayOfWeek: day,
            mealType: mealTypes[i],
            order: i,
            updatedAt: now,
            version: 1,
          ),
    ];
    final plan = MealPlan(
      id: planId,
      name: name ?? 'Planas $today',
      weekStart: _mondayOf(DateTime.now()),
      isCurrent: true,
      meals: meals,
      updatedAt: now,
      version: 1,
    );
    await _addAsCurrent(plan);
    return plan;
  }

  /// Make [planId] the only current plan and load its shopping list.
  Future<void> setActivePlan(String planId) async {
    final target = plans.firstWhereOrNull((p) => p.id == planId);
    if (target == null) return;
    await _markCurrent(target.id);
    _loadShoppingList();
    notifyListeners();
  }

  /// Delete a plan (and its shopping list). If it was current, the most recent
  /// remaining plan becomes current.
  Future<void> deletePlan(String planId) async {
    final target = plans.firstWhereOrNull((p) => p.id == planId);
    if (target == null) return;
    final now = _now();
    _docs.delete(DocEntity(
        type: 'plans', id: planId, data: const {}, updatedAt: now, version: target.version + 1));
    if (_docs.get('shopping_lists', planId) != null) {
      _docs.delete(DocEntity(
          type: 'shopping_lists', id: planId, data: const {}, updatedAt: now, version: 1));
    }
    for (final id in [
      ChatThread.idFor(planId, null),
      for (var d = 0; d < 7; d++) ChatThread.idFor(planId, d),
    ]) {
      _chats.remove(id);
      if (_docs.get('chats', id) != null) {
        _docs.delete(DocEntity(
            type: 'chats', id: id, data: const {}, updatedAt: now, version: 1));
      }
    }
    plans = plans.where((p) => p.id != planId).toList();
    if (currentPlan?.id == planId) {
      currentPlan = null;
      currentShoppingList = null;
      if (plans.isNotEmpty) {
        await _markCurrent(plans.first.id);
        _loadShoppingList();
      }
    }
    await _docs.save();
    notifyListeners();
  }

  /// Rename the active plan.
  Future<void> renamePlan(String name) async {
    final plan = currentPlan;
    if (plan == null || name.trim().isEmpty) return;
    await _savePlan(plan.copyWith(name: name.trim()));
  }

  // --- meals (manual) ---

  /// Append an empty meal slot to the active plan.
  Future<Meal?> addMeal(int dayOfWeek, String mealType) async {
    final plan = currentPlan;
    if (plan == null) return null;
    final dayMeals = plan.mealsForDay(dayOfWeek);
    final nextOrder = dayMeals.isEmpty
        ? 0
        : dayMeals.map((m) => m.order).reduce((a, b) => a > b ? a : b) + 1;
    final meal = Meal(
      id: _uuid.v4(),
      planId: plan.id,
      dayOfWeek: dayOfWeek,
      mealType: mealType,
      order: nextOrder,
      updatedAt: _now(),
      version: 1,
    );
    await _savePlan(plan.copyWith(meals: [...plan.meals, meal]));
    return meal;
  }

  /// Remove a meal slot from the active plan.
  Future<void> removeMeal(String mealId) async {
    final plan = currentPlan;
    if (plan == null) return;
    await _savePlan(
        plan.copyWith(meals: plan.meals.where((m) => m.id != mealId).toList()));
  }

  Meal? findMeal(String mealId) =>
      currentPlan?.meals.firstWhereOrNull((m) => m.id == mealId);

  /// Confirm (or unconfirm) a single meal slot by (day, mealType).
  Future<void> toggleMealConfirmed(
      int dayOfWeek, String mealType, bool confirmed) async {
    final plan = currentPlan;
    if (plan == null) return;
    await _savePlan(plan.copyWith(
      meals: plan.meals.map((m) {
        if (m.dayOfWeek == dayOfWeek && m.mealType == mealType) {
          return m.copyWith(confirmed: confirmed, updatedAt: _now());
        }
        return m;
      }).toList(),
    ));
  }

  /// Confirm (or unconfirm) one meal slot by id.
  Future<void> setMealConfirmed(String mealId, bool confirmed) =>
      _updateMeal(mealId, (m) => m.copyWith(confirmed: confirmed));

  /// Confirm every meal that has at least one dish.
  Future<void> confirmAllWithDishes() async {
    final plan = currentPlan;
    if (plan == null) return;
    await _savePlan(plan.copyWith(
      meals: plan.meals
          .map((m) => m.dishes.isNotEmpty && !m.confirmed
              ? m.copyWith(confirmed: true, updatedAt: _now())
              : m)
          .toList(),
    ));
  }

  // --- dishes (manual) ---

  Future<void> addDish(String mealId, Dish dish) =>
      _updateMeal(mealId, (m) => m.copyWith(dishes: [...m.dishes, dish]));

  Future<void> updateDish(String mealId, Dish dish) => _updateMeal(
      mealId,
      (m) => m.copyWith(
          dishes: m.dishes.map((d) => d.id == dish.id ? dish : d).toList()));

  Future<void> removeDish(String mealId, String dishId) => _updateMeal(
      mealId,
      (m) => m.copyWith(
          dishes: m.dishes.where((d) => d.id != dishId).toList()));

  /// A fresh id for a manually created entity.
  String newId() => _uuid.v4();

  // --- AI (optional) ---

  /// Generate a fresh weekly plan via AI and make it the active plan.
  Future<MealPlan> generateWeeklyPlan({
    int days = 7,
    List<String> mealTypes = defaultMealTypes,
  }) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    _begin();
    try {
      final p = prompts.mealPlan(
        settings: _household,
        days: days,
        mealTypes: mealTypes,
      );
      final raw = await ai.generate(p);
      var plan = parser.parseMealPlan(raw);
      if (plan.meals.isEmpty) {
        throw StateError('AI grąžino tuščią planą. Bandykite dar kartą.');
      }
      // Confirm all meals so the shopping list can be built.
      plan = plan.copyWith(
        isCurrent: true,
        meals: plan.meals
            .map((m) => m.copyWith(confirmed: m.dishes.isNotEmpty))
            .toList(),
        updatedAt: _now(),
      );
      await _addAsCurrent(plan);
      return plan;
    } catch (e) {
      lastError = describeError(e);
      notifyListeners();
      rethrow;
    } finally {
      _end();
    }
  }

  // --- AI step by step: outline first, then one day at a time ---

  /// Days whose recipes the AI is writing right now ("Kuriama").
  final Set<int> _generatingDays = {};

  /// Days re-made by a day correction this session ("Pakoreguota").
  final Set<int> _editedDays = {};

  bool _detailing = false;

  /// True while any AI work runs (outline, a day, a correction).
  bool get aiRunning => busy || _generatingDays.isNotEmpty;

  /// The status shown on the day picker and the week outline.
  DayStatus dayStatus(int day) {
    if (_generatingDays.contains(day)) return DayStatus.generating;
    final meals = currentPlan?.mealsForDay(day) ?? const <Meal>[];
    final withDishes = meals.where((m) => m.dishes.isNotEmpty).toList();
    if (withDishes.isEmpty) return DayStatus.waiting;
    final detailed = withDishes.every(
        (m) => m.dishes.every((d) => d.recipe.ingredients.isNotEmpty));
    if (!detailed) return DayStatus.waiting;
    return _editedDays.contains(day) ? DayStatus.edited : DayStatus.ready;
  }

  /// kcal of [day] in the active plan: whole family and per person.
  DayKcal dayKcal(int day) => kcal.forMeals(
        currentPlan?.mealsForDay(day) ?? const <Meal>[],
        people: _household.memberCount,
      );

  /// Replace the household's "already have" products.
  Future<void> savePantry(List<String> items) =>
      saveHousehold(_household.copyWith(
          onHand: items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList()));

  /// Step 1: a short week plan (dish names only), made the active plan.
  /// Call [generateAllDays] afterwards to write the recipes day by day.
  Future<MealPlan> generateWeekOutline({
    List<String> preferences = const [],
    List<String> mealTypes = defaultMealTypes,
  }) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    _begin();
    try {
      final raw = await ai.generate(prompts.weekOutline(
        settings: _household,
        preferences: preferences,
        mealTypes: mealTypes,
      ));
      var plan =
          parser.parseWeekOutline(raw, covers: _household.memberCount);
      if (plan.meals.isEmpty) {
        throw StateError('AI grąžino tuščią planą. Bandykite dar kartą.');
      }
      final monday = _mondayOf(DateTime.now());
      plan = plan.copyWith(
        name: 'Savaitė nuo ${_ltDate(monday)}',
        weekStart: monday,
        preferences: preferences,
        isCurrent: true,
        updatedAt: _now(),
      );
      _editedDays.clear();
      await _addAsCurrent(plan);
      return plan;
    } catch (e) {
      lastError = describeError(e);
      notifyListeners();
      rethrow;
    } finally {
      _end();
    }
  }

  /// Step 2: detail every day that still waits, ONE AT A TIME, so the UI
  /// shows each day turn "Kuriama" → "Paruošta". Stops at the first error
  /// (kept in [lastError]); the remaining days stay "Laukia" and can be
  /// generated one by one.
  Future<void> generateAllDays() async {
    if (_detailing) return;
    _detailing = true;
    try {
      for (var day = 0; day < 7; day++) {
        final plan = currentPlan;
        if (plan == null) return;
        if (plan.mealsForDay(day).every((m) => m.dishes.isEmpty)) continue;
        if (dayStatus(day) != DayStatus.waiting) continue;
        await generateDay(day);
      }
    } catch (_) {
      // lastError is set by generateDay; the UI shows it.
    } finally {
      _detailing = false;
    }
  }

  /// Write full recipes for [day]. With [instruction] it is the day
  /// correction: the AI changes only what is asked, and only this day.
  Future<void> generateDay(int day, {String? instruction}) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    final plan = currentPlan;
    if (plan == null) return;
    _generatingDays.add(day);
    lastError = null;
    notifyListeners();
    try {
      final meals = plan.mealsForDay(day);
      final planned = <String, String>{
        for (final m in meals)
          if (m.dishes.isNotEmpty)
            m.mealType: m.dishes.map((d) => d.name).join(' + '),
      };
      if (planned.isEmpty) {
        // An empty day: ask for its own slots (a manual plan may have
        // different ones), not always breakfast/lunch/dinner.
        final slots = meals.map((m) => m.mealType).toSet();
        for (final t in slots.isEmpty ? defaultMealTypes : slots) {
          planned[t] = 'pasiūlyk patiekalą';
        }
      }
      // Each day is a separate request, so without this the model had no idea
      // what the other days hold and empty days came back nearly identical.
      final avoid = <String>{
        for (final m in plan.meals)
          if (m.dayOfWeek != day)
            for (final d in m.dishes)
              if (d.isMain && d.name.trim().isNotEmpty) d.name.trim(),
      }.toList();
      final raw = await ai.generate(prompts.dayDetails(
        settings: _household,
        dayOfWeek: day,
        planned: planned,
        preferences: plan.preferences,
        avoid: avoid,
        instruction: instruction,
      ));
      final byType = parser.parseDayMeals(raw);
      if (byType.isEmpty) {
        throw StateError('AI negrąžino dienos patiekalų. Bandykite dar kartą.');
      }
      // Re-read: the user may have edited something while the AI worked.
      final latest = currentPlan;
      if (latest == null || latest.id != plan.id) return;
      final now = _now();
      final updated = <Meal>[];
      final seen = <String>{};
      for (final m in latest.meals) {
        if (m.dayOfWeek == day && byType.containsKey(m.mealType)) {
          seen.add(m.mealType);
          updated.add(m.copyWith(
              dishes: byType[m.mealType], confirmed: true, updatedAt: now));
        } else {
          updated.add(m);
        }
      }
      var order = latest.mealsForDay(day).length;
      for (final e in byType.entries) {
        if (seen.contains(e.key)) continue;
        updated.add(Meal(
          id: _uuid.v4(),
          planId: latest.id,
          dayOfWeek: day,
          mealType: e.key,
          order: order++,
          dishes: e.value,
          confirmed: true,
          updatedAt: now,
          version: 1,
        ));
      }
      if (instruction != null && instruction.trim().isNotEmpty) {
        _editedDays.add(day);
      }
      await _savePlan(latest.copyWith(meals: updated));
    } catch (e) {
      lastError = describeError(e);
      rethrow;
    } finally {
      _generatingDays.remove(day);
      notifyListeners();
    }
  }

  static String _ltDate(String iso) {
    const m = ['saus.', 'vas.', 'kov.', 'bal.', 'geg.', 'birž.', 'liep.',
      'rugp.', 'rugs.', 'spal.', 'lapkr.', 'gruod.'];
    final d = DateTime.parse(iso);
    return '${m[d.month - 1]} ${d.day}';
  }

  static String _mondayOf(DateTime d) => DateTime(d.year, d.month, d.day)
      .subtract(Duration(days: d.weekday - 1))
      .toIso8601String()
      .substring(0, 10);

  /// The "plan for the remaining family members" flow: generate a dish for the
  /// still-uncovered people in this slot and add it to the meal.
  Future<Dish> generateForRemaining(Meal meal) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    _begin();
    try {
      final covers =
          coverage.analyze(meal, _household.memberCount).remainingCovers;
      if (covers <= 0) {
        throw StateError('Šis valgis jau uždengtas visai šeimai');
      }
      final p = prompts.dishForRemaining(
        settings: _household,
        dayOfWeek: meal.dayOfWeek,
        mealType: meal.mealType,
        covers: covers,
      );
      final raw = await ai.generate(p);
      final dish = parser.parseDish(raw);
      await addDish(meal.id, dish);
      return dish;
    } catch (e) {
      lastError = describeError(e);
      notifyListeners();
      rethrow;
    } finally {
      _end();
    }
  }

  // --- AI chat: one about the week, one per day ---

  /// Messages sent to the AI with each question (older ones are dropped so
  /// a long chat does not grow every request).
  static const chatHistoryLimit = 12;

  final Map<String, ChatThread> _chats = {};
  final Set<String> _chatBusy = {};

  /// The active plan's chat about the week ([day] null) or one day.
  ChatThread? _thread(int? day) {
    final plan = currentPlan;
    if (plan == null) return null;
    final id = ChatThread.idFor(plan.id, day);
    return _chats[id] ??= _loadThread(id) ??
        ChatThread(
            id: id, planId: plan.id, day: day, updatedAt: _now(), version: 0);
  }

  ChatThread? _loadThread(String id) {
    final doc = _docs.get('chats', id);
    return doc == null ? null : ChatThread.fromJson(doc.data);
  }

  /// Messages of the chat about the week ([day] null) or one day.
  List<ChatMessage> chatMessages({int? day}) =>
      _thread(day)?.messages ?? const <ChatMessage>[];

  /// True while the AI answers in (or applies changes from) that chat.
  bool chatBusy({int? day}) {
    final plan = currentPlan;
    return plan != null && _chatBusy.contains(ChatThread.idFor(plan.id, day));
  }

  /// Ask the AI about the week ([day] null) or one day. The question is
  /// saved at once; the answer (and any proposed changes) when it comes.
  /// On error the question stays, so the user can simply ask again.
  Future<ChatMessage> sendChatMessage(String text, {int? day}) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    final plan = currentPlan;
    final thread = _thread(day);
    final question = text.trim();
    if (plan == null || thread == null) {
      throw StateError('Pirmiausia sukurkite savaitės planą.');
    }
    if (question.isEmpty) throw StateError('Parašykite klausimą.');
    final past = thread.messages;
    final history = past.length > chatHistoryLimit
        ? past.sublist(past.length - chatHistoryLimit)
        : past;
    await _saveThread(thread.copyWith(messages: [
      ...past,
      ChatMessage(
        id: newId(),
        role: ChatMessage.roleUser,
        text: question,
        createdAt: _now(),
      ),
    ]));
    _chatBusy.add(thread.id);
    lastError = null;
    notifyListeners();
    try {
      final raw = await ai.generate(prompts.chat(
        settings: _household,
        plan: plan,
        day: day,
        history: history,
        message: question,
      ));
      final parsed = parser.parseChatReply(raw, onlyDay: day);
      final answer = ChatMessage(
        id: newId(),
        role: ChatMessage.roleAssistant,
        text: parsed.reply,
        createdAt: _now(),
        changes: parsed.changes,
      );
      // The plan may have been deleted while the AI was thinking.
      final latest = _chats[thread.id] ?? _loadThread(thread.id);
      if (latest != null && plans.any((p) => p.id == plan.id)) {
        await _saveThread(latest.copyWith(messages: [...latest.messages, answer]));
      }
      return answer;
    } catch (e) {
      lastError = describeError(e);
      rethrow;
    } finally {
      _chatBusy.remove(thread.id);
      notifyListeners();
    }
  }

  /// Apply the changes the AI proposed in [messageId]: each day is re-made
  /// with the day correction, one day at a time. Applied changes are marked,
  /// so after an error a retry continues with the rest.
  Future<void> applyChatChanges(String messageId, {int? day}) async {
    if (_ai == null) throw AiNotConfiguredError();
    final thread = _thread(day);
    final message = thread?.messages.firstWhereOrNull((m) => m.id == messageId);
    if (thread == null || message == null) return;
    _chatBusy.add(thread.id);
    notifyListeners();
    try {
      for (var i = 0; i < message.changes.length; i++) {
        final change = message.changes[i];
        if (change.applied) continue;
        await generateDay(change.dayOfWeek, instruction: change.instruction);
        await _markChangeApplied(thread.id, messageId, i);
      }
    } finally {
      _chatBusy.remove(thread.id);
      notifyListeners();
    }
  }

  /// Start the chat about the week ([day] null) or a day over.
  Future<void> clearChat({int? day}) async {
    final thread = _thread(day);
    if (thread == null) return;
    await _saveThread(thread.copyWith(messages: const []));
  }

  Future<void> _markChangeApplied(
      String threadId, String messageId, int index) async {
    final t = _chats[threadId];
    if (t == null) return;
    await _saveThread(t.copyWith(messages: [
      for (final m in t.messages)
        if (m.id == messageId)
          m.copyWith(changes: [
            for (var i = 0; i < m.changes.length; i++)
              i == index ? m.changes[i].copyWith(applied: true) : m.changes[i],
          ])
        else
          m,
    ]));
  }

  Future<void> _saveThread(ChatThread t) async {
    final updated = t.copyWith(updatedAt: _now(), version: t.version + 1);
    _chats[updated.id] = updated;
    await _persist('chats', updated);
    notifyListeners();
  }

  /// Run an arbitrary prompt through the configured AI (used for ad-hoc flows
  /// like the cooking schedule). Returns the raw model text.
  Future<String> runPrompt(Prompt p) async {
    final ai = _ai;
    if (ai == null) throw AiNotConfiguredError();
    return ai.generate(p);
  }

  // --- shopping list ---

  /// Build the shopping list from the active plan's confirmed dishes. Items
  /// already marked bought in the previous list stay bought (matched by
  /// name + unit).
  Future<ShoppingList> buildShoppingList() async {
    final plan = currentPlan;
    final previousBought = {
      for (final i in currentShoppingList?.items ?? const <ShoppingItem>[])
        if (i.bought) i.key,
    };
    final items = shopping
        .build(
          confirmedMeals: plan?.confirmedMeals() ?? const [],
          onHand: _household.onHand,
        )
        .map((i) => previousBought.contains(i.key) ? i.copyWith(bought: true) : i)
        .toList();
    final list = ShoppingList(
      id: plan?.id ?? _uuid.v4(),
      planId: plan?.id ?? '',
      items: items,
      updatedAt: _now(),
      version: (currentShoppingList?.version ?? 0) + 1,
    );
    currentShoppingList = list;
    if (plan != null) {
      await _persist('shopping_lists', list);
    }
    notifyListeners();
    return list;
  }

  /// Flip the bought flag of [item] in the current shopping list.
  Future<void> toggleBought(ShoppingItem item) =>
      setBought(item, !item.bought);

  Future<void> setBought(ShoppingItem item, bool bought) async {
    final list = currentShoppingList;
    if (list == null) return;
    final updated = list.copyWith(
      items: list.items
          .map((i) => i.key == item.key ? i.copyWith(bought: bought) : i)
          .toList(),
      updatedAt: _now(),
      version: list.version + 1,
    );
    currentShoppingList = updated;
    if (list.planId.isNotEmpty) {
      await _persist('shopping_lists', updated);
    }
    notifyListeners();
  }

  // --- sync (optional) ---

  Future<void> syncNow() async {
    final sync = _sync;
    final change = _docs.lastChange();
    if (change == null || sync == null) return;
    final entity = _docs.get(change.type, change.id);
    await sync.push(change, entity: entity);
  }

  /// Apply a remote change coming from the sync server. The full body arrives
  /// in the change itself (the server carries it on upserts).
  void applyRemoteChange(DocChange c) {
    if (c.op == 'delete') {
      _docs.delete(DocEntity(
        type: c.type,
        id: c.id,
        data: const {},
        updatedAt: c.updatedAt,
        version: c.version,
      ));
    } else if (c.data.isNotEmpty) {
      _docs.upsert(DocEntity(
        type: c.type,
        id: c.id,
        data: c.data,
        updatedAt: c.updatedAt,
        version: c.version,
      ));
    }
    load();
  }

  /// Turn any error (network, parse, state) into a short Lithuanian message
  /// suitable for a SnackBar. Never throws.
  static String describeError(Object e) {
    if (e is AiNotConfiguredError) return aiNotConfiguredMessage;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return 'AI neatsako (baigėsi laikas). Patikrinkite ar Ollama veikia '
              'ir ar telefonas tame pačiame tinkle.';
        case DioExceptionType.connectionError:
        case DioExceptionType.unknown:
          return 'Negalima pasiekti AI serverio. Ollama atveju patikrinkite '
              'URL ir namų Wi‑Fi; Claude atveju — interneto ryšį.';
        case DioExceptionType.badResponse:
          final code = e.response?.statusCode;
          if (code == 401 || code == 403) {
            return 'AI serveris atmetė užklausą ($code). Patikrinkite Claude '
                'API raktą Nustatymuose.';
          }
          if (code == 429) {
            return 'Per daug užklausų arba baigėsi API limitas (429). '
                'Palaukite ir bandykite dar kartą.';
          }
          if (code == 529 || code == 503) {
            return 'AI paslauga šiuo metu perkrauta ($code). Bandykite po minutės.';
          }
          if (code == 404) {
            return 'AI serveris nerado modelio (404). Patikrinkite modelio '
                'pavadinimą Nustatymuose.';
          }
          return 'AI serverio klaida ($code).';
        default:
          return 'AI užklausa nepavyko.';
      }
    }
    if (e is StateError) return e.message;
    if (e is FormatException) return 'Nepavyko perskaityti AI atsakymo.';
    return e.toString();
  }

  // --- helpers ---

  Future<void> _updateMeal(String mealId, Meal Function(Meal) f) async {
    final plan = currentPlan;
    if (plan == null) return;
    await _savePlan(plan.copyWith(
      meals: plan.meals
          .map((m) => m.id == mealId ? f(m).copyWith(updatedAt: _now()) : m)
          .toList(),
    ));
  }

  /// Persist [plan] (bumping its sync fields) as the active plan.
  Future<void> _savePlan(MealPlan plan) async {
    final updated = plan.copyWith(updatedAt: _now(), version: plan.version + 1);
    currentPlan = updated;
    plans = [for (final p in plans) p.id == updated.id ? updated : p];
    await _persist('plans', updated);
    notifyListeners();
  }

  Future<void> _addAsCurrent(MealPlan plan) async {
    plans = [plan, ...plans.where((p) => p.id != plan.id)];
    await _markCurrent(plan.id);
    currentShoppingList = null;
    notifyListeners();
  }

  /// Set isCurrent on [planId] only, persisting every plan whose flag changed.
  Future<void> _markCurrent(String planId) async {
    final now = _now();
    final next = <MealPlan>[];
    for (final p in plans) {
      final shouldBe = p.id == planId;
      if (p.isCurrent != shouldBe || shouldBe) {
        final u = p.copyWith(
            isCurrent: shouldBe, updatedAt: now, version: p.version + 1);
        _upsert('plans', u);
        next.add(u);
      } else {
        next.add(p);
      }
    }
    plans = next;
    currentPlan = plans.firstWhereOrNull((p) => p.id == planId);
    await _docs.save();
  }

  void _loadShoppingList() {
    currentShoppingList = null;
    final plan = currentPlan;
    if (plan == null) return;
    final sl = _docs.get('shopping_lists', plan.id);
    if (sl != null) currentShoppingList = ShoppingList.fromJson(sl.data);
  }

  void _upsert(String type, dynamic obj) {
    final Map<String, dynamic> json = obj.toJson();
    _docs.upsert(DocEntity(
      type: type,
      id: json['id']?.toString() ?? _uuid.v4(),
      data: json,
      updatedAt: json['updatedAt']?.toString() ?? _now(),
      version: (json['version'] as int?) ?? 1,
    ));
  }

  Future<void> _persist(String type, dynamic obj) async {
    _upsert(type, obj);
    await _docs.save();
  }

  void _begin() {
    busy = true;
    lastError = null;
    notifyListeners();
  }

  void _end() {
    busy = false;
    notifyListeners();
  }

  static int _byNewest(MealPlan a, MealPlan b) {
    final c = b.weekStart.compareTo(a.weekStart);
    return c != 0 ? c : b.updatedAt.compareTo(a.updatedAt);
  }

  String _now() => DateTime.now().toUtc().toIso8601String();
}

// Minimal helper so we don't depend on the `collection` package.
extension _ListExt<T> on List<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}
