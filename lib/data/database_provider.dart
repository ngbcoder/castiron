import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_database.dart';
import 'sample_recipes.dart';

/// Singleton provider for the app SQLite database.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.defaults();
  ref.onDispose(() => db.close());
  return db;
});

/// Household whose recipes are shown/synced locally. Defaults to
/// `default-household` (single-user local storage) until a server-issued
/// invite is redeemed, after which the joined household is persisted.
final currentHouseholdIdProvider =
    NotifierProvider<CurrentHouseholdIdNotifier, String>(() {
      return CurrentHouseholdIdNotifier();
    });

class CurrentHouseholdIdNotifier extends Notifier<String> {
  static const String _key = 'castiron_current_household_id';
  static const String defaultHouseholdId = 'default-household';

  @override
  String build() {
    _load();
    return defaultHouseholdId;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved != null && saved.trim().isNotEmpty) {
      state = saved.trim();
    }
  }

  Future<void> setHouseholdId(String householdId) async {
    final cleaned = householdId.trim();
    if (cleaned.isEmpty) return;
    state = cleaned;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, cleaned);
  }
}

/// Provider for watching all active (non-deleted) recipes in current household.
final recipesStreamProvider = StreamProvider.autoDispose<List<Recipe>>((
  ref,
) async* {
  final db = ref.watch(databaseProvider);
  final householdId = ref.watch(currentHouseholdIdProvider);

  // Ensure default household exists & seed sample recipes if empty
  final existing = await db.householdDao.householdById(householdId);
  if (existing == null) {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.householdDao.insertHousehold(
      HouseholdsCompanion.insert(
        id: householdId,
        name: 'My Kitchen',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }
  await SampleRecipes.seedIfEmpty(db, householdId);

  yield* db.recipesDao.watchRecipes(householdId);
});

/// Provider for watching active cookbooks.
final cookbooksStreamProvider = StreamProvider.autoDispose<List<Cookbook>>((
  ref,
) async* {
  final db = ref.watch(databaseProvider);
  final householdId = ref.watch(currentHouseholdIdProvider);

  // Ensure default household exists
  final existing = await db.householdDao.householdById(householdId);
  if (existing == null) {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.householdDao.insertHousehold(
      HouseholdsCompanion.insert(
        id: householdId,
        name: 'My Kitchen',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  yield* db.cookbookDao.watchCookbooks(householdId);
});

/// Provider for watching household details.
final householdStreamProvider = StreamProvider.family<Household?, String>((
  ref,
  householdId,
) {
  final db = ref.watch(databaseProvider);
  return db.householdDao.watchHousehold(householdId);
});
