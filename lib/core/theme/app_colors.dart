import 'dart:ui';

/// Full color system — "Industrial Precision" direction.
///
/// One brand hue (signal blue), one geo accent (teal), full semantic set.
/// Neutrals are a single cool-tinted family in both modes. Surfaces use
/// hairlines over shadows (flat-first elevation strategy).
class AppColors {
  // Brand — signal blue (continuity with the shipped product).
  static const Color primary = Color(0xFF165DFF);
  static const Color primaryDark = Color(0xFF0D47C7);
  static const Color primarySoft = Color(0xFFE3ECFF);

  // Geo accent — reserved for location/verified states only.
  static const Color accent = Color(0xFF00A6A6);
  static const Color accentSoft = Color(0xFFD9F4F4);

  // Semantics — status only, always paired with icon + text, never alone.
  static const Color danger = Color(0xFFFF4D5E);
  static const Color dangerSoft = Color(0xFFFFE3E6);
  static const Color success = Color(0xFF16A34A);
  static const Color successSoft = Color(0xFFDCF3E3);
  static const Color warning = Color(0xFFFF9F1A);
  static const Color warningSoft = Color(0xFFFFF0D6);
  static const Color info = Color(0xFF165DFF);
  static const Color infoSoft = Color(0xFFE3ECFF);

  // Light surfaces.
  static const Color scaffoldBackground = Color(0xFFF4F7FB);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF7FAFF);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFDDE5F0);
  static const Color borderStrong = Color(0xFFC9D5E4);
  static const Color textPrimary = Color(0xFF172033);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color disabled = Color(0xFFCBD5E1);
  static const Color overlay = Color(0x660F172A);

  // Dark surfaces — tinted navy, never pure black; borders stay visible.
  static const Color darkPrimary = Color(0xFF77A8FF);
  static const Color darkPrimarySoft = Color(0xFF1B2C4E);
  static const Color darkAccent = Color(0xFF2DD4D4);
  static const Color darkAccentSoft = Color(0xFF123A3E);
  static const Color darkDanger = Color(0xFFFF7A88);
  static const Color darkDangerSoft = Color(0xFF452027);
  static const Color darkSuccess = Color(0xFF4ADE80);
  static const Color darkSuccessSoft = Color(0xFF14382A);
  static const Color darkWarning = Color(0xFFFFB84D);
  static const Color darkWarningSoft = Color(0xFF45330F);
  static const Color darkScaffoldBackground = Color(0xFF09111F);
  static const Color darkSurface = Color(0xFF101A2C);
  static const Color darkSurfaceElevated = Color(0xFF16233A);
  static const Color darkSurfaceMuted = Color(0xFF0C1526);
  static const Color darkBorder = Color(0xFF243349);
  static const Color darkTextPrimary = Color(0xFFF5F7FB);
  static const Color darkTextSecondary = Color(0xFF9BA9C1);
  static const Color darkTextMuted = Color(0xFF64748B);

  static const Color white = Color(0xFFFFFFFF);
}
