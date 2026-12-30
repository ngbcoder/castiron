import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'app_database.dart';
import 'database_provider.dart';
import 'tables.dart';

/// Provider for SyncService singleton.
final syncServiceProvider = Provider<SyncService>((ref) {
  final db = ref.watch(databaseProvider);
  return SyncService(db: db);
});

class SyncService {
  final AppDatabase db;
  final http.Client httpClient;

  int _lastSyncAt = 0;
  String apiUrl = 'https://castironapp.vercel.app/api/sync';

  SyncService({required this.db, http.Client? httpClient})
    : httpClient = httpClient ?? http.Client();

  /// Gets the current lastSyncAt timestamp.
  int get lastSyncAt => _lastSyncAt;

  /// Sets lastSyncAt (e.g. on household join or full sync reset).
  void setLastSyncAt(int timestamp) {
    _lastSyncAt = timestamp;
  }

  /// Performs delta synchronization with the backend edge API:
  /// 1. Collects pending outbox mutations.
  /// 2. Posts mutations and current `lastSyncAt`.
  /// 3. Applies incoming server recipe deltas locally.
  /// 4. Purges acknowledged mutations and updates `lastSyncAt`.
  Future<void> performSync({
    required String householdId,
    required String authToken,
    String? customApiUrl,
  }) async {
    final endpoint = customApiUrl ?? apiUrl;

    // 1. Gather pending outbox mutations
    final pendingMutations = await db.syncOutboxDao.pendingMutations();
    final mutationPayloads = pendingMutations
        .map(
          (m) => {
            'mutationId': m.mutationId,
            'entityType': m.entityType.name,
            'entityId': m.entityId,
            'payloadJson': m.payloadJson,
            'createdAt': m.createdAt,
          },
        )
        .toList();

    // 2. Construct sync request body
    final body = json.encode({
      'householdId': householdId,
      'lastSyncAt': _lastSyncAt,
      'mutations': mutationPayloads,
    });

    // 3. Post to Edge API
    final response = await httpClient.post(
      Uri.parse(endpoint),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $authToken',
      },
      body: body,
    );

    if (response.statusCode != 200) {
      throw Exception(
        'Sync failed with status ${response.statusCode}: ${response.body}',
      );
    }

    final responseData = json.decode(response.body) as Map<String, dynamic>;
    final serverTime =
        responseData['serverTime'] as int? ??
        DateTime.now().millisecondsSinceEpoch;
    final incomingRecipes = responseData['recipes'] as List<dynamic>? ?? [];
    final acknowledgedIds =
        (responseData['acknowledgedMutations'] as List<dynamic>? ?? [])
            .cast<int>();

    // 4. Apply transactional settlement locally
    await db.transaction(() async {
      // Apply incoming recipe deltas (Last-Write-Wins)
      // Collect valid recipe IDs (both existing local ones and incoming ones)
      final existingRecipeIds = await (db.select(db.recipes).map((r) => r.id))
          .get();
      final validRecipeIds = <String>{...existingRecipeIds};
      final existingCookbookIds =
          await (db.select(db.cookbooks).map((c) => c.id)).get();
      final validCookbookIds = <String>{...existingCookbookIds};
      for (final rawRecipe in incomingRecipes) {
        if (rawRecipe is Map<String, dynamic>) {
          final id = rawRecipe['id'] as String?;
          if (id == null) continue;

          final companion = RecipesCompanion(
            id: Value(id),
            householdId: Value(rawRecipe['householdId'] ?? householdId),
            title: Value(rawRecipe['title'] ?? 'Untitled'),
            cookbookId: Value(
              (rawRecipe['cookbookId'] as String?) != null &&
                      validCookbookIds.contains(rawRecipe['cookbookId'])
                  ? rawRecipe['cookbookId'] as String
                  : null,
            ),
            servings: Value(rawRecipe['servings'] ?? 4),
            prepTimeMinutes: Value(rawRecipe['prepTimeMinutes'] ?? 0),
            cookTimeMinutes: Value(rawRecipe['cookTimeMinutes'] ?? 0),
            ingredientsJson: Value(rawRecipe['ingredientsJson'] ?? '[]'),
            instructionsJson: Value(rawRecipe['instructionsJson'] ?? '[]'),
            notes: Value(rawRecipe['notes']),
            sourceUrl: Value(rawRecipe['sourceUrl']),
            rating: Value(rawRecipe['rating'] ?? 0),
            isFavorite: Value(rawRecipe['isFavorite'] ?? false),
            updatedAt: Value(rawRecipe['updatedAt'] ?? serverTime),
            deletedAt: Value(rawRecipe['deletedAt']),
          );

          await db.into(db.recipes).insertOnConflictUpdate(companion);
          validRecipeIds.add(id);
        }
      }

      // Apply incoming grocery deltas.
      final incomingGroceries =
          responseData['groceries'] as List<dynamic>? ?? [];
      for (final raw in incomingGroceries) {
        if (raw is Map<String, dynamic>) {
          final id = raw['id'] as String?;
          if (id == null) continue;
          final rawRecipeId = raw['recipeId'] as String?;
          final recipeId =
              (rawRecipeId != null && validRecipeIds.contains(rawRecipeId))
              ? rawRecipeId
              : null;
          await db
              .into(db.groceryItems)
              .insertOnConflictUpdate(
                GroceryItemsCompanion(
                  id: Value(id),
                  householdId: Value(raw['householdId'] ?? householdId),
                  recipeId: Value(recipeId),
                  name: Value(raw['name'] ?? 'Item'),
                  quantity: Value((raw['quantity'] as num?)?.toDouble() ?? 1),
                  unit: Value(raw['unit'] ?? ''),
                  aisle: Value(raw['aisle'] ?? 'Other'),
                  isChecked: Value(raw['isChecked'] ?? false),
                  sortOrder: Value(raw['sortOrder'] ?? 0),
                  updatedAt: Value(raw['updatedAt'] ?? serverTime),
                  deletedAt: Value(raw['deletedAt'] as int?),
                ),
              );
        }
      }

      // Apply incoming pantry deltas.
      final incomingPantry =
          responseData['pantryItems'] as List<dynamic>? ?? [];
      for (final raw in incomingPantry) {
        if (raw is Map<String, dynamic>) {
          final id = raw['id'] as String?;
          if (id == null) continue;
          final zoneStr = raw['storageZone'] as String? ?? 'cupboard';
          final storageZone = StorageZone.values.firstWhere(
            (z) => z.name == zoneStr,
            orElse: () => StorageZone.cupboard,
          );
          await db
              .into(db.pantryItems)
              .insertOnConflictUpdate(
                PantryItemsCompanion(
                  id: Value(id),
                  householdId: Value(raw['householdId'] ?? householdId),
                  name: Value(raw['name'] ?? 'Item'),
                  quantity: Value((raw['quantity'] as num?)?.toDouble() ?? 1),
                  unit: Value(raw['unit'] ?? ''),
                  storageZone: Value(storageZone),
                  expirationDate: Value(raw['expirationDate'] as String?),
                  barcode: Value(raw['barcode'] as String?),
                  updatedAt: Value(raw['updatedAt'] ?? serverTime),
                  deletedAt: Value(raw['deletedAt'] as int?),
                ),
              );
        }
      }

      // Apply incoming meal-plan deltas.
      final incomingMealPlans =
          responseData['mealPlans'] as List<dynamic>? ?? [];
      for (final raw in incomingMealPlans) {
        if (raw is Map<String, dynamic>) {
          final id = raw['id'] as String?;
          if (id == null) continue;
          final rawRecipeId = raw['recipeId'] as String?;
          final recipeId =
              (rawRecipeId != null && validRecipeIds.contains(rawRecipeId))
              ? rawRecipeId
              : null;
          final slotStr = raw['slotType'] as String? ?? 'dinner';
          final slotType = SlotType.values.firstWhere(
            (s) => s.name == slotStr,
            orElse: () => SlotType.dinner,
          );
          await db
              .into(db.mealPlans)
              .insertOnConflictUpdate(
                MealPlansCompanion(
                  id: Value(id),
                  householdId: Value(raw['householdId'] ?? householdId),
                  recipeId: Value(recipeId),
                  customTitle: Value(raw['customTitle'] as String?),
                  date: Value(raw['date'] ?? ''),
                  slotType: Value(slotType),
                  servings: Value(raw['servings'] ?? 4),
                  updatedAt: Value(raw['updatedAt'] ?? serverTime),
                  deletedAt: Value(raw['deletedAt'] as int?),
                ),
              );
        }
      }

      // Purge acknowledged mutations from outbox
      if (acknowledgedIds.isNotEmpty) {
        await db.syncOutboxDao.deleteMutations(acknowledgedIds);
      }
    });

    // 5. Persist serverTime as lastSyncAt
    _lastSyncAt = serverTime;
  }
}
