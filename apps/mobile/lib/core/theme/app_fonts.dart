import 'package:flutter/material.dart';

/// AppFonts
///
/// Drop-in replacement for google_fonts that uses locally bundled font assets.
/// The app must work completely offline, so all fonts are shipped under
/// assets/fonts/ and declared in pubspec.yaml.
///
/// Supported families:
///   - Poppins       (main app font)
///   - PlayfairDisplay (auth / onboarding headings)
///
class AppFonts {
  static const String _poppins = 'Poppins';
  static const String _playfair = 'PlayfairDisplay';

  static TextStyle poppins({
    double? fontSize,
    FontWeight? fontWeight,
    FontStyle? fontStyle,
    Color? color,
    double? height,
    TextDecoration? decoration,
    Color? decorationColor,
    double? letterSpacing,
    List<Shadow>? shadows,
    String? fontFamily,
  }) {
    return TextStyle(
      fontFamily: fontFamily ?? _poppins,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      color: color,
      height: height,
      decoration: decoration,
      decorationColor: decorationColor,
      letterSpacing: letterSpacing,
      shadows: shadows,
    );
  }

  static TextStyle playfairDisplay({
    double? fontSize,
    FontWeight? fontWeight,
    FontStyle? fontStyle,
    Color? color,
    double? height,
    TextDecoration? decoration,
    Color? decorationColor,
    double? letterSpacing,
    List<Shadow>? shadows,
    String? fontFamily,
  }) {
    return TextStyle(
      fontFamily: fontFamily ?? _playfair,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      color: color,
      height: height,
      decoration: decoration,
      decorationColor: decorationColor,
      letterSpacing: letterSpacing,
      shadows: shadows,
    );
  }
}
