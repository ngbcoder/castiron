// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../theme/app_motion.dart';
import 'fuzzy_duplicates.dart';
import 'recipe_edit_service.dart';
import 'recipe_sections.dart';

/// Full-screen editor for a new or existing recipe. Saving persists through
/// [RecipeEditService] (with a sync mutation); deleting soft-deletes
/// with a sync tombstone. Pops `true` on save, `'deleted'` on delete.
class RecipeEditScreen extends ConsumerStatefulWidget {
  const RecipeEditScreen({super.key, required this.recipe});

  /// Blank editor for creating a recipe from scratch.
  const RecipeEditScreen.create({super.key}) : recipe = null;

  /// The recipe being edited, or null in create mode (controllers start
  /// blank and saving inserts a new recipe instead of updating one).
  final Recipe? recipe;

  @override
  ConsumerState<RecipeEditScreen> createState() => _RecipeEditScreenState();
}

class _RecipeEditScreenState extends ConsumerState<RecipeEditScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _servingsController;
  late final TextEditingController _prepController;
  late final TextEditingController _cookController;
  late final TextEditingController _sourceUrlController;
  late final TextEditingController _ingredientsController;
  late final TextEditingController _instructionsController;
  late final TextEditingController _notesController;

  String? _cookbookId;

  /// Id the new recipe will carry in create mode, generated upfront so a
  /// picked photo can be copied under it before saving.
  late final String _newRecipeId = const Uuid().v4();
  int _rating = 0;
  bool _isFavorite = false;
  String? _pickedPhotoPath;
  bool _removePhoto = false;
  bool _saving = false;
  String? _error;

  String? get _currentPhotoPath =>
      _pickedPhotoPath ?? (_removePhoto ? null : widget.recipe?.photoPath);

  @override
  void initState() {
    super.initState();
    final recipe = widget.recipe;
    _titleController = TextEditingController(text: recipe?.title ?? '');
    _servingsController = TextEditingController(
      text: '${recipe != null && recipe.servings > 0 ? recipe.servings : 4}',
    );
    _prepController = TextEditingController(
      text: '${recipe?.prepTimeMinutes ?? 0}',
    );
    _cookController = TextEditingController(
      text: '${recipe?.cookTimeMinutes ?? 0}',
    );
    _sourceUrlController = TextEditingController(text: recipe?.sourceUrl ?? '');
    _ingredientsController = TextEditingController(
      text: recipe == null
          ? ''
          : RecipeDuplicateCandidate.parseIngredientLines(
              recipe.ingredientsJson,
            ).join('\n'),
    );
    _instructionsController = TextEditingController(
      // Canonicalise legacy `--- Heading ---` lines to `## Heading`
      // (and drop bare separators) so saving cleans them up.
      text: recipe == null
          ? ''
          : canonicalInstructionLines(
              RecipeDuplicateCandidate.parseIngredientLines(
                recipe.instructionsJson,
              ),
            ).join('\n'),
    );
    _notesController = TextEditingController(text: recipe?.notes ?? '');
    _cookbookId = recipe?.cookbookId;
    _rating = (recipe?.rating ?? 0).clamp(0, 5);
    _isFavorite = recipe?.isFavorite ?? false;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _servingsController.dispose();
    _prepController.dispose();
    _cookController.dispose();
    _sourceUrlController.dispose();
    _ingredientsController.dispose();
    _instructionsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  List<String> _nonEmptyLines(TextEditingController controller) => controller
      .text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  Future<void> _pickPhoto() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || !mounted) return;
    final path = files.first.path;
    if (path == null) return;
    final copied = await ref
        .read(recipeEditServiceProvider)
        .copyPhoto(path, widget.recipe?.id ?? _newRecipeId);
    if (!mounted) return;
    setState(() {
      _pickedPhotoPath = copied;
      _removePhoto = false;
    });
    CastironHaptics.checkboxToggle();
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Give the recipe a title.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    String? emptyToNull(TextEditingController c) {
      final value = c.text.trim();
      return value.isEmpty ? null : value;
    }

    try {
      final service = ref.read(recipeEditServiceProvider);
      final values = RecipeEditValues(
        title: title,
        cookbookId: _cookbookId,
        servings:
            int.tryParse(_servingsController.text.trim()) ??
            widget.recipe?.servings ??
            4,
        prepTimeMinutes: int.tryParse(_prepController.text.trim()) ?? 0,
        cookTimeMinutes: int.tryParse(_cookController.text.trim()) ?? 0,
        rating: _rating,
        isFavorite: _isFavorite,
        sourceUrl: emptyToNull(_sourceUrlController),
        ingredients: _nonEmptyLines(_ingredientsController),
        instructions: _nonEmptyLines(_instructionsController),
        notes: emptyToNull(_notesController),
      );
      final original = widget.recipe;
      if (original == null) {
        await service.createRecipe(
          values,
          householdId: ref.read(currentHouseholdIdProvider),
          id: _newRecipeId,
          newPhotoPath: _pickedPhotoPath,
        );
      } else {
        await service.saveRecipe(
          original,
          values,
          newPhotoPath: _pickedPhotoPath,
          removePhoto: _removePhoto,
        );
      }
      if (!mounted) return;
      CastironHaptics.checkboxToggle();
      navigator.pop(true);
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(SnackBar(content: Text('Save failed: $e')));
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this recipe?'),
        content: const Text(
          'It will be removed from your recipe box on all your devices. '
          'The recipe is soft-deleted, not erased from the database.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final original = widget.recipe;
    if (original == null) return;
    await ref.read(recipeEditServiceProvider).deleteRecipe(original);
    if (mounted) Navigator.of(context).pop('deleted');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isCreate = widget.recipe == null;
    final cookbooks = ref.watch(cookbooksStreamProvider).value ?? [];
    final photoPath = _currentPhotoPath;
    final hasPhoto = photoPath != null && File(photoPath).existsSync();

    InputDecoration decoration(String label, {IconData? icon}) {
      return InputDecoration(
        labelText: label,
        prefixIcon: icon == null ? null : Icon(icon),
        filled: true,
        fillColor: scheme.surfaceContainerLowest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isCreate ? 'New recipe' : 'Edit recipe'),
        actions: [
          IconButton(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check),
            tooltip: 'Save changes',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (hasPhoto) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.file(
                File(photoPath),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickPhoto,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Change photo'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _pickedPhotoPath = null;
                      _removePhoto = true;
                    }),
                    icon: const Icon(Icons.photo_outlined),
                    label: const Text('Remove photo'),
                  ),
                ),
              ],
            ),
          ] else
            OutlinedButton.icon(
              onPressed: _pickPhoto,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('Add a photo'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _titleController,
            decoration: decoration('Title', icon: Icons.title),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String?>(
            initialValue: _cookbookId,
            decoration: decoration('Cookbook', icon: Icons.book_outlined),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('General'),
              ),
              for (final cookbook in cookbooks)
                DropdownMenuItem<String?>(
                  value: cookbook.id,
                  child: Text(cookbook.name),
                ),
            ],
            onChanged: (value) => setState(() => _cookbookId = value),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _servingsController,
                  decoration: decoration('Servings'),
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _prepController,
                  decoration: decoration('Prep (min)'),
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _cookController,
                  decoration: decoration('Cook (min)'),
                  keyboardType: TextInputType.number,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('Rating', style: theme.textTheme.titleSmall),
              const SizedBox(width: 8),
              for (var i = 1; i <= 5; i++)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _rating = i),
                  icon: Icon(
                    i <= _rating ? Icons.star : Icons.star_border,
                    color: i <= _rating ? scheme.tertiary : null,
                  ),
                ),
              if (_rating > 0)
                TextButton(
                  onPressed: () => setState(() => _rating = 0),
                  child: const Text('Clear'),
                ),
            ],
          ),
          SwitchListTile(
            title: const Text('Favorite'),
            value: _isFavorite,
            onChanged: (value) => setState(() => _isFavorite = value),
            contentPadding: EdgeInsets.zero,
          ),
          TextField(
            controller: _sourceUrlController,
            decoration: decoration('Source URL', icon: Icons.link),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _ingredientsController,
            decoration: decoration(
              'Ingredients (one per line)',
              icon: Icons.list_alt,
            ),
            minLines: 5,
            maxLines: null,
            textInputAction: TextInputAction.newline,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _instructionsController,
            decoration: decoration(
              'Instructions (one step per line)',
              icon: Icons.format_list_numbered,
            ),
            minLines: 6,
            maxLines: null,
            textInputAction: TextInputAction.newline,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notesController,
            decoration: decoration(
              'Notes & Information',
              icon: Icons.sticky_note_2_outlined,
            ),
            minLines: 4,
            maxLines: null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Save changes'),
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          if (!isCreate) ...[
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: _saving ? null : _delete,
              icon: Icon(Icons.delete_outline, color: scheme.error),
              label: Text(
                'Delete recipe',
                style: TextStyle(color: scheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
