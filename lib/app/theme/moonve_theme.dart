import 'package:material_ui/material_ui.dart';

import 'moonve_colors.dart';

/// Temas Claro y Oscuro de Moonve (morado + derivados), pensados para usarse
/// con `ThemeMode.system` siguiendo la configuración del dispositivo móvil.
abstract final class MoonveTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: MoonvePalette.lightPrimary,
      onPrimary: MoonvePalette.lightOnPrimary,
      primaryContainer: MoonvePalette.lightPrimaryContainer,
      onPrimaryContainer: MoonvePalette.lightOnPrimaryContainer,
      secondary: MoonvePalette.lightSecondary,
      onSecondary: MoonvePalette.lightOnSecondary,
      secondaryContainer: MoonvePalette.lightSecondaryContainer,
      onSecondaryContainer: MoonvePalette.lightOnSecondaryContainer,
      error: Color(0xFFDC2626),
      onError: Color(0xFFFFFFFF),
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: MoonvePalette.lightSurface,
      onSurface: MoonvePalette.lightTextPrimary,
      onSurfaceVariant: MoonvePalette.lightTextSecondary,
      surfaceContainerHighest: MoonvePalette.lightSurfaceContainer,
      outline: MoonvePalette.lightOutline,
      outlineVariant: MoonvePalette.lightOutline,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBackground: MoonvePalette.lightBackground,
      surfaceContainer: MoonvePalette.lightSurfaceContainer,
      semantic: MoonveSemanticColors.light,
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: MoonvePalette.darkPrimary,
      onPrimary: MoonvePalette.darkOnPrimary,
      primaryContainer: MoonvePalette.darkPrimaryContainer,
      onPrimaryContainer: MoonvePalette.darkOnPrimaryContainer,
      secondary: MoonvePalette.darkSecondary,
      onSecondary: MoonvePalette.darkOnSecondary,
      secondaryContainer: MoonvePalette.darkSecondaryContainer,
      onSecondaryContainer: MoonvePalette.darkOnSecondaryContainer,
      error: Color(0xFFF87171),
      onError: Color(0xFF450A0A),
      errorContainer: Color(0xFF7F1D1D),
      onErrorContainer: Color(0xFFFEE2E2),
      surface: MoonvePalette.darkSurface,
      onSurface: MoonvePalette.darkTextPrimary,
      onSurfaceVariant: MoonvePalette.darkTextSecondary,
      surfaceContainerHighest: MoonvePalette.darkSurfaceContainer,
      outline: MoonvePalette.darkOutline,
      outlineVariant: MoonvePalette.darkOutline,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBackground: MoonvePalette.darkBackground,
      surfaceContainer: MoonvePalette.darkSurfaceContainer,
      semantic: MoonveSemanticColors.dark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required Color surfaceContainer,
    required MoonveSemanticColors semantic,
  }) {
    final borderRadius = BorderRadius.circular(14);

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      extensions: [semantic],
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(color: colorScheme.outline),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceContainer,
        border: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: borderRadius,
          borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          side: BorderSide(color: colorScheme.outline),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: colorScheme.onPrimaryContainer);
          }
          return IconThemeData(color: colorScheme.onSurfaceVariant);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              color: colorScheme.primary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            );
          }
          return TextStyle(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
            fontSize: 12,
          );
        }),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outline,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
