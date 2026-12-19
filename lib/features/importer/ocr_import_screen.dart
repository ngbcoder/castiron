// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/database_provider.dart';
import '../../theme/app_motion.dart';
import 'ocr_service.dart';
import 'paprika_importer.dart';
import 'recipe_text_parser.dart';

/// Import a recipe from a photo: pick/take a picture of a printed recipe,
/// run on-device OCR (ML Kit), let the user correct the text, then parse and
/// import it through the same local parser as clipboard text.
///
/// The whole body sits in a [SafeArea] and the action bar adds the system
/// navigation-bar inset explicitly, so the buttons clear both gesture nav
/// and 3-button nav instead of sliding underneath them.
class OcrImportScreen extends ConsumerStatefulWidget {
  const OcrImportScreen({super.key});

  @override
  ConsumerState<OcrImportScreen> createState() => _OcrImportScreenState();
}

class _OcrImportScreenState extends ConsumerState<OcrImportScreen> {
  final _picker = ImagePicker();
  final _textController = TextEditingController();
  final _ocr = const OcrService();

  String? _imagePath;
  String? _statusMessage;
  bool _busy = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    setState(() {
      _busy = true;
      _statusMessage = 'Reading text from photo…';
    });

    try {
      final picked = await _picker.pickImage(source: source);
      if (picked == null) {
        setState(() {
          _busy = false;
          _statusMessage = null;
        });
        return;
      }

      setState(() => _imagePath = picked.path);
      final text = await _ocr.recognizeText(picked.path);
      if (!mounted) return;
      setState(() {
        _textController.text = text;
        _busy = false;
        _statusMessage = text.isEmpty
            ? 'No text found in that photo. Try a straighter, better-lit shot.'
            : 'Text recognized — fix any mistakes, then import.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMessage = 'Could not read that photo: $e';
      });
    }
  }

  Future<void> _import() async {
    final draft = RecipeTextParser.parseText(
      _textController.text.trim(),
      description: 'Imported via on-device OCR',
    );
    if (draft == null) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Could not parse a recipe'),
          content: const Text(
            'The text does not look like a recipe yet. Make sure the title, '
            'an ingredients list, and the instructions survived recognition, '
            'then try again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() {
      _busy = true;
      _statusMessage = 'Importing "${draft.name}"…';
    });

    try {
      final db = ref.read(databaseProvider);
      final householdId = ref.read(currentHouseholdIdProvider);
      await PaprikaImporter().importToDatabase(
        db: db,
        householdId: householdId,
        paprikaRecipes: [draft.toPaprikaRecipe(sourceUrl: 'ocr')],
      );

      CastironHaptics.checkboxToggle();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Successfully imported "${draft.name}" from photo!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _statusMessage = 'Import failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final navInset = MediaQuery.of(context).viewPadding.bottom;

    return Scaffold(
      appBar: AppBar(title: const Text('Import from Photo')),
      // SafeArea handles top/sides; the bottom action bar adds the nav-bar
      // inset itself (bottom: false here avoids double-counting it).
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_imagePath != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.file(
                          File(_imagePath!),
                          fit: BoxFit.cover,
                          width: double.infinity,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ] else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 36),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.document_scanner_outlined,
                              size: 40,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Photograph a printed recipe to read its text '
                              'on-device — nothing is uploaded.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _textController,
                      minLines: 6,
                      maxLines: 12,
                      decoration: const InputDecoration(
                        labelText: 'Recognized text',
                        helperText: 'Edit any mistakes before importing.',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (_busy) ...[
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Flexible(
                            child: Text(
                              _statusMessage!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              // Bottom padding clears gesture/3-button nav (SafeArea above
              // intentionally leaves the bottom inset to this bar).
              padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + navInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _pick(ImageSource.camera),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: const Text('Take photo'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _pick(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: const Text('Gallery'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _import,
                    icon: const Icon(Icons.download_done_outlined),
                    label: const Text('Import recipe'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
