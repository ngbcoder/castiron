import 'package:drift/drift.dart';
import 'package:intl/intl.dart';

import 'app_database.dart';
import 'tables.dart';

part 'daos.g.dart';

@DriftAccessor(tables: [Households])
class HouseholdDao extends DatabaseAccessor<AppDatabase>
    with _$HouseholdDaoMixin {
  HouseholdDao(super.db);

  Stream<Household?> watchHousehold(String id) =>
      (select(households)..where((t) => t.id.equals(id))).watchSingleOrNull();

  Future<Household?> householdById(String id) =>
      (select(households)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> insertHousehold(HouseholdsCompanion household) =>
      into(households).insert(household);

  Future<bool> updateHousehold(HouseholdsCompanion household) =>
      update(households).replace(household);
}

@DriftAccessor(tables: [Cookbooks])
class CookbookDao extends DatabaseAccessor<AppDatabase>
    with _$CookbookDaoMixin {
  CookbookDao(super.db);

  Stream<List<Cookbook>> watchCookbooks(String householdId) =>
      (select(cookbooks)
            ..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  Future<Cookbook?> cookbookById(String id) =>
      (select(cookbooks)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> insertCookbook(CookbooksCompanion cookbook) =>
      into(cookbooks).insert(cookbook);

  Future<int> softDelete(String id) {
    final timestamp = nowMs();
    return (update(cookbooks)..where((t) => t.id.equals(id))).write(
      CookbooksCompanion(
        deletedAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }
}

@DriftAccessor(tables: [Recipes])
class RecipesDao extends DatabaseAccessor<AppDatabase> with _$RecipesDaoMixin {
  RecipesDao(super.db);

  Stream<List<Recipe>> watchRecipes(String householdId) =>
      (select(recipes)
            ..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .watch();

  Future<List<Recipe>> getRecipes(String householdId) =>
      (select(recipes)
            ..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
          .get();

  Stream<Recipe?> watchRecipe(String id) =>
      (select(recipes)..where((t) => t.id.equals(id))).watchSingleOrNull();

  Future<Recipe?> recipeById(String id) =>
      (select(recipes)..where((t) => t.id.equals(id))).getSingleOrNull();

  Stream<List<Recipe>> watchFavorites(String householdId) =>
      (select(recipes)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.deletedAt.isNull() &
                  t.isFavorite.equals(true),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
          .watch();

  Future<int> insertRecipe(RecipesCompanion recipe) =>
      into(recipes).insert(recipe);

  Future<bool> updateRecipe(RecipesCompanion recipe) =>
      update(recipes).replace(recipe);

  Future<int> softDelete(String id) {
    final timestamp = nowMs();
    return (update(recipes)..where((t) => t.id.equals(id))).write(
      RecipesCompanion(
        deletedAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }
}

@DriftAccessor(tables: [MealPlans])
class MealPlanDao extends DatabaseAccessor<AppDatabase>
    with _$MealPlanDaoMixin {
  MealPlanDao(super.db);

  static final _dateFormat = DateFormat('yyyy-MM-dd');

  Stream<List<MealPlan>> watchMealPlans(
    String householdId,
    DateTime from,
    DateTime to,
  ) =>
      (select(mealPlans)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.deletedAt.isNull() &
                  t.date.isBetweenValues(
                    _dateFormat.format(from),
                    _dateFormat.format(to),
                  ),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.date)]))
          .watch();

  Stream<List<MealPlan>> watchMealPlansForDate(
    String householdId,
    DateTime date,
  ) =>
      (select(mealPlans)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.deletedAt.isNull() &
                  t.date.equals(_dateFormat.format(date)),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.slotType)]))
          .watch();

  Future<MealPlan?> itemById(String id) =>
      (select(mealPlans)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> insertMealPlan(MealPlansCompanion plan) =>
      into(mealPlans).insert(plan);

  Future<int> softDelete(String id) {
    final timestamp = nowMs();
    return (update(mealPlans)..where((t) => t.id.equals(id))).write(
      MealPlansCompanion(
        deletedAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }
}

@DriftAccessor(tables: [PantryItems])
class PantryDao extends DatabaseAccessor<AppDatabase> with _$PantryDaoMixin {
  PantryDao(super.db);

  Stream<List<PantryItem>> watchPantryItems(String householdId) =>
      (select(pantryItems)
            ..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.expirationDate)]))
          .watch();

  Stream<List<PantryItem>> watchByZone(String householdId, StorageZone zone) =>
      (select(pantryItems)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.deletedAt.isNull() &
                  t.storageZone.equals(zone.name),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  Future<PantryItem?> pantryItemByBarcode(String barcode) => (select(
    pantryItems,
  )..where((t) => t.barcode.equals(barcode))).getSingleOrNull();

  Future<PantryItem?> itemById(String id) =>
      (select(pantryItems)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> insertPantryItem(PantryItemsCompanion item) =>
      into(pantryItems).insert(item);

  Future<int> setQuantity(String id, double quantity) {
    final timestamp = nowMs();
    return (update(pantryItems)..where((t) => t.id.equals(id))).write(
      PantryItemsCompanion(
        quantity: Value(quantity),
        updatedAt: Value(timestamp),
      ),
    );
  }

  Future<int> softDelete(String id) {
    final timestamp = nowMs();
    return (update(pantryItems)..where((t) => t.id.equals(id))).write(
      PantryItemsCompanion(
        deletedAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }
}

@DriftAccessor(tables: [GroceryItems])
class GroceryDao extends DatabaseAccessor<AppDatabase> with _$GroceryDaoMixin {
  GroceryDao(super.db);

  Stream<List<GroceryItem>> watchGroceryItems(String householdId) =>
      (select(groceryItems)
            ..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            )
            ..orderBy([
              (t) => OrderingTerm.asc(t.aisle),
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.name),
            ]))
          .watch();

  Stream<List<GroceryItem>> watchUnchecked(String householdId) =>
      (select(groceryItems)
            ..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.deletedAt.isNull() &
                  t.isChecked.equals(false),
            )
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .watch();

  Future<GroceryItem?> itemById(String id) =>
      (select(groceryItems)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<int> insertGroceryItem(GroceryItemsCompanion item) =>
      into(groceryItems).insert(item);

  Future<int> setSortOrder(String id, int sortOrder) {
    final timestamp = nowMs();
    return (update(groceryItems)..where((t) => t.id.equals(id))).write(
      GroceryItemsCompanion(
        sortOrder: Value(sortOrder),
        updatedAt: Value(timestamp),
      ),
    );
  }

  Future<int> setChecked(String id, bool checked) {
    final timestamp = nowMs();
    return (update(groceryItems)..where((t) => t.id.equals(id))).write(
      GroceryItemsCompanion(
        isChecked: Value(checked),
        updatedAt: Value(timestamp),
      ),
    );
  }

  Future<int> softDelete(String id) {
    final timestamp = nowMs();
    return (update(groceryItems)..where((t) => t.id.equals(id))).write(
      GroceryItemsCompanion(
        deletedAt: Value(timestamp),
        updatedAt: Value(timestamp),
      ),
    );
  }
}

@DriftAccessor(tables: [SyncOutbox])
class SyncOutboxDao extends DatabaseAccessor<AppDatabase>
    with _$SyncOutboxDaoMixin {
  SyncOutboxDao(super.db);

  Future<List<SyncOutboxData>> pendingMutations() => (select(
    syncOutbox,
  )..orderBy([(t) => OrderingTerm.asc(t.mutationId)])).get();

  Stream<int> watchPendingCount() {
    final count = syncOutbox.mutationId.count();
    final query = selectOnly(syncOutbox)..addColumns([count]);
    return query.map((row) => row.read(count) ?? 0).watchSingle();
  }

  Future<int> insertMutation(SyncOutboxCompanion mutation) =>
      into(syncOutbox).insert(mutation);

  Future<int> deleteMutation(int mutationId) =>
      (delete(syncOutbox)..where((t) => t.mutationId.equals(mutationId))).go();

  Future<int> deleteMutations(Iterable<int> ids) =>
      (delete(syncOutbox)..where((t) => t.mutationId.isIn(ids))).go();
}
