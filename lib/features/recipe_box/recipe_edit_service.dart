import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../data/tables.dart';

/// Editable field values collected by the recipe editor.
class RecipeEditValues {
  const RecipeEditValues({
    required this.title,
    required this.cookbookId,
    required this.servings,
    required this.prepTimeMinutes,
    required this.cookTimeMinutes,
    required this.rating,
    required this.isFavorite,
    required this.sourceUrl,
    required this.ingredients,
    required this.instructions,
    required this.notes,
  });

  final String title;
  final String? cookbookId;
  final int servings;
  final int prepTimeMinutes;
  final int cookTimeMinutes;
  final int rating;
  final bool isFavorite;
  final String? sourceUrl;
  final List<String> ingredients;
  final List<String> instructions;
  final String? notes;
}

/// Persists recipe edits and deletions, enqueueing sync mutations so
/// other household devices receive the updated/tombstoned recipe.
class RecipeEditService {
  RecipeEditService(this._db, {this.photosDirectoryProvider});

  final AppDatabase _db;
  final Future<Directory> Function()? photosDirectoryProvider;

  Future<Directory> _photosDir() async {
    final base =
        await (photosDirectoryProvider?.call() ??
            getApplicationDocumentsDirectory());
    final dir = Directory('${base.path}/recipe_photos');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Copies a picked photo into the recipe photos directory and
  /// returns its permanent path.
  Future<String> copyPhoto(String sourcePath, String recipeId) async {
    final dir = await _photosDir();
    final dest = File('${dir.path}/$recipeId-${const Uuid().v4()}.jpg');
    await File(sourcePath).copy(dest.path);
    return dest.path;
  }

  Future<Recipe> saveRecipe(
    Recipe original,
    RecipeEditValues values, {
    String? newPhotoPath,
    required bool removePhoto,
  }) async {
    final now = nowMs();
    late Recipe stored;
    await _db.transaction(() async {
      final updated = original.copyWith(
        title: values.title,
        cookbookId: Value(values.cookbookId),
        photoPath: Value(
          removePhoto ? null : (newPhotoPath ?? original.photoPath),
        ),
        servings: values.servings,
        prepTimeMinutes: values.prepTimeMinutes,
        cookTimeMinutes: values.cookTimeMinutes,
        ingredientsJson: json.encode(values.ingredients),
        instructionsJson: json.encode(values.instructions),
        notes: Value(values.notes),
        sourceUrl: Value(values.sourceUrl),
        rating: values.rating,
        isFavorite: values.isFavorite,
        updatedAt: now,
      );
      await _db.recipesDao.updateRecipe(updated.toCompanion(false));
      stored = (await _db.recipesDao.recipeById(original.id))!;
      await _enqueue(stored, now);
    });
    return stored;
  }

  /// Creates a brand-new recipe (From Scratch flow) and enqueues its sync
  /// mutation. [id] is supplied by the editor in create mode so a picked
  /// photo can be copied under the final recipe id before saving.
  Future<Recipe> createRecipe(
    RecipeEditValues values, {
    required String householdId,
    String? id,
    String? newPhotoPath,
  }) async {
    final now = nowMs();
    final recipeId = id ?? const Uuid().v4();
    late Recipe stored;
    await _db.transaction(() async {
      await _db
          .into(_db.recipes)
          .insert(
            RecipesCompanion(
              id: Value(recipeId),
              householdId: Value(householdId),
              title: Value(values.title),
              cookbookId: Value(values.cookbookId),
              photoPath: Value(newPhotoPath),
              servings: Value(values.servings),
              prepTimeMinutes: Value(values.prepTimeMinutes),
              cookTimeMinutes: Value(values.cookTimeMinutes),
              ingredientsJson: Value(json.encode(values.ingredients)),
              instructionsJson: Value(json.encode(values.instructions)),
              notes: Value(values.notes),
              sourceUrl: Value(values.sourceUrl),
              rating: Value(values.rating),
              isFavorite: Value(values.isFavorite),
              updatedAt: Value(now),
              deletedAt: const Value(null),
            ),
          );
      stored = (await _db.recipesDao.recipeById(recipeId))!;
      await _enqueue(stored, now);
    });
    return stored;
  }

  Future<void> deleteRecipe(Recipe original) async {
    final now = nowMs();
    await _db.transaction(() async {
      await _db.recipesDao.softDelete(original.id);
      final stored = await _db.recipesDao.recipeById(original.id);
      if (stored != null) await _enqueue(stored, now);
    });
  }

  Future<void> _enqueue(Recipe recipe, int now) {
    return _db.syncOutboxDao.insertMutation(
      SyncOutboxCompanion.insert(
        entityType: SyncEntityType.recipe,
        entityId: recipe.id,
        payloadJson: json.encode({
          'title': recipe.title,
          'cookbookId': recipe.cookbookId,
          'servings': recipe.servings,
          'prepTimeMinutes': recipe.prepTimeMinutes,
          'cookTimeMinutes': recipe.cookTimeMinutes,
          'ingredientsJson': recipe.ingredientsJson,
          'instructionsJson': recipe.instructionsJson,
          'notes': recipe.notes,
          'sourceUrl': recipe.sourceUrl,
          'rating': recipe.rating,
          'isFavorite': recipe.isFavorite,
          'deletedAt': recipe.deletedAt,
        }),
        createdAt: now,
      ),
    );
  }
}

final recipeEditServiceProvider = Provider<RecipeEditService>((ref) {
  return RecipeEditService(ref.watch(databaseProvider));
});
