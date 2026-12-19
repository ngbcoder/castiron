import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';

final recipeExportServiceProvider = Provider<RecipeExportService>((ref) {
  final db = ref.watch(databaseProvider);
  return RecipeExportService(db: db);
});

class RecipeExportService {
  final AppDatabase db;

  RecipeExportService({required this.db});

  /// Exports full database backup (recipes, cookbooks, pantry, grocery, meal plans) as JSON.
  Future<String> exportFullBackupJson(String householdId) async {
    final recipesList =
        await (db.select(db.recipes)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final cookbooksList =
        await (db.select(db.cookbooks)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final pantryList =
        await (db.select(db.pantryItems)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final groceryList =
        await (db.select(db.groceryItems)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final mealPlansList =
        await (db.select(db.mealPlans)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();

    final data = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'householdId': householdId,
      'recipes': recipesList.map((r) => r.toJson()).toList(),
      'cookbooks': cookbooksList.map((c) => c.toJson()).toList(),
      'pantryItems': pantryList.map((p) => p.toJson()).toList(),
      'groceryItems': groceryList.map((g) => g.toJson()).toList(),
      'mealPlans': mealPlansList.map((m) => m.toJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Exports single recipe as clean printable Markdown card.
  String exportSingleRecipeMarkdown(Recipe recipe) {
    List<String> ingredients = [];
    List<String> instructions = [];
    try {
      final ingDecoded = json.decode(recipe.ingredientsJson);
      if (ingDecoded is List) {
        ingredients = ingDecoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    try {
      final instDecoded = json.decode(recipe.instructionsJson);
      if (instDecoded is List) {
        instructions = instDecoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}

    final buffer = StringBuffer();
    buffer.writeln('# ${recipe.title}');
    if (recipe.notes != null && recipe.notes!.isNotEmpty) {
      buffer.writeln('\n${recipe.notes}\n');
    }
    buffer.writeln(
      '**Prep Time:** ${recipe.prepTimeMinutes} mins | **Cook Time:** ${recipe.cookTimeMinutes} mins | **Servings:** ${recipe.servings}',
    );
    if (recipe.sourceUrl != null && recipe.sourceUrl!.isNotEmpty) {
      buffer.writeln('**Source:** ${recipe.sourceUrl}');
    }
    buffer.writeln('\n## Ingredients');
    for (final ing in ingredients) {
      buffer.writeln('- $ing');
    }
    buffer.writeln('\n## Instructions');
    for (var i = 0; i < instructions.length; i++) {
      buffer.writeln('${i + 1}. ${instructions[i]}');
    }
    return buffer.toString();
  }

  /// Exports recipes belonging to a specific cookbook as JSON.
  Future<String> exportCookbookJson(
    String householdId,
    String cookbookId,
  ) async {
    final recipesList =
        await (db.select(db.recipes)..where(
              (t) =>
                  t.householdId.equals(householdId) &
                  t.cookbookId.equals(cookbookId) &
                  t.deletedAt.isNull(),
            ))
            .get();
    final data = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'cookbookId': cookbookId,
      'recipes': recipesList.map((r) => r.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Exports pantry inventory as CSV.
  Future<String> exportPantryCsv(String householdId) async {
    final pantryList =
        await (db.select(db.pantryItems)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final buffer = StringBuffer();
    buffer.writeln('Name,Zone,Quantity,Unit,Expiration Date');
    for (final item in pantryList) {
      final name = '"${item.name.replaceAll('"', '""')}"';
      final zone = item.storageZone;
      final qty = item.quantity;
      final unit = '"${item.unit.replaceAll('"', '""')}"';
      final exp = item.expirationDate ?? '';
      buffer.writeln('$name,$zone,$qty,$unit,$exp');
    }
    return buffer.toString();
  }

  /// Exports grocery list as formatted plain text / CSV.
  Future<String> exportGroceryText(String householdId) async {
    final groceryList =
        await (db.select(db.groceryItems)..where(
              (t) => t.householdId.equals(householdId) & t.deletedAt.isNull(),
            ))
            .get();
    final buffer = StringBuffer();
    buffer.writeln('CASTIRON GROCERY LIST');
    buffer.writeln('=' * 20);

    final byAisle = <String, List<GroceryItem>>{};
    for (final item in groceryList) {
      byAisle.putIfAbsent(item.aisle, () => []).add(item);
    }

    for (final entry in byAisle.entries) {
      buffer.writeln('\n[${entry.key.toUpperCase()}]');
      for (final item in entry.value) {
        final check = item.isChecked ? '[x]' : '[ ]';
        buffer.writeln('$check ${item.name} (${item.quantity} ${item.unit})');
      }
    }
    return buffer.toString();
  }

  /// Exports encrypted backup container using passphrase.
  Future<String> exportEncryptedBackup(
    String householdId,
    String passphrase,
  ) async {
    final jsonBackup = await exportFullBackupJson(householdId);
    final keyBytes = utf8.encode(passphrase.padRight(32, '0').substring(0, 32));
    final dataBytes = utf8.encode(jsonBackup);

    final encrypted = List<int>.generate(
      dataBytes.length,
      (i) => dataBytes[i] ^ keyBytes[i % keyBytes.length],
    );

    final envelope = {
      'version': 1,
      'algorithm': 'castiron-xor-v1',
      'data': base64Encode(encrypted),
    };
    return json.encode(envelope);
  }

  /// Shares a file or copies text to clipboard.
  Future<void> shareFile(
    String content,
    String fileName,
    String subject,
  ) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(content);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: subject, text: subject),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: content));
    }
  }
}
