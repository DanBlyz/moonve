import 'package:material_ui/material_ui.dart';

/// Paleta oficial de Moonve (morado y derivados + complementarios + semánticos).
///
/// Alineada con `docs/05_Diseno_UI_UX/Guia_de_Diseno.md`.
abstract final class MoonvePalette {
  // --- Modo Claro ---
  static const Color lightPrimary = Color(0xFF6D28D9);
  static const Color lightOnPrimary = Color(0xFFFFFFFF);
  static const Color lightPrimaryContainer = Color(0xFFEDE9FE);
  static const Color lightOnPrimaryContainer = Color(0xFF4C1D95);
  static const Color lightSecondary = Color(0xFF0D9488);
  static const Color lightOnSecondary = Color(0xFFFFFFFF);
  static const Color lightSecondaryContainer = Color(0xFFCCFBF1);
  static const Color lightOnSecondaryContainer = Color(0xFF115E59);
  static const Color lightBackground = Color(0xFFF8F7FC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceContainer = Color(0xFFF1EEF9);
  static const Color lightTextPrimary = Color(0xFF1E1B2E);
  static const Color lightTextSecondary = Color(0xFF645E78);
  static const Color lightOutline = Color(0xFFE4E0F0);

  // --- Modo Oscuro ---
  static const Color darkPrimary = Color(0xFFA78BFA);
  static const Color darkOnPrimary = Color(0xFF1E1038);
  static const Color darkPrimaryContainer = Color(0xFF3B1E70);
  static const Color darkOnPrimaryContainer = Color(0xFFEDE9FE);
  static const Color darkSecondary = Color(0xFF2DD4BF);
  static const Color darkOnSecondary = Color(0xFF042F2E);
  static const Color darkSecondaryContainer = Color(0xFF115E59);
  static const Color darkOnSecondaryContainer = Color(0xFFCCFBF1);
  static const Color darkBackground = Color(0xFF12101B);
  static const Color darkSurface = Color(0xFF1C1829);
  static const Color darkSurfaceContainer = Color(0xFF262138);
  static const Color darkTextPrimary = Color(0xFFF3F0FF);
  static const Color darkTextSecondary = Color(0xFFA59EC0);
  static const Color darkOutline = Color(0xFF322C47);
}

/// Extensión de tema para colores semánticos adaptados a modo claro y oscuro.
@immutable
class MoonveSemanticColors extends ThemeExtension<MoonveSemanticColors> {
  const MoonveSemanticColors({
    required this.success,
    required this.successContainer,
    required this.warning,
    required this.warningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.info,
    required this.infoContainer,
  });

  final Color success;
  final Color successContainer;
  final Color warning;
  final Color warningContainer;
  final Color danger;
  final Color dangerContainer;
  final Color info;
  final Color infoContainer;

  static const MoonveSemanticColors light = MoonveSemanticColors(
    success: Color(0xFF059669),
    successContainer: Color(0xFFD1FAE5),
    warning: Color(0xFFD97706),
    warningContainer: Color(0xFFFEF3C7),
    danger: Color(0xFFDC2626),
    dangerContainer: Color(0xFFFEE2E2),
    info: Color(0xFF2563EB),
    infoContainer: Color(0xFFDBEAFE),
  );

  static const MoonveSemanticColors dark = MoonveSemanticColors(
    success: Color(0xFF34D399),
    successContainer: Color(0xFF064E3B),
    warning: Color(0xFFFBBF24),
    warningContainer: Color(0xFF451A03),
    danger: Color(0xFFF87171),
    dangerContainer: Color(0xFF450A0A),
    info: Color(0xFF60A5FA),
    infoContainer: Color(0xFF1E3A8A),
  );

  @override
  MoonveSemanticColors copyWith({
    Color? success,
    Color? successContainer,
    Color? warning,
    Color? warningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? info,
    Color? infoContainer,
  }) {
    return MoonveSemanticColors(
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
    );
  }

  @override
  MoonveSemanticColors lerp(
    covariant ThemeExtension<MoonveSemanticColors>? other,
    double t,
  ) {
    if (other is! MoonveSemanticColors) return this;
    return MoonveSemanticColors(
      success: Color.lerp(success, other.success, t) ?? success,
      successContainer:
          Color.lerp(successContainer, other.successContainer, t) ??
          successContainer,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      warningContainer:
          Color.lerp(warningContainer, other.warningContainer, t) ??
          warningContainer,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      dangerContainer:
          Color.lerp(dangerContainer, other.dangerContainer, t) ??
          dangerContainer,
      info: Color.lerp(info, other.info, t) ?? info,
      infoContainer:
          Color.lerp(infoContainer, other.infoContainer, t) ?? infoContainer,
    );
  }
}

extension MoonveThemeContextX on BuildContext {
  MoonveSemanticColors get semanticColors =>
      Theme.of(this).extension<MoonveSemanticColors>() ??
      MoonveSemanticColors.light;
}
