import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// On-device OCR via ML Kit Text Recognition (Latin script model ships with
/// the app; no network or cloud extraction involved).
///
/// Recognized text is normalized, then handed to [RecipeTextParser] by
/// callers — see `ocr_import_screen.dart` and the share-intent handler in
/// `main.dart`.
class OcrService {
  const OcrService();

  /// Recognizes text in the image at [imagePath] and returns normalized
  /// plain text (empty when nothing readable was found).
  Future<String> recognizeText(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final recognized = await recognizer.processImage(
        InputImage.fromFilePath(imagePath),
      );
      return normalizeOcrText(recognized.text);
    } finally {
      await recognizer.close();
    }
  }

  /// Trims each line, drops leading/trailing blank lines, and collapses
  /// runs of blank lines to a single separator — ML Kit output from a
  /// photographed page contains ragged indentation and stray empty blocks
  /// that confuse the section heuristics in the text parser.
  static String normalizeOcrText(String raw) {
    final out = <String>[];
    var blankRun = 0;
    for (final line in raw.split('\n').map((l) => l.trim())) {
      if (line.isEmpty) {
        blankRun++;
        if (out.isNotEmpty && blankRun == 1) out.add(line);
        continue;
      }
      blankRun = 0;
      out.add(line);
    }
    while (out.isNotEmpty && out.last.isEmpty) {
      out.removeLast();
    }
    return out.join('\n');
  }
}
