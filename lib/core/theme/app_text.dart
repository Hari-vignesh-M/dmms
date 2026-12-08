import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Typography — Open Sans only (400/500/600/700/800).
class AppText {
  AppText._();

  static TextTheme textTheme(Color primary, Color secondary) {
    TextStyle s(double size, FontWeight w, {double? h, double ls = 0, Color? c}) =>
        GoogleFonts.openSans(fontSize: size, fontWeight: w, height: h, letterSpacing: ls, color: c ?? primary);

    return TextTheme(
      displayLarge: s(40, FontWeight.w800, h: 1.15, ls: -0.8),
      displayMedium: s(32, FontWeight.w800, h: 1.2, ls: -0.5),
      displaySmall: s(28, FontWeight.w700, h: 1.2, ls: -0.3),
      headlineLarge: s(26, FontWeight.w700, h: 1.25, ls: -0.2),
      headlineMedium: s(22, FontWeight.w700, h: 1.3),
      headlineSmall: s(19, FontWeight.w700, h: 1.3),
      titleLarge: s(17, FontWeight.w600, h: 1.35),
      titleMedium: s(15, FontWeight.w600, h: 1.4),
      titleSmall: s(13.5, FontWeight.w600, h: 1.4),
      bodyLarge: s(15, FontWeight.w400, h: 1.5),
      bodyMedium: s(13.5, FontWeight.w400, h: 1.5),
      bodySmall: s(12, FontWeight.w400, h: 1.45, c: secondary),
      labelLarge: s(13.5, FontWeight.w600, h: 1.2, ls: 0.1),
      labelMedium: s(12, FontWeight.w500, h: 1.2, ls: 0.2),
      labelSmall: s(11, FontWeight.w500, h: 1.2, ls: 0.3, c: secondary),
    );
  }
}
