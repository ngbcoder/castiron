// ignore_for_file: deprecated_member_use
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../data/app_database.dart';
import '../../data/database_provider.dart';
import '../../theme/app_motion.dart';
import '../recipe_box/recipe_edit_screen.dart';
import 'ocr_import_screen.dart';
import 'paprika_importer.dart';
import 'recipe_text_parser.dart';
import 'web_clipper.dart';

/// Built-in first-run samples with stable UIDs, so loading them twice
/// skips instead of duplicating.
const List<PaprikaRecipe> _sampleRecipes = [
  PaprikaRecipe(
    uid: 'castiron-sample-tomato-soup',
    name: 'Tomato Basil Soup',
    description: 'A weeknight tomato soup with basil stirred in at the end.',
    ingredients: [
      '2 tbsp olive oil',
      '1 onion, diced',
      '400 g canned chopped tomatoes',
      '500 ml vegetable stock',
      '1 tsp sugar',
      'handful fresh basil leaves',
    ],
    directions: [
      'Heat the olive oil in a pot over medium heat.',
      'Add the onion and cook until soft, about 5 minutes.',
      'Stir in the tomatoes, stock and sugar. Simmer for 20 minutes.',
      'Blend until smooth, tear in the basil and serve.',
    ],
    prepMinutes: 10,
    cookMinutes: 25,
    servings: 4,
    rating: 5,
    categories: ['Weeknight'],
    source: 'Castiron sample',
  ),
  PaprikaRecipe(
    uid: 'castiron-sample-pancakes',
    name: 'Fluffy Pancakes',
    description: 'Tall, fluffy stovetop pancakes for slow mornings.',
    ingredients: [
      '250 g flour',
      '2 tbsp sugar',
      '1 tsp baking powder',
      '300 ml milk',
      '1 egg',
      '1 tbsp melted butter',
    ],
    directions: [
      'Whisk the flour, sugar and baking powder together.',
      'Whisk in the milk, egg and butter until just combined.',
      'Rest the batter for 10 minutes.',
      'Cook ladles of batter in a hot pan, 2 minutes per side.',
    ],
    prepMinutes: 10,
    cookMinutes: 15,
    servings: 4,
    rating: 4,
    categories: ['Family'],
    source: 'Castiron sample',
  ),
];

/// Imports the bundled first-run sample recipes: the Paprika fixture
/// (Chocolate Chip Scones) plus [_sampleRecipes]. Used by the import
/// sheet's sample tile and the Recipe Box empty state.
Future<ImportResult> importSampleRecipes({
  required AppDatabase db,
  required String householdId,
}) async {
  final importer = PaprikaImporter();
  final recipes = <PaprikaRecipe>[..._sampleRecipes];
  try {
    final bytes = await rootBundle.load(
      'test/fixtures/paprika/recipe.paprikarecipes',
    );
    recipes.addAll(
      importer.parseFileBytes(
        bytes.buffer.asUint8List(),
        'recipe.paprikarecipes',
      ),
    );
  } catch (_) {
    // Built-in samples still import if the fixture asset is unavailable.
  }
  return importer.importToDatabase(
    db: db,
    householdId: householdId,
    paprikaRecipes: recipes,
  );
}

/// Shows an import bottom sheet for selecting and processing recipe files,
/// web URLs, clipboard text, or batch files.
Future<void> showRecipeImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
    ),
    builder: (context) => const RecipeImportSheet(),
  );
}

class RecipeImportSheet extends ConsumerStatefulWidget {
  const RecipeImportSheet({super.key});

  @override
  ConsumerState<RecipeImportSheet> createState() => _RecipeImportSheetState();
}

class _RecipeImportSheetState extends ConsumerState<RecipeImportSheet> {
  bool _isLoading = false;
  String? _statusMessage;

  Future<void> _pickAndImportFile() async {
    setState(() {
      _isLoading = true;
      _statusMessage = 'Selecting file…';
    });

    try {
      final files = await FilePicker.pickFiles(type: FileType.any);

      if (files.isEmpty) {
        setState(() {
          _isLoading = false;
          _statusMessage = null;
        });
        return;
      }

      final file = files.first;
      final bytes = await file.xFile.readAsBytes();

      await _processImport(bytes, file.name);
    } catch (e) {
      if (mounted) {
        _showResultDialog('Import Error', 'Failed to pick or parse file: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _pickAndBatchImportFiles() async {
    setState(() {
      _isLoading = true;
      _statusMessage = 'Selecting files…';
    });

    try {
      final files = await FilePicker.pickFiles(type: FileType.any);

      if (files.isEmpty) {
        setState(() {
          _isLoading = false;
          _statusMessage = null;
        });
        return;
      }

      final db = ref.read(databaseProvider);
      final householdId = ref.read(currentHouseholdIdProvider);
      final importer = PaprikaImporter();

      int totalImported = 0;
      int totalSkipped = 0;
      final allErrors = <String>[];

      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        setState(() {
          _statusMessage =
              'Processing file ${i + 1} of ${files.length}: ${file.name}';
        });

        try {
          final bytes = await file.xFile.readAsBytes();
          final parsed = importer.parseFileBytes(bytes, file.name);
          if (parsed.isEmpty) {
            allErrors.add('${file.name}: No valid recipes found');
            continue;
          }

          final importRes = await importer.importToDatabase(
            db: db,
            householdId: householdId,
            paprikaRecipes: parsed,
          );
          totalImported += importRes.imported;
          totalSkipped += importRes.skipped;
          for (final err in importRes.errors) {
            allErrors.add('${file.name}: $err');
          }
        } catch (e) {
          allErrors.add('${file.name}: $e');
        }
      }

      CastironHaptics.checkboxToggle();

      if (mounted) {
        Navigator.of(context).pop();
        _showBatchResultDialog(
          totalImported: totalImported,
          totalSkipped: totalSkipped,
          errors: allErrors,
          totalFiles: files.length,
        );
      }
    } catch (e) {
      if (mounted) {
        _showResultDialog('Batch Import Error', 'Failed to process files: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _importFromPhoto() async {
    final navigator = Navigator.of(context);
    navigator.pop(); // Close sheet; the OCR screen imports/reports itself.
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const OcrImportScreen()),
    );
  }

  Future<void> _importFromClipboard() async {
    setState(() {
      _isLoading = true;
      _statusMessage = 'Reading clipboard…';
    });

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (text == null || text.isEmpty) {
        _showResultDialog('Clipboard Empty', 'No text found on clipboard.');
        return;
      }

      final draft = RecipeTextParser.parseText(text);
      if (draft == null) {
        _showResultDialog(
          'Invalid Recipe Text',
          'Could not parse recipe structure from clipboard text. Ensure it contains ingredients and instructions.',
        );
        return;
      }

      final db = ref.read(databaseProvider);
      final householdId = ref.read(currentHouseholdIdProvider);
      final paprikaRecipe = draft.toPaprikaRecipe(sourceUrl: 'clipboard');
      final importer = PaprikaImporter();

      await importer.importToDatabase(
        db: db,
        householdId: householdId,
        paprikaRecipes: [paprikaRecipe],
      );

      CastironHaptics.checkboxToggle();

      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Successfully imported "${draft.name}" from clipboard!',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showResultDialog('Clipboard Import Error', 'Failed to import: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _createFromScratch() async {
    final navigator = Navigator.of(context);
    navigator.pop(); // Close sheet; the editor saves/reports itself.
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => const RecipeEditScreen.create()),
    );
  }

  Future<void> _showWebUrlDialog() async {
    final controller = TextEditingController(
      text: 'https://example.com/recipe',
    );
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Import from Web URL'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Recipe Web URL',
            hintText: 'https://...',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Import'),
          ),
        ],
      ),
    );

    if (url == null || url.isEmpty) return;

    setState(() {
      _isLoading = true;
      _statusMessage = 'Clipping recipe from web…';
    });

    try {
      final uri = Uri.tryParse(url);
      if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
        _showResultDialog(
          'Invalid URL',
          'Please enter a valid http or https webpage URL.',
        );
        return;
      }

      final response = await http
          .get(
            uri,
            headers: {
              'User-Agent': 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
              'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        _showResultDialog(
          'Clipping Failed',
          'Server returned status code ${response.statusCode}',
        );
        return;
      }

      final recipe = WebClipper.parseHtml(response.body, sourceUrl: url);
      if (recipe == null) {
        _showResultDialog(
          'Clipping Failed',
          'Could not find Schema.org Recipe JSON-LD on the webpage.',
        );
        return;
      }

      final db = ref.read(databaseProvider);
      final householdId = ref.read(currentHouseholdIdProvider);

      if (mounted && PaprikaImporter.isHttpUrl(recipe.photoData ?? '')) {
        setState(() => _statusMessage = 'Downloading recipe photo…');
      }

      final importer = PaprikaImporter();
      await importer.importToDatabase(
        db: db,
        householdId: householdId,
        paprikaRecipes: [recipe],
      );

      CastironHaptics.checkboxToggle();

      if (mounted) {
        Navigator.of(context).pop(); // Close sheet
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully clipped "${recipe.name}"!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showResultDialog('Clipper Error', 'Failed to clip recipe: $e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _processImport(List<int> bytes, String fileName) async {
    final importer = PaprikaImporter();
    final parsed = importer.parseFileBytes(bytes, fileName);

    if (parsed.isEmpty) {
      if (mounted) {
        _showResultDialog(
          'No Recipes Found',
          'Could not parse any recipes from "$fileName". Supported: Paprika exports (.paprikarecipes/.paprikarecipe), text/Markdown recipes (.txt/.md), and JSON recipe files.',
        );
      }
      return;
    }

    final db = ref.read(databaseProvider);
    final householdId = ref.read(currentHouseholdIdProvider);

    final importResult = await importer.importToDatabase(
      db: db,
      householdId: householdId,
      paprikaRecipes: parsed,
    );

    CastironHaptics.checkboxToggle();

    if (mounted) {
      Navigator.of(context).pop(); // Close sheet

      final msg = importResult.errors.isEmpty
          ? 'Successfully imported ${importResult.imported} recipe${importResult.imported == 1 ? '' : 's'}!'
          : 'Imported ${importResult.imported} of ${importResult.total} recipes with ${importResult.errors.length} warnings.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _showResultDialog(String title, String message) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showBatchResultDialog({
    required int totalImported,
    required int totalSkipped,
    required List<String> errors,
    required int totalFiles,
  }) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Batch Import Complete'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Processed $totalFiles file(s).'),
                const SizedBox(height: 8),
                Text('• Imported: $totalImported recipe(s)'),
                Text('• Skipped/Duplicates: $totalSkipped'),
                if (errors.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Warnings & Errors:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  ...errors.map(
                    (err) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '• $err',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        // viewInsets = keyboard; viewPadding = system nav bar clearance.
        MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Import & Clip Recipes',
                style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Import Paprika files, clip from web URLs, photograph a printed recipe, or import from clipboard.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          if (_isLoading) ...[
            Center(
              child: Column(
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    _statusMessage ?? 'Processing…',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ] else ...[
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.upload_file,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              title: const Text('Import Single Recipe File'),
              subtitle: const Text(
                'Paprika exports, .txt/.md text, or .json recipes',
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _pickAndImportFile,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.library_add,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              title: const Text('Batch Import Files'),
              subtitle: const Text('Select multiple files with progress & log'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _pickAndBatchImportFiles,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.language, color: scheme.onTertiaryContainer),
              ),
              title: const Text('Clip Recipe from Web URL'),
              subtitle: const Text('Extract Schema.org JSON-LD from URL'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _showWebUrlDialog,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.document_scanner_outlined,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              title: const Text('Import from Photo (OCR)'),
              subtitle: const Text(
                'Photograph a printed recipe, read on-device',
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _importFromPhoto,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.content_paste, color: scheme.onSurface),
              ),
              title: const Text('Import from Clipboard'),
              subtitle: const Text('Detect recipe text or URL from clipboard'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _importFromClipboard,
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.note_add_outlined,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              title: const Text('Create from Scratch'),
              subtitle: const Text('Blank editor — title, ingredients, steps'),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onTap: _createFromScratch,
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
