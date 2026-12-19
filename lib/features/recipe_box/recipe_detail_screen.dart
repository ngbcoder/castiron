// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_shape.dart';
import 'cook_mode_screen.dart';
import 'recipe_edit_screen.dart';
import 'recipe_sections.dart';
import 'recipe_export_service.dart';
import 'recipe_scaler.dart';

class RecipeDetailScreen extends ConsumerStatefulWidget {
  final String recipeId;

  const RecipeDetailScreen({super.key, required this.recipeId});

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  int? _currentServings;
  int _lastCookStep = 0;
  final Set<int> _checkedIngredients = {};
  final Set<int> _completedSteps = {};

  int _colorForHash(String text, bool secondary) {
    final hash = (text.hashCode.abs() + (secondary ? 3 : 0));
    const starts = [0xFFE05A47, 0xFF4A7C59, 0xFFE89D25, 0xFFC05621, 0xFF2B6CB0];
    const ends = [0xFFF87171, 0xFF86EFAC, 0xFFFDE047, 0xFFF6AD55, 0xFF63B3ED];
    final list = secondary ? ends : starts;
    return list[hash % list.length];
  }

  Future<void> _toggleFavorite(Recipe recipe) async {
    final db = ref.read(databaseProvider);
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.recipesDao.updateRecipe(
      RecipesCompanion(
        id: Value(recipe.id),
        householdId: Value(recipe.householdId),
        title: Value(recipe.title),
        isFavorite: Value(!recipe.isFavorite),
        updatedAt: Value(now),
      ),
    );
    CastironHaptics.checkboxToggle();
  }

  Future<void> _shareRecipe(Recipe recipe) async {
    final url = recipe.sourceUrl?.trim() ?? '';
    String text;
    if (url.isNotEmpty) {
      text = '${recipe.title}\n\n$url';
    } else {
      List<String> lines = const [];
      try {
        final decoded = json.decode(recipe.ingredientsJson);
        if (decoded is List) {
          lines = decoded.map((e) => e.toString()).toList();
        }
      } catch (_) {}
      text = lines.isEmpty
          ? recipe.title
          : '${recipe.title}\n\n${lines.take(8).join('\n')}';
    }
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, subject: recipe.title),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Recipe copied to clipboard'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _openEditor(Recipe recipe) async {
    final result = await Navigator.of(context).push<dynamic>(
      MaterialPageRoute(builder: (context) => RecipeEditScreen(recipe: recipe)),
    );
    if (!mounted) return;
    if (result == 'deleted') {
      Navigator.of(context).pop();
    }
    // On save (true) the watchRecipe stream rebuilds with new values.
  }

  Future<void> _openCookMode(Recipe recipe, int servings) async {
    final result = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (context) => CookModeScreen(
          recipe: recipe,
          initialServings: servings,
          initialStep: _lastCookStep,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() => _lastCookStep = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(databaseProvider);
    final recipeStream = db.recipesDao.watchRecipe(widget.recipeId);

    return StreamBuilder<Recipe?>(
      stream: recipeStream,
      builder: (context, snapshot) {
        final recipe = snapshot.data;

        if (snapshot.connectionState == ConnectionState.waiting &&
            recipe == null) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (recipe == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Recipe Not Found')),
            body: const Center(child: Text('This recipe no longer exists.')),
          );
        }

        final baseServings = recipe.servings > 0 ? recipe.servings : 4;
        final servings = _currentServings ?? baseServings;
        final scaleRatio = servings / baseServings;

        final ingredients = (json.decode(recipe.ingredientsJson) as List)
            .cast<String>();
        final directions = (json.decode(recipe.instructionsJson) as List)
            .cast<String>();
        // Step numbers count only real steps; section headings
        // (`## …`, and legacy `--- … ---` from older imports) get 0.
        final stepNumbers = <int>[];
        var stepCount = 0;
        for (final line in directions) {
          if (sectionHeadingOf(line) != null) {
            stepNumbers.add(0);
          } else {
            stepNumbers.add(++stepCount);
          }
        }

        final totalTime = (recipe.prepTimeMinutes + recipe.cookTimeMinutes) > 0
            ? (recipe.prepTimeMinutes + recipe.cookTimeMinutes)
            : 30;

        final theme = Theme.of(context);
        final scheme = theme.colorScheme;

        final hasPhoto =
            recipe.photoPath != null && File(recipe.photoPath!).existsSync();

        return Scaffold(
          body: CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: 240,
                pinned: true,
                flexibleSpace: FlexibleSpaceBar(
                  title: Text(
                    recipe.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      shadows: [
                        const Shadow(
                          blurRadius: 8,
                          color: Colors.black54,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasPhoto)
                        Image.file(File(recipe.photoPath!), fit: BoxFit.cover)
                      else
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(_colorForHash(recipe.title, false)),
                                Color(_colorForHash(recipe.title, true)),
                              ],
                            ),
                          ),
                        ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black38,
                              Colors.transparent,
                              Colors.black54,
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.share_outlined, color: Colors.white),
                    tooltip: 'Share recipe',
                    onPressed: () => _shareRecipe(recipe),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    tooltip: 'More options',
                    onSelected: (value) async {
                      if (value == 'export_json') {
                        final jsonStr = const JsonEncoder.withIndent('  ')
                            .convert(recipe.toJson());
                        final exportService = ref.read(
                          recipeExportServiceProvider,
                        );
                        await exportService.shareFile(
                          jsonStr,
                          'recipe_${recipe.title.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}.json',
                          'Export ${recipe.title}',
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'export_json',
                        child: Text('Export recipe as JSON'),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, color: Colors.white),
                    tooltip: 'Edit recipe',
                    onPressed: () => _openEditor(recipe),
                  ),
                  IconButton(
                    icon: Icon(
                      recipe.isFavorite
                          ? Icons.favorite
                          : Icons.favorite_border,
                      color: recipe.isFavorite
                          ? Theme.of(context).colorScheme.primary
                          : Colors.white,
                    ),
                    onPressed: () => _toggleFavorite(recipe),
                  ),
                ],
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Time & Rating Metadata Strip
                      Row(
                        children: [
                          _metaChip(
                            context,
                            icon: Icons.schedule,
                            label: '$totalTime min',
                            sublabel: recipe.prepTimeMinutes > 0
                                ? 'Prep: ${recipe.prepTimeMinutes}m'
                                : null,
                          ),
                          // No rating chip (or star) for unrated recipes.
                          if (recipe.rating > 0) ...[
                            const SizedBox(width: 12),
                            _metaChip(
                              context,
                              icon: Icons.star,
                              iconColor: scheme.tertiary,
                              label: '${recipe.rating}.0',
                            ),
                          ],
                          const Spacer(),
                          if (servings != baseServings)
                            TextButton.icon(
                              onPressed: () {
                                setState(() => _currentServings = baseServings);
                                CastironHaptics.checkboxToggle();
                              },
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Reset Scale'),
                            ),
                        ],
                      ),

                      const SizedBox(height: 24),

                      // Servings Scaling Stepper
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'SERVINGS',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.secondary,
                                    letterSpacing: 1.2,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '$servings servings',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const Spacer(),
                            IconButton.filledTonal(
                              onPressed: servings > 1
                                  ? () {
                                      setState(
                                        () => _currentServings = servings - 1,
                                      );
                                      CastironHaptics.checkboxToggle();
                                    }
                                  : null,
                              icon: const Icon(Icons.remove),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                '$servings',
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            IconButton.filledTonal(
                              onPressed: () {
                                setState(() => _currentServings = servings + 1);
                                CastironHaptics.checkboxToggle();
                              },
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 32),

                      // Ingredients Section
                      Text('Ingredients', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: ingredients.length,
                        separatorBuilder: (context, index) =>
                            const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final rawIngredient = ingredients[index];
                          final parsed = RecipeScaler.parse(rawIngredient);
                          final scaledText = parsed.formatScaled(scaleRatio);
                          final isChecked = _checkedIngredients.contains(index);

                          return CheckboxListTile(
                            value: isChecked,
                            onChanged: (val) {
                              setState(() {
                                if (val == true) {
                                  _checkedIngredients.add(index);
                                } else {
                                  _checkedIngredients.remove(index);
                                }
                              });
                              CastironHaptics.checkboxToggle();
                            },
                            title: Text(
                              scaledText,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                decoration: isChecked
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: isChecked
                                    ? scheme.onSurfaceVariant
                                    : scheme.onSurface,
                              ),
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                          );
                        },
                      ),

                      const SizedBox(height: 32),

                      // Instructions Section
                      Text('Directions', style: theme.textTheme.headlineSmall),
                      const SizedBox(height: 12),
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: directions.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 16),
                        itemBuilder: (context, index) {
                          final stepText = directions[index];
                          final heading = sectionHeadingOf(stepText);
                          if (heading != null) {
                            if (heading.isEmpty) {
                              return const Divider(height: 1);
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                heading,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: scheme.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            );
                          }
                          final isDone = _completedSteps.contains(index);

                          return Material(
                            color: isDone
                                ? scheme.surfaceContainerHigh
                                : scheme.surfaceContainerLowest,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  if (isDone) {
                                    _completedSteps.remove(index);
                                  } else {
                                    _completedSteps.add(index);
                                  }
                                });
                                CastironHaptics.checkboxToggle();
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: isDone
                                          ? scheme.primary
                                          : scheme.secondaryContainer,
                                      child: isDone
                                          ? Icon(
                                              Icons.check,
                                              size: 16,
                                              color: scheme.onPrimary,
                                            )
                                          : Text(
                                              '${stepNumbers[index]}',
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                    color: scheme
                                                        .onSecondaryContainer,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                            ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Text(
                                        stepText,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              decoration: isDone
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                              height: 1.5,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),

                      if (recipe.notes != null && recipe.notes!.isNotEmpty) ...[
                        const SizedBox(height: 32),
                        Text(
                          'Notes & Information',
                          style: theme.textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 12),
                        _notesCard(recipe.notes!, theme, scheme),
                      ],

                      const SizedBox(height: 170),
                    ],
                  ),
                ),
              ),
            ],
          ),
          bottomSheet: Container(
            // viewPadding (not padding): Scaffold strips bottom padding
            // inside bottomSheet, so SafeArea alone lets the button slide
            // under the system nav bar on edge-to-edge devices.
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              color: scheme.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: SizedBox(
              width: double.infinity,
              height: CastironShapes.toolbarHeight,
              child: FilledButton.icon(
                onPressed: () => _openCookMode(recipe, servings),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start Cook Mode'),
                style: FilledButton.styleFrom(shape: const StadiumBorder()),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _notesCard(String notes, ThemeData theme, ColorScheme scheme) {
    final sections = parseNotesSections(notes);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var s = 0; s < sections.length; s++) ...[
            if (sections[s].header != null) ...[
              Text(
                sections[s].header!,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
            ],
            _notesBody(sections[s].body, theme, scheme),
            if (s < sections.length - 1) const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _notesBody(String body, ThemeData theme, ColorScheme scheme) {
    final nutrition = parseNutritionEntries(body);
    if (nutrition != null) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final entry in nutrition)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${entry.label} ',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    TextSpan(
                      text: entry.value,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    final paragraphs = body
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < paragraphs.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Text(
            paragraphs[i].replaceAll('\n', ' '),
            style: theme.textTheme.bodyMedium?.copyWith(
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _metaChip(
    BuildContext context, {
    required IconData icon,
    Color? iconColor,
    required String label,
    String? sublabel,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: iconColor ?? scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (sublabel != null)
                Text(
                  sublabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontSize: 10,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Splits raw recipe notes into sections at markdown-style headers
/// (`#`, `##`, `###` lines), returning each section's header (without
/// the hashes) and body text.
List<({String? header, String body})> parseNotesSections(String notes) {
  final sections = <({String? header, String body})>[];
  final bodyLines = <String>[];
  String? header;

  void flush() {
    final body = bodyLines.join('\n').trim();
    if (header != null || body.isNotEmpty) {
      sections.add((header: header, body: body));
    }
    bodyLines.clear();
    header = null;
  }

  for (final line in notes.split('\n')) {
    final headerMatch = RegExp(r'^#{1,6}\s*(.+)$').firstMatch(line.trim());
    if (headerMatch != null) {
      flush();
      header = headerMatch.group(1)!.trim();
    } else {
      bodyLines.add(line);
    }
  }
  flush();
  return sections;
}

/// Parses a Paprika-style nutrition line
/// ("calories: 339kcal, carbohydrates: 41g, protein: 4g, ...") into
/// label/value entries, or null if [body] is not a nutrition line.
List<({String label, String value})>? parseNutritionEntries(String body) {
  final flat = body.replaceAll('\n', ' ');
  if (!flat.contains('calories:')) return null;
  final entries = <({String label, String value})>[];
  for (final part in flat.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final colon = trimmed.indexOf(':');
    if (colon <= 0) return null;
    final label = trimmed.substring(0, colon).trim();
    final value = trimmed.substring(colon + 1).trim();
    if (label.isEmpty || value.isEmpty) return null;
    entries.add((label: _titleCase(label), value: value));
  }
  return entries.isEmpty ? null : entries;
}

String _titleCase(String text) => text
    .split(' ')
    .map(
      (word) => word.isEmpty
          ? word
          : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
    )
    .join(' ');
