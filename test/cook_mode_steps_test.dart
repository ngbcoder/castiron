import 'package:flutter_test/flutter_test.dart';
import 'package:castiron/features/recipe_box/cook_mode_steps.dart';

void main() {
  group('splitSteps', () {
    test('splits numbered lines into single actions', () {
      final steps = CookModeSteps.splitSteps([
        'Step 1. Preheat the oven to 350 degrees. Grease the pan.',
        '2) Mix the flour and sugar. Add the eggs.',
      ]);

      expect(steps.map((s) => s.text), [
        'Preheat the oven to 350 degrees.',
        'Grease the pan.',
        'Mix the flour and sugar.',
        'Add the eggs.',
      ]);
    });

    test('scopes ingredients to the steps that mention them', () {
      final steps = CookModeSteps.splitSteps(
        ['Chop the onion. Add the basil leaves and simmer. Served hot.'],
        ingredients: ['2 cups chopped fresh basil', '1 tsp salt'],
      );

      final basilStep = steps.firstWhere((s) => s.text.contains('basil'));
      expect(basilStep.ingredientLines, ['2 cups chopped fresh basil']);
      final first = steps.first;
      expect(first.ingredientLines, isEmpty);
    });

    test('resolves "granulated sugar" from a plain sugar mention (#83)', () {
      final lines = CookModeSteps.ingredientsForStep(
        'Add the sugar and stir.',
        ['1 cup granulated sugar', '1 tsp salt'],
      );

      expect(lines, ['1 cup granulated sugar']);
    });

    test('head-token match does not fire for unrelated ingredients', () {
      final lines = CookModeSteps.ingredientsForStep('Whisk the flour well.', [
        '1 cup granulated sugar',
        '2 tbsp olive oil',
      ]);

      expect(lines, isEmpty);
    });

    test('empty input yields no steps', () {
      expect(CookModeSteps.splitSteps(const []), isEmpty);
      expect(CookModeSteps.splitSteps(const ['', '  ']), isEmpty);
    });

    test('legacy --- headings are context, not steps', () {
      final steps = CookModeSteps.splitSteps([
        '--- Prep the meat ---',
        'Chop the meat into cubes. Season well.',
        '--- Cook it ---',
        'Sear the meat until browned.',
      ]);

      expect(steps.map((s) => s.text), [
        'Chop the meat into cubes.',
        'Season well.',
        'Sear the meat until browned.',
      ]);
      expect(steps.map((s) => s.section), [
        'Prep the meat',
        'Prep the meat',
        'Cook it',
      ]);
    });

    test('markdown headings are context, not steps', () {
      final steps = CookModeSteps.splitSteps([
        '## Prep the meat',
        'Chop the meat into cubes.',
        '## Cook it',
        'Sear the meat until browned.',
      ]);

      expect(steps.map((s) => s.text), [
        'Chop the meat into cubes.',
        'Sear the meat until browned.',
      ]);
      expect(steps.map((s) => s.section), ['Prep the meat', 'Cook it']);
    });

    test('heading text is not glued onto the previous step', () {
      final steps = CookModeSteps.splitSteps([
        'Marinate the chicken for 20 minutes.',
        '--- Grill it ---',
        'Preheat the grill.',
      ]);

      expect(steps.map((s) => s.text), [
        'Marinate the chicken for 20 minutes.',
        'Preheat the grill.',
      ]);
      expect(steps.last.section, 'Grill it');
    });

    test('a fragment after a heading starts a new step', () {
      final steps = CookModeSteps.splitSteps([
        'Marinate the chicken for 20 minutes.',
        '## Grill it',
        'Grill it hot and fast',
      ]);

      expect(steps, hasLength(2));
      expect(steps.last.text, 'Grill it hot and fast');
      expect(steps.last.section, 'Grill it');
    });

    test('bare separators are skipped, not narrated', () {
      final steps = CookModeSteps.splitSteps([
        'Stir the sauce.',
        '---',
        'Serve warm.',
      ]);

      expect(steps.map((s) => s.text), ['Stir the sauce.', 'Serve warm.']);
    });
  });

  group('scaleStepText', () {
    test('scales unit-bearing quantities only', () {
      expect(
        CookModeSteps.scaleStepText(
          'Add 2 cups flour and bake 12 minutes at 350 degrees',
          2,
        ),
        'Add 4 cups flour and bake 12 minutes at 350 degrees',
      );
    });

    test('scales fractions', () {
      expect(
        CookModeSteps.scaleStepText('Stir in 1/2 tsp vanilla', 2),
        'Stir in 1 tsp vanilla',
      );
    });

    test('ratio 1 returns text unchanged', () {
      const text = 'Add 2 cups flour';
      expect(CookModeSteps.scaleStepText(text, 1), text);
    });
  });
}
