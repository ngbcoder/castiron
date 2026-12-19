import 'recipe_schema.dart';

class RecipeTextParser {
  /// Parses arbitrary plain text (clipboard, web share, OCR) into a [RecipeDraft].
  static RecipeDraft? parseText(
    String text, {
    String? sourceUrl,
    String description = 'Imported via clipboard / text parser',
  }) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.isEmpty) return null;

    String name = lines.first;
    if (name.startsWith('#')) {
      name = name.replaceFirst(RegExp(r'^#+\s*'), '');
    }
    if (name.length > 200) {
      name = name.substring(0, 200);
    }

    int prepMinutes = 15;
    int cookMinutes = 30;
    int servings = 4;

    final ingredients = <RecipeIngredientDraft>[];
    final instructions = <RecipeInstructionDraft>[];

    bool inIngredients = false;
    bool inInstructions = false;

    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();

      // Check for metadata
      if (lower.contains('prep') && lower.contains('min')) {
        final match = RegExp(r'(\d+)').firstMatch(lower);
        if (match != null) {
          prepMinutes = int.tryParse(match.group(1)!) ?? prepMinutes;
        }
        continue;
      }
      if (lower.contains('cook') && lower.contains('min')) {
        final match = RegExp(r'(\d+)').firstMatch(lower);
        if (match != null) {
          cookMinutes = int.tryParse(match.group(1)!) ?? cookMinutes;
        }
        continue;
      }
      if (lower.contains('serv') || lower.contains('yield')) {
        final match = RegExp(r'(\d+)').firstMatch(lower);
        if (match != null) {
          servings = int.tryParse(match.group(1)!) ?? servings;
        }
        continue;
      }

      // Check for section headers
      if (lower.contains('ingredient') || lower.startsWith('ingredients:')) {
        inIngredients = true;
        inInstructions = false;
        continue;
      }
      if (lower.contains('direction') ||
          lower.contains('instruction') ||
          lower.contains('method') ||
          lower.startsWith('steps:')) {
        inIngredients = false;
        inInstructions = true;
        continue;
      }

      // Populate based on active section
      if (inIngredients) {
        final cleanLine = line.replaceFirst(RegExp(r'^[-*•]\s*'), '');
        if (cleanLine.isNotEmpty) {
          ingredients.add(
            RecipeIngredientDraft(raw: cleanLine, name: cleanLine),
          );
        }
      } else if (inInstructions) {
        final cleanLine = line.replaceFirst(
          RegExp(r'^(?:step\s*\d+|\d+[.)]\s*[-*•]?)\s*', caseSensitive: false),
          '',
        );
        if (cleanLine.isNotEmpty) {
          instructions.add(
            RecipeInstructionDraft(
              stepNumber: instructions.length + 1,
              text: cleanLine,
            ),
          );
        }
      } else {
        // Fallback heuristic if no section header triggered yet
        if (line.contains('cup') ||
            line.contains('tbsp') ||
            line.contains('tsp') ||
            line.contains('g') ||
            line.contains('oz') ||
            line.startsWith('-') ||
            line.startsWith('•')) {
          final cleanLine = line.replaceFirst(RegExp(r'^[-*•]\s*'), '');
          ingredients.add(
            RecipeIngredientDraft(raw: cleanLine, name: cleanLine),
          );
        } else {
          instructions.add(
            RecipeInstructionDraft(
              stepNumber: instructions.length + 1,
              text: line,
            ),
          );
        }
      }
    }

    if (ingredients.isEmpty) {
      ingredients.add(
        const RecipeIngredientDraft(
          raw: '1 recipe ingredients',
          name: 'Ingredients',
        ),
      );
    }
    if (instructions.isEmpty) {
      instructions.add(
        const RecipeInstructionDraft(stepNumber: 1, text: 'Prepare and serve.'),
      );
    }

    final payload = {
      'name': name,
      'description': description,
      'prepTimeMinutes': prepMinutes,
      'cookTimeMinutes': cookMinutes,
      'servings': servings,
      'ingredients': [
        for (final ing in ingredients)
          {
            'raw': ing.raw,
            'name': ing.name,
            if (ing.quantity != null) 'quantity': ing.quantity,
            if (ing.unit != null) 'unit': ing.unit,
          },
      ],
      'instructions': [
        for (final inst in instructions)
          {
            'stepNumber': inst.stepNumber,
            'text': inst.text,
            'detectedTimerSeconds': inst.detectedTimerSeconds,
          },
      ],
    };

    final validation = RecipeSchema.validate(payload);
    if (!validation.isValid) return null;

    return RecipeDraft.fromJson(payload);
  }

  /// Checks if text looks like a recipe (contains cooking terms, ingredients, or measurements).
  static bool looksLikeRecipe(String text) {
    final lower = text.toLowerCase();
    return lower.contains('ingredient') ||
        lower.contains('direction') ||
        lower.contains('instruction') ||
        lower.contains('cup') ||
        lower.contains('tbsp') ||
        lower.contains('tsp') ||
        lower.contains('prep') ||
        lower.contains('cook') ||
        lower.contains('serves');
  }
}
