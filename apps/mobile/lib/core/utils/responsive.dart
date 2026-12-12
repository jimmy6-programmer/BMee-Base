import 'package:flutter/material.dart';

class ResponsiveHelper {
  static bool isMobile(BuildContext context) =>
      MediaQuery.of(context).size.width < 600;

  static bool isTablet(BuildContext context) =>
      MediaQuery.of(context).size.width >= 600 &&
      MediaQuery.of(context).size.width < 1200;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.of(context).size.width >= 1200;

  static double getWidth(BuildContext context) =>
      MediaQuery.of(context).size.width;

  static double getHeight(BuildContext context) =>
      MediaQuery.of(context).size.height;

  static double responsiveFontSize(BuildContext context, double baseSize) {
    final double scaleFactor = getWidth(context) / 375.0; // Base on iPhone 6/7/8 width
    return baseSize * scaleFactor.clamp(0.8, 2.0);
  }

  static EdgeInsets responsivePadding(BuildContext context,
      {double horizontal = 16.0, double vertical = 8.0}) {
    final double scaleFactor = getWidth(context) / 375.0;
    return EdgeInsets.symmetric(
      horizontal: horizontal * scaleFactor.clamp(0.8, 1.5),
      vertical: vertical * scaleFactor.clamp(0.8, 1.5),
    );
  }
}
