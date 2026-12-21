import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';

/// Helper to pre-populate starter sample recipes into the local SQLite
/// database on fresh installs so new users see immediate recipes in their box.
class SampleRecipes {
  static Future<void> seedIfEmpty(
    AppDatabase db,
    String householdId,
  ) async {
    final existing = await db.recipesDao.getRecipes(householdId);
    if (existing.isNotEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;

    final samples = [
      RecipesCompanion.insert(
        id: const Uuid().v4(),
        householdId: householdId,
        title: 'Tuscan Garlic Butter Pasta',
        servings: const Value(4),
        prepTimeMinutes: const Value(10),
        cookTimeMinutes: const Value(15),
        ingredientsJson: json.encode([
          '1 lb fettuccine or penne pasta',
          '4 cloves garlic, minced',
          '1/2 cup heavy cream',
          '1/2 cup grated parmesan cheese',
          '2 tbsp unsalted butter',
          '1 tbsp extra virgin olive oil',
          '1/2 cup sun-dried tomatoes, chopped',
          '2 cups fresh baby spinach',
          'Salt & freshly cracked black pepper to taste',
        ]),
        instructionsJson: json.encode([
          '## Prep work',
          'Bring a large pot of salted water to a boil and cook pasta according to package instructions until al dente. Reserve 1/2 cup pasta water before draining.',
          '## Cook the sauce',
          'Heat butter and olive oil in a skillet over medium heat. Add minced garlic and sauté for 1 minute until fragrant.',
          'Stir in sun-dried tomatoes and heavy cream. Simmer gently for 3-4 minutes until slightly thickened.',
          'Add fresh spinach and grated parmesan cheese. Stir until spinach is wilted and cheese melts into a smooth cream sauce.',
          '## Combine & serve',
          'Toss drained pasta into the sauce, adding reserved pasta water as needed to coat nicely. Season with salt and pepper to taste.',
        ]),
        notes: const Value(
          'A rich 20-minute weeknight dinner favorite. Serve with warm crusty bread.',
        ),
        rating: const Value(5),
        isFavorite: const Value(true),
        updatedAt: now,
      ),
      RecipesCompanion.insert(
        id: const Uuid().v4(),
        householdId: householdId,
        title: 'Cast Iron Skillet Ribeye Steak',
        servings: const Value(2),
        prepTimeMinutes: const Value(15),
        cookTimeMinutes: const Value(10),
        ingredientsJson: json.encode([
          '2 thick-cut ribeye steaks (12 oz each)',
          '2 tbsp coarse kosher salt',
          '1 tbsp cracked black pepper',
          '2 tbsp avocado oil or vegetable oil',
          '3 tbsp unsalted butter',
          '4 cloves garlic, crushed',
          '3 sprigs fresh thyme',
          '2 sprigs fresh rosemary',
        ]),
        instructionsJson: json.encode([
          '## Prep the steak',
          'Remove steaks from refrigerator 30 minutes before cooking. Pat completely dry with paper towels and season generously with salt and pepper.',
          '## Sear',
          'Heat a heavy cast iron skillet over high heat until smoking hot. Add oil to coat the bottom.',
          'Place steaks in the skillet. Sear undisturbed for 3 minutes until a rich brown crust forms, then flip.',
          '## Butter baste',
          'Add butter, crushed garlic, thyme, and rosemary to the pan. Tilting the skillet slightly, spoon melted garlic herb butter continuously over the steaks for 2-3 minutes.',
          '## Rest',
          'Transfer steaks to a cutting board and rest for 5-10 minutes before slicing against the grain.',
        ]),
        notes: const Value(
          'Basting with fresh herbs and butter gives steakhouses-quality crust and flavor.',
        ),
        rating: const Value(5),
        isFavorite: const Value(true),
        updatedAt: now,
      ),
      RecipesCompanion.insert(
        id: const Uuid().v4(),
        householdId: householdId,
        title: 'Classic Chocolate Chip Cookies',
        servings: const Value(24),
        prepTimeMinutes: const Value(15),
        cookTimeMinutes: const Value(10),
        ingredientsJson: json.encode([
          '2 1/4 cups all-purpose flour',
          '1 tsp baking soda',
          '1 tsp salt',
          '1 cup unsalted butter, softened',
          '3/4 cup granulated sugar',
          '3/4 cup packed brown sugar',
          '1 tsp pure vanilla extract',
          '2 large eggs',
          '2 cups semi-sweet chocolate chips',
        ]),
        instructionsJson: json.encode([
          '## Mix ingredients',
          'Preheat oven to 375°F (190°C). Combine flour, baking soda, and salt in a small bowl.',
          'In a large bowl, beat softened butter, granulated sugar, brown sugar, and vanilla extract until creamy.',
          'Add eggs one at a time, beating well after each. Gradually beat in flour mixture.',
          '## Bake',
          'Fold in chocolate chips. Drop rounded tablespoons of dough onto ungreased baking sheets.',
          'Bake for 9 to 11 minutes until golden brown. Cool on baking sheets for 2 minutes before transferring to wire racks.',
        ]),
        notes: const Value(
          'Crispy edges with soft chewy centers. For extra chewiness, chill dough for 1 hour before baking.',
        ),
        rating: const Value(5),
        isFavorite: const Value(false),
        updatedAt: now,
      ),
      RecipesCompanion.insert(
        id: const Uuid().v4(),
        householdId: householdId,
        title: 'Garden Fresh Caprese Salad',
        servings: const Value(4),
        prepTimeMinutes: const Value(10),
        cookTimeMinutes: const Value(0),
        ingredientsJson: json.encode([
          '4 large ripe heirloom tomatoes, sliced',
          '16 oz fresh mozzarella cheese, sliced',
          '1 cup fresh basil leaves',
          '3 tbsp extra virgin olive oil',
          '2 tbsp aged balsamic glaze',
          'Sea salt & freshly ground black pepper to taste',
        ]),
        instructionsJson: json.encode([
          '## Assemble',
          'On a large serving platter, alternate overlapping slices of ripe tomatoes and fresh mozzarella cheese.',
          'Tuck fresh basil leaves between tomato and mozzarella slices.',
          'Drizzle generously with extra virgin olive oil and aged balsamic glaze.',
          'Season with sea salt and black pepper just before serving.',
        ]),
        notes: const Value(
          'Best prepared with peak summer tomatoes and high-quality olive oil.',
        ),
        rating: const Value(4),
        isFavorite: const Value(false),
        updatedAt: now,
      ),
    ];

    for (final sample in samples) {
      await db.recipesDao.insertRecipe(sample);
    }
  }
}
