import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_text.dart';

/// Centralised ThemeData. Every module uses these; never hardcode colors in screens.
class AppTheme {
  AppTheme._();

  static const double radius = 12;

  static ThemeData get light => _build(
        brightness: Brightness.light,
        scheme: const ColorScheme(
          brightness: Brightness.light,
          primary: AppColors.primary,
          onPrimary: Colors.white,
          secondary: AppColors.secondary,
          onSecondary: Colors.white,
          primaryContainer: AppColors.primaryLight,
          onPrimaryContainer: AppColors.primaryDark,
          surface: AppColors.card,
          onSurface: AppColors.textPrimary,
          onSurfaceVariant: AppColors.textSecondary,
          surfaceContainerLowest: AppColors.background,
          surfaceContainerLow: AppColors.backgroundAlt,
          surfaceContainer: AppColors.backgroundAlt,
          surfaceContainerHighest: AppColors.primaryLight,
          outline: AppColors.border,
          outlineVariant: AppColors.border,
          error: AppColors.danger,
          onError: Colors.white,
        ),
        scaffold: AppColors.backgroundAlt,
        border: AppColors.border,
        inputFill: AppColors.primaryLight.withValues(alpha: 0.55),
        text: AppColors.textPrimary,
        textSecondary: AppColors.textSecondary,
        heading: AppColors.primaryDark,
      );

  static ThemeData get dark => _build(
        brightness: Brightness.dark,
        scheme: const ColorScheme(
          brightness: Brightness.dark,
          primary: AppColors.darkAccent,
          onPrimary: Color(0xFF2A1416),
          secondary: AppColors.secondary,
          onSecondary: Color(0xFF2A1416),
          primaryContainer: Color(0xFF3D2327),
          onPrimaryContainer: AppColors.darkTextPrimary,
          surface: AppColors.darkSurface,
          onSurface: AppColors.darkTextPrimary,
          onSurfaceVariant: AppColors.darkTextSecondary,
          surfaceContainerLowest: AppColors.darkBackground,
          surfaceContainerLow: AppColors.darkBackground,
          surfaceContainer: AppColors.darkSurface,
          surfaceContainerHighest: AppColors.darkSurfaceHigh,
          outline: AppColors.darkBorder,
          outlineVariant: AppColors.darkBorder,
          error: Color(0xFFEF5350),
          onError: Colors.black,
        ),
        scaffold: AppColors.darkBackground,
        border: AppColors.darkBorder,
        inputFill: AppColors.darkSurfaceHigh,
        text: AppColors.darkTextPrimary,
        textSecondary: AppColors.darkTextSecondary,
        heading: AppColors.darkTextPrimary,
      );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color scaffold,
    required Color border,
    required Color inputFill,
    required Color text,
    required Color textSecondary,
    required Color heading,
  }) {
    final textTheme = AppText.textTheme(text, textSecondary);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    OutlineInputBorder inputBorder(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: c, width: w));

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      canvasColor: scheme.surface,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      fontFamily: textTheme.bodyMedium?.fontFamily,
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: heading,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: heading),
      ),
      // PrimaryButtonTheme
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: shape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          elevation: 0,
          minimumSize: const Size(44, 46),
          shape: shape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: brightness == Brightness.light ? AppColors.primary : scheme.primary,
          side: BorderSide(color: brightness == Brightness.light ? AppColors.secondary : border),
          minimumSize: const Size(44, 46),
          shape: shape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.primary, textStyle: textTheme.labelLarge, shape: shape),
      ),
      // InputDecorationTheme
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: textTheme.bodyMedium?.copyWith(color: textSecondary),
        hintStyle: textTheme.bodyMedium?.copyWith(color: textSecondary.withValues(alpha: 0.8)),
        border: inputBorder(Colors.transparent),
        enabledBorder: inputBorder(border),
        focusedBorder: inputBorder(scheme.primary, 1.6),
        errorBorder: inputBorder(scheme.error),
        focusedErrorBorder: inputBorder(scheme.error, 1.6),
      ),
      // CardTheme
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: border)),
      ),
      // DataTableTheme
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(brightness == Brightness.light ? AppColors.primaryLight : AppColors.darkSurfaceHigh),
        headingTextStyle: textTheme.labelLarge?.copyWith(color: heading, fontWeight: FontWeight.w700),
        dataTextStyle: textTheme.bodyMedium,
        dividerThickness: 1,
        horizontalMargin: 16,
        columnSpacing: 24,
        dataRowMinHeight: 52,
        dataRowMaxHeight: 60,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
      ),
      // NavigationTheme
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStatePropertyAll(textTheme.labelSmall?.copyWith(color: text)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: AppColors.primaryDark,
        selectedIconTheme: const IconThemeData(color: Colors.white),
        unselectedIconTheme: IconThemeData(color: Colors.white.withValues(alpha: 0.7)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titleTextStyle: textTheme.titleLarge?.copyWith(color: heading),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.primaryContainer,
        side: BorderSide(color: border),
        labelStyle: textTheme.labelMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.primaryDark,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : null),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : null),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: AppColors.primaryDark, borderRadius: BorderRadius.circular(6)),
        textStyle: textTheme.bodySmall?.copyWith(color: Colors.white),
      ),
    );
  }
}
