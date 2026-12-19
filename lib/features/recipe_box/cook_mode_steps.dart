import 'fuzzy_duplicates.dart';
import 'recipe_scaler.dart';
import 'recipe_sections.dart';

/// One hands-free cooking step: a single plain-language action.
class CookStep {
  const CookStep({
    required this.text,
    this.ingredientLines = const [],
    this.section,
  });

  /// The step text as written in the recipe (unscaled).
  final String text;

  /// Raw ingredient lines this step references (for strikethrough).
  final List<String> ingredientLines;

  /// Section heading this step belongs to (e.g. "Prep the meat"), or
  /// null if the recipe has no section headings before this step.
  /// Headings are context, never steps themselves.
  final String? section;
}

/// Splits stored instruction lines into single-action cook steps and
/// scales embedded quantities for serving adjustments.
class CookModeSteps {
  /// Splits instruction lines into steps: section headings ("Prep the
  /// meat") are attached to their steps as context instead of becoming
  /// steps, enumerations ("Step 1.", "2)") and bullets are stripped,
  /// newlines and sentence boundaries split actions, and tiny fragments
  /// merge into the previous step.
  static List<CookStep> splitSteps(
    List<String> instructionLines, {
    List<String> ingredients = const [],
  }) {
    final steps = <String>[];
    final sections = <String?>[];
    String? currentSection;
    // True right after a heading: the next fragment starts a new step
    // rather than merging into the previous section's last step.
    var atSectionStart = false;
    for (final line in instructionLines) {
      for (final rawLine in line.split('\n')) {
        final heading = sectionHeadingOf(rawLine);
        if (heading != null) {
          if (heading.isNotEmpty) currentSection = heading;
          atSectionStart = true;
          continue;
        }
        final cleaned = _stripEnumeration(rawLine.trim());
        if (cleaned.isEmpty) continue;
        for (final sentence in _splitSentences(cleaned)) {
          final trimmed = sentence.trim();
          if (trimmed.isEmpty) continue;
          final isFragment =
              trimmed.length < 8 ||
              !(trimmed.endsWith('.') ||
                  trimmed.endsWith('!') ||
                  trimmed.endsWith('?'));
          if (steps.isNotEmpty && isFragment && !atSectionStart) {
            steps[steps.length - 1] = '${steps.last} $trimmed';
          } else {
            steps.add(trimmed);
            sections.add(currentSection);
          }
          atSectionStart = false;
        }
      }
    }
    return [
      for (var i = 0; i < steps.length; i++)
        CookStep(
          text: steps[i],
          ingredientLines: ingredientsForStep(steps[i], ingredients),
          section: sections[i],
        ),
    ];
  }

  /// Ingredient lines (raw, as stored) whose canonical name appears in
  /// [stepText] — the step-scoped strikethrough list.
  static List<String> ingredientsForStep(
    String stepText,
    List<String> ingredientLines,
  ) {
    if (ingredientLines.isEmpty) return const [];
    final stepTokens = _tokens(stepText);
    if (stepTokens.isEmpty) return const [];
    return ingredientLines.where((line) {
      final canonical = FuzzyDuplicates.canonicalIngredientName(line);
      if (canonical.isEmpty) return false;
      final canonicalTokens = canonical.split(' ');
      if (canonicalTokens.every(stepTokens.contains)) return true;
      // Head-token match (#83): steps usually name the head ingredient
      // only — "add the sugar" must resolve "granulated sugar", "add oil"
      // must resolve "olive oil". The head is the last canonical token.
      return stepTokens.contains(canonicalTokens.last);
    }).toList();
  }

  /// Scales quantities that carry a unit ("2 cups flour" ×2 ->
  /// "4 cups flour"). Bare numbers (times, temperatures, counts) are
  /// left alone — only unit-bearing amounts scale.
  static String scaleStepText(String text, double ratio) {
    if (ratio == 1.0) return text;
    final pattern = RegExp(
      r'(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)\s*'
      r'(cups?|tablespoons?|tbsp\.?|teaspoons?|tsp\.?|ounces?|oz\.?|pounds?|lbs?\.?|grams?|g\.?|kilograms?|kg\.?|milliliters?|ml\.?|liters?|litres?|pinch(?:es)?|cloves?|slices?|cans?|packages?|bunch(?:es)?)\b',
      caseSensitive: false,
    );
    return text.replaceAllMapped(pattern, (match) {
      final qty = _parseQuantity(match.group(1)!);
      if (qty == null) return match.group(0)!;
      final unit = match.group(2)!;
      return '${ParsedIngredient.formatFraction(qty * ratio)} $unit';
    });
  }

  static double? _parseQuantity(String text) {
    final trimmed = text.trim();
    final mixed = RegExp(r'^(\d+)\s+(\d+)/(\d+)$').firstMatch(trimmed);
    if (mixed != null) {
      final whole = double.tryParse(mixed.group(1)!);
      final num = double.tryParse(mixed.group(2)!);
      final den = double.tryParse(mixed.group(3)!);
      if (whole == null || num == null || den == null || den == 0) {
        return null;
      }
      return whole + num / den;
    }
    final fraction = RegExp(r'^(\d+)/(\d+)$').firstMatch(trimmed);
    if (fraction != null) {
      final num = double.tryParse(fraction.group(1)!);
      final den = double.tryParse(fraction.group(2)!);
      if (num == null || den == null || den == 0) return null;
      return num / den;
    }
    return double.tryParse(trimmed);
  }

  static String _stripEnumeration(String line) {
    var result = line;
    result = result.replaceFirst(
      RegExp(r'^\s*(?:step\s*)?\d{1,2}\s*[.)]\s*', caseSensitive: false),
      '',
    );
    result = result.replaceFirst(RegExp(r'^\s*[•\-*]\s*'), '');
    return result.trim();
  }

  static List<String> _splitSentences(String text) {
    final sentences = <String>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char != '.' && char != '!' && char != '?') continue;
      // Boundary: punctuation + space + uppercase letter/digit.
      if (i + 2 < text.length &&
          text[i + 1] == ' ' &&
          _isSentenceStart(text[i + 2])) {
        sentences.add(text.substring(start, i + 1));
        start = i + 2;
        i += 1;
      }
    }
    if (start < text.length) sentences.add(text.substring(start));
    return sentences.isEmpty ? [text] : sentences;
  }

  static bool _isSentenceStart(String char) {
    final code = char.codeUnitAt(0);
    final isUpper = code >= 65 && code <= 90;
    final isDigit = code >= 48 && code <= 57;
    return isUpper || isDigit;
  }

  static Set<String> _tokens(String text) {
    final folded = text.toLowerCase();
    return folded
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .split(' ')
        .where((t) => t.isNotEmpty)
        .map(_singularize)
        .toSet();
  }

  static String _singularize(String token) {
    if (token.length > 3 &&
        token.endsWith('s') &&
        !token.endsWith('ss') &&
        !token.endsWith('us') &&
        !token.endsWith('is')) {
      return token.substring(0, token.length - 1);
    }
    return token;
  }
}
