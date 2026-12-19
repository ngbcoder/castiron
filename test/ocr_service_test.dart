import 'package:castiron/features/importer/ocr_service.dart';
import 'package:castiron/features/importer/recipe_text_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OcrService.normalizeOcrText', () {
    test('trims lines and collapses blank runs', () {
      final raw =
          '\n\n  Chocolate Chip Scones  \n\n\nIngredients\n'
          '  1 cup flour\n\n\nDirections\nMix and bake.\n\n';
      expect(
        OcrService.normalizeOcrText(raw),
        'Chocolate Chip Scones\n\nIngredients\n1 cup flour\n\n'
        'Directions\nMix and bake.',
      );
    });

    test('empty and whitespace-only input normalize to empty', () {
      expect(OcrService.normalizeOcrText(''), '');
      expect(OcrService.normalizeOcrText('  \n \n\t\n'), '');
    });
  });

  group('OCR text into the local parser', () {
    test('normalized photo text parses as a recipe', () {
      final raw =
          '  Chocolate Chip Scones  \nIngredients\n'
          '1 cup flour\n1/2 tsp salt\nDirections\n'
          'Mix everything and bake for 12 minutes.';
      final draft = RecipeTextParser.parseText(
        OcrService.normalizeOcrText(raw),
        description: 'Imported via on-device OCR',
      );

      expect(draft, isNotNull);
      expect(draft!.name, 'Chocolate Chip Scones');
      expect(draft.description, 'Imported via on-device OCR');
      expect(draft.ingredients.map((i) => i.raw), [
        '1 cup flour',
        '1/2 tsp salt',
      ]);
      expect(draft.instructions.single.text, contains('bake'));
    });
  });
}
