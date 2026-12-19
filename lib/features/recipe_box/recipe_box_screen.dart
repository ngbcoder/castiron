// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/database_provider.dart';
import '../../shell/castiron_wordmark.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_shape.dart';
import '../importer/import_dialog.dart';
import '../sync/household_screen.dart';
import 'advanced_search_sheet.dart';
import 'duplicate_review_screen.dart';
import 'fuzzy_duplicates.dart';
import 'recipe_detail_screen.dart';
import 'recipe_summary.dart';

/// Recipe Box destination: searchable catalog with cookbook strip
/// and recipe list. Populated from SQLite database.
class RecipeBoxScreen extends ConsumerStatefulWidget {
  const RecipeBoxScreen({super.key});

  @override
  ConsumerState<RecipeBoxScreen> createState() => _RecipeBoxScreenState();
}

class _RecipeBoxScreenState extends ConsumerState<RecipeBoxScreen> {
  final TextEditingController _searchController = TextEditingController();
  AdvancedSearchCriteria _criteria = const AdvancedSearchCriteria();
  Set<String> _dismissedDuplicatePairs = {};
  bool _loadingSample = false;

  static const String _dismissedPairsKey = 'castiron_dismissed_duplicate_pairs';

  @override
  void initState() {
    super.initState();
    _loadDismissedPairs();
  }

  Future<void> _loadDismissedPairs() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_dismissedPairsKey);
    if (saved != null && mounted) {
      setState(() => _dismissedDuplicatePairs = saved.toSet());
    }
  }

  Future<void> _saveDismissedPairs(Set<String> pairs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_dismissedPairsKey, pairs.toList());
  }

  Future<void> _openDuplicateReview() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => DuplicateReviewScreen(
          dismissedPairs: _dismissedDuplicatePairs,
          onDismissedChanged: (pairs) {
            _saveDismissedPairs(pairs);
            if (mounted) setState(() => _dismissedDuplicatePairs = pairs);
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int _colorForHash(String text, bool secondary) {
    final hash = (text.hashCode.abs() + (secondary ? 3 : 0));
    const starts = [
      0xFFE05A47, // Warm Tomato
      0xFF4A7C59, // Sage Herb
      0xFFE89D25, // Saffron Gold
      0xFFC05621, // Burnt Orange
      0xFF2B6CB0, // Deep Blue
    ];
    const ends = [0xFFF87171, 0xFF86EFAC, 0xFFFDE047, 0xFFF6AD55, 0xFF63B3ED];
    final list = secondary ? ends : starts;
    return list[hash % list.length];
  }

  Future<void> _openAdvancedSearch(List<CookbookSummary> cookbooks) async {
    final result = await showAdvancedSearchSheet(
      context: context,
      currentCriteria: _criteria,
      cookbooks: cookbooks,
    );
    if (result != null) {
      setState(() => _criteria = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipesAsync = ref.watch(recipesStreamProvider);
    final cookbooksAsync = ref.watch(cookbooksStreamProvider);

    final recipesList = recipesAsync.value ?? [];
    final cookbooksList = cookbooksAsync.value ?? [];

    final cookbookNameMap = {for (final cb in cookbooksList) cb.id: cb.name};

    final summaries = recipesList.map((r) {
      final cookbookName = r.cookbookId != null
          ? (cookbookNameMap[r.cookbookId] ?? 'Custom')
          : 'General';
      final totalTime = (r.prepTimeMinutes + r.cookTimeMinutes) > 0
          ? (r.prepTimeMinutes + r.cookTimeMinutes)
          : 30;

      return RecipeSummary(
        id: r.id,
        title: r.title,
        cookbook: cookbookName,
        totalMinutes: totalTime,
        rating: r.rating.toDouble(),
        servings: r.servings,
        isFavorite: r.isFavorite,
        isInPantry: false,
        gradientStart: _colorForHash(r.title, false),
        gradientEnd: _colorForHash(r.title, true),
        photoPath: r.photoPath,
      );
    }).toList();

    final cookbookSummaries = cookbooksList.map((cb) {
      final cookbookRecipes = recipesList
          .where((r) => r.cookbookId == cb.id)
          .toList();
      final count = cookbookRecipes.length;
      final sampleRecipe =
          cookbookRecipes
              .where(
                (r) => r.photoPath != null && File(r.photoPath!).existsSync(),
              )
              .firstOrNull ??
          (cookbookRecipes.isNotEmpty ? cookbookRecipes.first : null);
      return CookbookSummary(
        name: cb.name,
        recipeCount: count,
        gradientStart: _colorForHash(cb.name, false),
        gradientEnd: _colorForHash(cb.name, true),
        sampleRecipePhotoPath: sampleRecipe?.photoPath,
      );
    }).toList();

    final duplicateCount = FuzzyDuplicates.findProbableDuplicatePairs(
      recipesList.map(RecipeDuplicateCandidate.fromRecipe),
    ).where((p) => !_dismissedDuplicatePairs.contains(p.key)).length;

    final visible = filterRecipes(summaries, criteria: _criteria);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _header(context, duplicateCount)),
          if (recipesList.isEmpty)
            SliverToBoxAdapter(child: _welcomeEmptyState(context))
          else ...[
            SliverToBoxAdapter(child: _searchRow(context, cookbookSummaries)),
            SliverToBoxAdapter(child: _chips(context)),
            if (_criteria.selectedCookbook != null &&
                _criteria.selectedCookbook!.isNotEmpty)
              SliverToBoxAdapter(child: _activeCookbookBanner(context)),
            if (cookbookSummaries.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _sectionHead(
                  context,
                  'Cookbooks',
                  '${cookbookSummaries.length} TOTAL',
                ),
              ),
              SliverToBoxAdapter(child: _cookbooks(context, cookbookSummaries)),
            ],
            SliverToBoxAdapter(
              child: _sectionHead(context, 'Recent recipes', 'SORT'),
            ),
            if (visible.isEmpty)
              SliverToBoxAdapter(child: _emptyState(context))
            else
              SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: _recipeCard(context, visible[index]),
                ),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
      floatingActionButton: _addRecipePill(context),
    );
  }

  Widget _header(BuildContext context, int duplicateCount) {
    final theme = Theme.of(context);
    final topPadding = MediaQuery.of(context).padding.top;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, topPadding + 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand row: Castiron wordmark top-left, actions top-right.
          Row(
            children: [
              const CastironWordmark(),
              const Spacer(),
              Badge(
                isLabelVisible: duplicateCount > 0,
                label: Text('$duplicateCount'),
                child: IconButton.filledTonal(
                  onPressed: _openDuplicateReview,
                  icon: const Icon(Icons.copy_all_outlined),
                  tooltip: 'Possible duplicates',
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const HouseholdScreen(),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(20),
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: theme.colorScheme.secondary,
                  child: Icon(
                    Icons.settings_outlined,
                    color: theme.colorScheme.onSecondary,
                    size: 20,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _searchRow(BuildContext context, List<CookbookSummary> cookbooks) {
    final scheme = Theme.of(context).colorScheme;
    final pillBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(23),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              onChanged: (val) {
                setState(() => _criteria = _criteria.copyWith(query: val));
              },
              decoration: InputDecoration(
                hintText: 'Search recipes, ingredients\u2026',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: scheme.surfaceContainerLowest,
                border: pillBorder,
                enabledBorder: pillBorder,
                focusedBorder: pillBorder.copyWith(
                  borderSide: BorderSide(color: scheme.primary, width: 1.5),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Badge(
            isLabelVisible: _criteria.hasActiveFilters,
            child: IconButton.filledTonal(
              onPressed: () => _openAdvancedSearch(cookbooks),
              icon: const Icon(Icons.tune),
              tooltip: 'Advanced Filters',
            ),
          ),
        ],
      ),
    );
  }

  Widget _activeCookbookBanner(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Chip(
        label: Text('Cookbook: ${_criteria.selectedCookbook}'),
        deleteIcon: const Icon(Icons.close, size: 16),
        onDeleted: () {
          setState(() => _criteria = _criteria.copyWith(clearCookbook: true));
          CastironHaptics.checkboxToggle();
        },
        backgroundColor: scheme.secondaryContainer,
        labelStyle: TextStyle(color: scheme.onSecondaryContainer),
      ),
    );
  }

  Widget _chips(BuildContext context) {
    const labels = {
      RecipeFilter.all: 'All recipes',
      RecipeFilter.favorites: 'Favorites',
      RecipeFilter.under30Min: 'Under 30 min',
      RecipeFilter.pantryMatch: 'Pantry match',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final filter in RecipeFilter.values) ...[
              ChoiceChip(
                label: Text(labels[filter]!),
                avatar: filter == RecipeFilter.favorites
                    ? const Icon(Icons.favorite, size: 14)
                    : null,
                selected: _criteria.chipFilter == filter,
                onSelected: (_) {
                  setState(
                    () => _criteria = _criteria.copyWith(chipFilter: filter),
                  );
                  CastironHaptics.checkboxToggle();
                },
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionHead(BuildContext context, String title, String action) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(fontSize: 20),
          ),
          const Spacer(),
          Text(
            action,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cookbooks(BuildContext context, List<CookbookSummary> cookbooks) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 124,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cookbooks.length,
        separatorBuilder: (context, index) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final cookbook = cookbooks[index];
          final isSelected =
              _criteria.selectedCookbook?.toLowerCase() ==
              cookbook.name.toLowerCase();

          return InkWell(
            onTap: () {
              setState(() {
                if (isSelected) {
                  _criteria = _criteria.copyWith(clearCookbook: true);
                } else {
                  _criteria = _criteria.copyWith(
                    selectedCookbook: cookbook.name,
                  );
                }
              });
              CastironHaptics.checkboxToggle();
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              width: 104,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isSelected
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected ? scheme.primary : scheme.outlineVariant,
                  width: isSelected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final imageHeight = constraints.maxHeight < 54
                            ? constraints.maxHeight
                            : 54.0;
                        return SizedBox(
                          height: imageHeight,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child:
                                cookbook.sampleRecipePhotoPath != null &&
                                    File(cookbook.sampleRecipePhotoPath!)
                                        .existsSync()
                                ? Image.file(
                                    File(cookbook.sampleRecipePhotoPath!),
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    height: double.infinity,
                                  )
                                : Container(
                                    key: const ValueKey('cookbook_image'),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(cookbook.gradientStart),
                                          Color(cookbook.gradientEnd),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    cookbook.name,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${cookbook.recipeCount} recipe${cookbook.recipeCount == 1 ? '' : 's'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _recipeCard(BuildContext context, RecipeSummary recipe) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final hasPhoto =
        recipe.photoPath != null && File(recipe.photoPath!).existsSync();

    return Material(
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: CastironShapes.cardBorderRadius,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => RecipeDetailScreen(recipeId: recipe.id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  image: hasPhoto
                      ? DecorationImage(
                          image: FileImage(File(recipe.photoPath!)),
                          fit: BoxFit.cover,
                        )
                      : null,
                  gradient: hasPhoto
                      ? null
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(recipe.gradientStart),
                            Color(recipe.gradientEnd),
                          ],
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 17,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_outlined,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text('${recipe.totalMinutes} min', style: metaStyle),
                        // No star for unrated recipes.
                        if (recipe.rating > 0) ...[
                          const SizedBox(width: 10),
                          Icon(Icons.star, size: 14, color: scheme.tertiary),
                          const SizedBox(width: 4),
                          Text(
                            recipe.rating.toStringAsFixed(1),
                            style: metaStyle?.copyWith(
                              color: scheme.tertiary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        if (recipe.isFavorite) ...[
                          const SizedBox(width: 10),
                          Icon(Icons.favorite, size: 14, color: scheme.primary),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One-tap first-run samples so a fresh box is never an empty dead end.
  Future<void> _loadSampleRecipes() async {
    setState(() => _loadingSample = true);
    try {
      final result = await importSampleRecipes(
        db: ref.read(databaseProvider),
        householdId: ref.read(currentHouseholdIdProvider),
      );
      CastironHaptics.checkboxToggle();
      if (!mounted) return;
      final skippedNote = result.skipped > 0
          ? ' (${result.skipped} already in your box)'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Added ${result.imported} sample recipes$skippedNote!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load sample recipes: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingSample = false);
    }
  }

  Widget _welcomeEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 32),
      child: Center(
        child: Column(
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: scheme.secondaryContainer,
              child: Icon(
                Icons.menu_book_outlined,
                size: 40,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text('No recipes yet', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(
              'Import a Paprika export, load a few samples, or add your\nfirst recipe to start your Recipe Box.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => showRecipeImportSheet(context),
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('Import Recipes'),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _loadingSample ? null : _loadSampleRecipes,
              icon: _loadingSample
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_stories_outlined),
              label: Text(
                _loadingSample ? 'Adding samples…' : 'Load sample recipes',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.search_off,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'No recipes match your search',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Try a different search or filter.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addRecipePill(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Material(
      color: scheme.primary,
      borderRadius: CastironShapes.toolbarBorderRadius,
      elevation: 6,
      shadowColor: scheme.primary.withValues(alpha: 0.35),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: CastironShapes.toolbarHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: () => showRecipeImportSheet(context),
              icon: Icon(Icons.add, color: scheme.onPrimary),
              label: Text(
                'Add recipe',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onPrimary,
                  fontSize: 15,
                ),
              ),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onPrimary,
                padding: const EdgeInsets.symmetric(horizontal: 20),
              ),
            ),
            Container(
              width: 36,
              height: 36,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: scheme.onPrimary.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                onPressed: () => showRecipeImportSheet(context),
                icon: Icon(
                  Icons.expand_more,
                  size: 18,
                  color: scheme.onPrimary,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
