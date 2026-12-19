import 'package:flutter/painting.dart';

/// Culinary seed palette from design.md — the app's default palette.
/// Android Monet dynamic color only replaces it when explicitly enabled
/// in Settings.
abstract final class CastironColors {
  /// High-priority primary CTAs ("Start Cook Mode", "Add to Grocery").
  static const Color tomato = Color(0xFFC84B31);

  /// Confirmation states, verified pantry quantities, checked targets.
  static const Color sage = Color(0xFF4E6E58);

  /// Active timer badges, critical cook warnings, macro callouts.
  static const Color saffron = Color(0xFFD99B26);

  /// Base background in Light Mode.
  static const Color cream = Color(0xFFFAF7F2);

  /// OLED-optimized base in Dark Mode.
  static const Color charcoal = Color(0xFF18181A);

  /// Soft structural separators and outlines.
  static const Color parchment = Color(0xFFE5E2DC);
}
