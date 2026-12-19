import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../data/app_database.dart';
import '../../data/tables.dart';
import '../recipe_box/recipe_sections.dart';
import 'recipe_schema.dart';
import 'recipe_text_parser.dart';

/// Parsed recipe data extracted from Paprika format.
class PaprikaRecipe {
  final String? uid;
  final String? hash;
  final String name;
  final String? description;
  final List<String> ingredients;
  final List<String> directions;
  final String? notes;
  final String? nutritionalInfo;
  final int prepMinutes;
  final int cookMinutes;
  final int servings;
  final int rating;
  final bool isFavorite;
  final String? source;
  final String? sourceUrl;
  final List<String> categories;
  final String? photoData;

  const PaprikaRecipe({
    this.uid,
    this.hash,
    required this.name,
    this.description,
    required this.ingredients,
    required this.directions,
    this.notes,
    this.nutritionalInfo,
    this.prepMinutes = 0,
    this.cookMinutes = 0,
    this.servings = 4,
    this.rating = 0,
    this.isFavorite = false,
    this.source,
    this.sourceUrl,
    this.categories = const [],
    this.photoData,
  });
}

/// Result of an import run.
class ImportResult {
  final int total;
  final int imported;
  final int skipped;
  final List<String> errors;

  const ImportResult({
    required this.total,
    required this.imported,
    required this.skipped,
    required this.errors,
  });
}

/// Fetches remote photo bytes for [uri]; null means "no photo".
/// Injectable so tests can import recipes with image URLs offline.
typedef ImageBytesFetcher = Future<List<int>?> Function(Uri uri);

class PaprikaImporter {
  static const _uuid = Uuid();

  /// Upper bound for a downloaded recipe photo.
  static const maxPhotoBytes = 20 * 1024 * 1024;

  /// Default [ImageBytesFetcher]: a plain GET with a browser UA.
  /// Non-200s, non-image content types, and oversized bodies fail
  /// soft (null) — a missing photo must never fail an import.
  static Future<List<int>?> fetchImageBytes(Uri uri) async {
    try {
      final response = await http
          .get(
            uri,
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
              'Accept': 'image/*,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final contentType = response.headers['content-type'] ?? '';
      if (contentType.isNotEmpty && !contentType.startsWith('image/')) {
        return null;
      }
      final bytes = response.bodyBytes;
      if (bytes.isEmpty || bytes.length > maxPhotoBytes) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// True if [value] is an http(s) URL (as opposed to Paprika's base64
  /// photo data).
  static bool isHttpUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.host.isNotEmpty;
  }

  /// True if [bytes] start with a known raster-image signature.
  /// Rejects HTML error pages and SVG (no raster decoder on device).
  static bool looksLikeImage(List<int> bytes) {
    bool startsWith(List<int> magic, [int offset = 0]) {
      if (bytes.length < offset + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (bytes[offset + i] != magic[i]) return false;
      }
      return true;
    }

    if (startsWith([0xFF, 0xD8, 0xFF])) return true; // JPEG
    if (startsWith([0x89, 0x50, 0x4E, 0x47])) return true; // PNG
    if (startsWith('GIF8'.codeUnits)) return true; // GIF
    if (startsWith('RIFF'.codeUnits) && startsWith('WEBP'.codeUnits, 8)) {
      return true; // WebP
    }
    if (startsWith('BM'.codeUnits)) return true; // BMP
    if (startsWith([0x49, 0x49, 0x2A, 0x00]) ||
        startsWith([0x4D, 0x4D, 0x00, 0x2A])) {
      return true; // TIFF
    }
    // AVIF/HEIC: ISO-BMFF `ftyp` brand box.
    if (bytes.length >= 12 && startsWith('ftyp'.codeUnits, 4)) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12));
      return {'avif', 'avis', 'mif1', 'msf1', 'heic', 'heix'}.contains(brand);
    }
    return false;
  }

  /// File extension (with dot) for photo [bytes], preferring the
  /// sniffed format and falling back to [source]'s path extension.
  static String photoExtensionFor(List<int> bytes, [String? source]) {
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return '.jpg';
    }
    if (looksLikeImage(bytes)) {
      if (bytes[0] == 0x89) return '.png';
      if (bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
        return '.webp';
      }
      if (bytes[0] == 0x47) return '.gif';
      if (bytes.length >= 12 &&
          String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
        return '.avif';
      }
      if (bytes[0] == 0x42) return '.bmp';
      return '.tif';
    }
    final path = source != null ? Uri.tryParse(source)?.path ?? '' : '';
    final dot = path.lastIndexOf('.');
    if (dot >= 0) {
      final ext = path.substring(dot).toLowerCase();
      if ({
        '.jpg',
        '.jpeg',
        '.png',
        '.gif',
        '.webp',
        '.bmp',
        '.tif',
        '.tiff',
        '.avif',
      }.contains(ext)) {
        return ext == '.jpeg' ? '.jpg' : ext;
      }
    }
    return '.jpg';
  }

  /// Decodes/downlods photo bytes from a PaprikaRecipe `photoData`
  /// value: an http(s) URL (web-clipped recipes) is fetched via
  /// [fetcher]; anything else is treated as base64 (Paprika exports,
  /// optionally a `data:` URI). Non-images yield null.
  static Future<List<int>?> photoBytesFor(
    String photoData, {
    ImageBytesFetcher fetcher = fetchImageBytes,
  }) async {
    final value = photoData.trim();
    if (value.isEmpty) return null;
    try {
      final List<int> bytes;
      final uri = Uri.tryParse(value);
      if (isHttpUrl(value) && uri != null) {
        final fetched = await fetcher(uri);
        if (fetched == null) return null;
        bytes = fetched;
      } else {
        var base64Data = value;
        if (base64Data.startsWith('data:')) {
          final comma = base64Data.indexOf(',');
          if (comma < 0) return null;
          base64Data = base64Data.substring(comma + 1);
        }
        bytes = base64.decode(base64Data.replaceAll(RegExp(r'\s+'), ''));
      }
      if (bytes.isEmpty || bytes.length > maxPhotoBytes) return null;
      return looksLikeImage(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Parse binary bytes of a `.paprikarecipes` (ZIP) or `.paprikarecipe`
  /// (GZip or raw JSON) file, a plain-text/Markdown recipe (`.txt`/`.md`),
  /// or a JSON recipe file (strict Castiron schema, or generic
  /// name/ingredients/instructions exports).
  List<PaprikaRecipe> parseFileBytes(List<int> bytes, String fileName) {
    final lowerName = fileName.toLowerCase();
    if (lowerName.endsWith('.txt') ||
        lowerName.endsWith('.md') ||
        lowerName.endsWith('.markdown')) {
      return parseTextFileBytes(bytes, fileName);
    }
    if (lowerName.endsWith('.json')) {
      final schemaRecipe = _tryParseSchemaJson(bytes, fileName);
      if (schemaRecipe != null) return [schemaRecipe];
    }
    if (lowerName.endsWith('.paprikarecipes') || _isZip(bytes)) {
      return parseZipArchive(bytes);
    } else {
      final recipe = parseSingleRecipeBytes(bytes);
      return recipe != null ? [recipe] : [];
    }
  }

  /// Plain-text/Markdown recipe files go through the on-device local text
  /// parser (shared with clipboard and OCR imports).
  List<PaprikaRecipe> parseTextFileBytes(List<int> bytes, String fileName) {
    try {
      var text = utf8.decode(bytes);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final draft = RecipeTextParser.parseText(
        text,
        description: 'Imported from a text file',
      );
      return draft == null ? [] : [draft.toPaprikaRecipe(sourceUrl: fileName)];
    } catch (_) {
      return [];
    }
  }

  /// Strict Castiron recipe-schema JSON (ingredients/instructions as
  /// validated objects). Returns null when the payload is not that shape,
  /// leaving generic/Paprika JSON handling to [parseSingleRecipeBytes].
  PaprikaRecipe? _tryParseSchemaJson(List<int> bytes, String fileName) {
    try {
      var text = utf8.decode(bytes);
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      final decoded = json.decode(text);
      if (decoded is! Map) return null;
      return RecipeDraft.fromJson(decoded.cast<String, dynamic>())
          .toPaprikaRecipe(sourceUrl: fileName);
    } catch (_) {
      return null;
    }
  }

  bool _isZip(List<int> bytes) {
    if (bytes.length < 4) return false;
    // PK Zip header check (0x50, 0x4B, 0x03, 0x04)
    return bytes[0] == 0x50 && bytes[1] == 0x4B;
  }

  List<PaprikaRecipe> parseZipArchive(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final recipes = <PaprikaRecipe>[];

    for (final file in archive.files) {
      if (file.isFile) {
        final content = file.content as List<int>;
        final recipe = parseSingleRecipeBytes(content);
        if (recipe != null) {
          recipes.add(recipe);
        }
      }
    }

    return recipes;
  }

  PaprikaRecipe? parseSingleRecipeBytes(List<int> bytes) {
    try {
      List<int> decompressed;
      if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
        // GZip magic bytes
        decompressed = GZipDecoder().decodeBytes(bytes);
      } else if (_isZip(bytes)) {
        final recipes = parseZipArchive(bytes);
        return recipes.isNotEmpty ? recipes.first : null;
      } else {
        decompressed = bytes;
      }

      final jsonString = utf8.decode(decompressed);
      final jsonMap = json.decode(jsonString) as Map<String, dynamic>;
      return parseSingleRecipeJson(jsonMap);
    } catch (_) {
      return null;
    }
  }

  PaprikaRecipe parseSingleRecipeJson(Map<String, dynamic> jsonMap) {
    final name = (jsonMap['name'] as String?)?.trim() ?? 'Untitled Recipe';
    final description = (jsonMap['description'] as String?)?.trim();
    final notes = (jsonMap['notes'] as String?)?.trim();
    final nutritionalInfo = (jsonMap['nutritional_info'] as String?)?.trim();

    // Paprika stores these as newline-delimited strings; generic JSON
    // exports use arrays (of strings or step/ingredient objects).
    final ingredients = _linesFromValue(jsonMap['ingredients']);

    final directions = canonicalInstructionLines(
      _linesFromValue(
        jsonMap['directions'] ?? jsonMap['instructions'] ?? jsonMap['steps'],
      ),
    );

    final prepMinutes = parseTimeMinutes(
      jsonMap['prep_minutes'] ?? jsonMap['prepTimeMinutes'],
      jsonMap['prep_time'] as String?,
    );
    final cookMinutes = parseTimeMinutes(
      jsonMap['cook_minutes'] ?? jsonMap['cookTimeMinutes'],
      jsonMap['cook_time'] as String?,
    );
    final servings = parseServings(
      jsonMap['servings'],
      jsonMap['servings_min'],
      jsonMap['servings_max'],
    );

    final ratingVal = jsonMap['rating'];
    final rating = (ratingVal is int)
        ? ratingVal
        : int.tryParse(ratingVal?.toString() ?? '') ?? 0;

    final onFavorites = jsonMap['on_favorites'];
    final isFavorite = onFavorites == 1 || onFavorites == true;

    final categoriesRaw = jsonMap['categories'];
    final categories = <String>[];
    if (categoriesRaw is List) {
      for (final cat in categoriesRaw) {
        if (cat is String && cat.trim().isNotEmpty) {
          categories.add(cat.trim());
        }
      }
    }

    // Check for primary base64 photo data
    final photoData =
        jsonMap['photo_data'] as String? ?? jsonMap['photo_large'] as String?;

    return PaprikaRecipe(
      uid: jsonMap['uid'] as String?,
      hash: jsonMap['hash'] as String?,
      name: name,
      description: description,
      ingredients: ingredients,
      directions: directions,
      notes: notes,
      nutritionalInfo: nutritionalInfo,
      prepMinutes: prepMinutes,
      cookMinutes: cookMinutes,
      servings: servings,
      rating: rating,
      isFavorite: isFavorite,
      source: (jsonMap['source'] as String?)?.trim(),
      sourceUrl: (jsonMap['source_url'] as String?)?.trim(),
      categories: categories,
      photoData: photoData,
    );
  }

  /// Lines from a Paprika newline string or a generic JSON array of
  /// strings/objects (objects read their text/raw/name/line field).
  List<String> _linesFromValue(dynamic value) {
    if (value is String) return parseLines(value);
    if (value is List) {
      return value
          .map((entry) {
            if (entry is Map) {
              final text =
                  entry['text'] ??
                  entry['raw'] ??
                  entry['name'] ??
                  entry['line'];
              return text?.toString().trim() ?? '';
            }
            return entry.toString().trim();
          })
          .where((line) => line.isNotEmpty)
          .toList();
    }
    return const [];
  }

  List<String> parseLines(String? text) {
    if (text == null || text.trim().isEmpty) return const [];
    return text
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  int parseTimeMinutes(dynamic minutesVal, String? timeStr) {
    if (minutesVal is int && minutesVal > 0) {
      return minutesVal;
    }
    if (minutesVal is String) {
      final parsed = int.tryParse(minutesVal);
      if (parsed != null && parsed > 0) return parsed;
    }
    if (timeStr == null || timeStr.trim().isEmpty) return 0;

    return parseHumanDuration(timeStr);
  }

  int parseHumanDuration(String timeStr) {
    final str = timeStr.toLowerCase().trim();
    int totalMinutes = 0;

    // Match hours e.g. "1 hour", "2 hrs", "1h"
    final hourMatch = RegExp(r'(\d+)\s*(?:hours?|hrs?|h)').firstMatch(str);
    if (hourMatch != null) {
      totalMinutes += (int.tryParse(hourMatch.group(1)!) ?? 0) * 60;
    }

    // Match minutes e.g. "20 mins", "15 minutes", "30m"
    final minMatch = RegExp(r'(\d+)\s*(?:minutes?|mins?|m)').firstMatch(str);
    if (minMatch != null) {
      totalMinutes += int.tryParse(minMatch.group(1)!) ?? 0;
    }

    if (totalMinutes == 0) {
      // Direct number fallback
      final numOnly = RegExp(r'^\d+$').firstMatch(str);
      if (numOnly != null) {
        totalMinutes = int.tryParse(numOnly.group(0)!) ?? 0;
      }
    }

    return totalMinutes;
  }

  int parseServings(
    dynamic servingsVal,
    dynamic servingsMin,
    dynamic servingsMax,
  ) {
    if (servingsVal is int && servingsVal > 0) return servingsVal;
    if (servingsMin is int && servingsMin > 0) return servingsMin;
    if (servingsMax is int && servingsMax > 0) return servingsMax;

    if (servingsVal is String && servingsVal.trim().isNotEmpty) {
      final match = RegExp(r'\d+').firstMatch(servingsVal);
      if (match != null) {
        final parsed = int.tryParse(match.group(0)!);
        if (parsed != null && parsed > 0) return parsed;
      }
    }

    return 4;
  }

  /// Saves imported Paprika recipes into the SQLite database.
  ///
  /// Photos stored as URLs (web-clipped recipes) are downloaded via
  /// [imageFetcher] (defaults to the static [fetchImageBytes]; tests
  /// inject a fake) and written alongside base64 Paprika photos.
  /// [photosDirectory] overrides the app-documents photo directory.
  Future<ImportResult> importToDatabase({
    required AppDatabase db,
    required String householdId,
    required List<PaprikaRecipe> paprikaRecipes,
    ImageBytesFetcher? imageFetcher,
    Directory? photosDirectory,
  }) async {
    final fetchImage = imageFetcher ?? fetchImageBytes;
    int imported = 0;
    int skipped = 0;
    final errors = <String>[];
    final timestamp = nowMs();

    // Map existing cookbooks for category matching
    final existingCookbooks = await db.cookbookDao
        .watchCookbooks(householdId)
        .first;
    final cookbookMap = <String, String>{
      for (final cb in existingCookbooks) cb.name.toLowerCase(): cb.id,
    };

    Directory? photosDir;
    if (photosDirectory != null) {
      photosDir = photosDirectory;
      if (!photosDir.existsSync()) {
        photosDir.createSync(recursive: true);
      }
    } else {
      try {
        final docsDir = await getApplicationDocumentsDirectory();
        photosDir = Directory('${docsDir.path}/recipe_photos');
        if (!photosDir.existsSync()) {
          photosDir.createSync(recursive: true);
        }
      } catch (_) {
        // Fall back safely if documents directory is unavailable in tests
      }
    }

    for (final pr in paprikaRecipes) {
      try {
        String? cookbookId;
        if (pr.categories.isNotEmpty) {
          final primaryCat = pr.categories.first;
          final catLower = primaryCat.toLowerCase();
          if (cookbookMap.containsKey(catLower)) {
            cookbookId = cookbookMap[catLower];
          } else {
            final newCbId = _uuid.v4();
            await db.cookbookDao.insertCookbook(
              CookbooksCompanion.insert(
                id: newCbId,
                householdId: householdId,
                name: primaryCat,
                updatedAt: timestamp,
              ),
            );
            cookbookMap[catLower] = newCbId;
            cookbookId = newCbId;
          }
        }

        // Deterministic UUID based on Paprika UID or generate new
        final recipeId = (pr.uid != null && pr.uid!.isNotEmpty)
            ? pr.uid!
            : _uuid.v4();

        // Save the photo if present: download it when photoData is a
        // URL (web-clipped recipes), decode it when it is Paprika
        // base64. Either way it lands in the local photos directory,
        // which is what the recipe screens display.
        String? photoPath;
        if (pr.photoData != null &&
            pr.photoData!.trim().isNotEmpty &&
            photosDir != null) {
          try {
            final bytes = await photoBytesFor(
              pr.photoData!,
              fetcher: fetchImage,
            );
            if (bytes != null) {
              final ext = photoExtensionFor(bytes, pr.photoData);
              final file = File('${photosDir.path}/$recipeId$ext');
              await file.writeAsBytes(bytes, flush: true);
              photoPath = file.path;
            }
          } catch (_) {
            // Non-fatal if the photo fails to download or decode
          }
        }

        // Aggregated description + notes + nutritional info (matching Tandoor pattern)
        final notesParts = <String>[];
        if (pr.description != null && pr.description!.isNotEmpty) {
          notesParts.add(pr.description!);
        }
        if (pr.notes != null && pr.notes!.isNotEmpty) {
          notesParts.add('### Notes\n${pr.notes}');
        }
        if (pr.nutritionalInfo != null && pr.nutritionalInfo!.isNotEmpty) {
          notesParts.add('### Nutritional Information\n${pr.nutritionalInfo}');
        }

        final combinedNotes = notesParts.isNotEmpty
            ? notesParts.join('\n\n')
            : null;

        final companion = RecipesCompanion(
          id: Value(recipeId),
          householdId: Value(householdId),
          title: Value(pr.name),
          cookbookId: Value(cookbookId),
          photoPath: Value(photoPath),
          servings: Value(pr.servings),
          prepTimeMinutes: Value(pr.prepMinutes),
          cookTimeMinutes: Value(pr.cookMinutes),
          ingredientsJson: Value(json.encode(pr.ingredients)),
          instructionsJson: Value(json.encode(pr.directions)),
          notes: Value(combinedNotes),
          sourceUrl: Value(pr.sourceUrl ?? pr.source),
          rating: Value(pr.rating),
          isFavorite: Value(pr.isFavorite),
          updatedAt: Value(timestamp),
          deletedAt: const Value(null),
        );

        // Upsert recipe on primary key conflict for idempotent re-imports
        await db.into(db.recipes).insertOnConflictUpdate(companion);
        imported++;
      } catch (e) {
        errors.add('Failed to import "${pr.name}": $e');
        skipped++;
      }
    }

    return ImportResult(
      total: paprikaRecipes.length,
      imported: imported,
      skipped: skipped,
      errors: errors,
    );
  }
}
