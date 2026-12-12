import 'package:flutter/material.dart';

class AppColors {
  static const Color primary = Color(0xFFFF9F8C); // soft peach
  static const Color accent = Color(0xFFD4A574); // warm beige
  static const Color secondary = Color(0xFFE57373); // deep rose
  static const Color background = Color(0xFFF5F5F5); // neutral light
  static const Color surface = Colors.white;
  static const Color error = Color(0xFFD32F2F);
  static const Color onPrimary = Colors.white;
  static const Color onSecondary = Colors.white;
  static const Color onBackground = Color(0xFF212121); // neutral dark text
  static const Color onSurface = Color(0xFF212121);
  static const Color onError = Colors.white;
  static const Color shadow = Color(0x1A000000); // soft shadows

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [primary, accent],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}
