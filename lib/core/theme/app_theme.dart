import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_colors.dart';
import 'package:attendance/core/theme/app_elevation.dart';
import 'package:attendance/core/theme/app_radius.dart';

/// Industrial Precision theme — one coherent language, two modes.
///
/// Rules: hairlines over shadows, single brand hue, tabular numerals for
/// operational readings (via [AppType]), 48dp touch targets, text scaling
/// respected (no fixed-height text clipping).
class AppTheme {
  static const _fontFamily = 'Roboto';
  static const _fontFallback = ['Segoe UI', 'Tahoma'];

  static ThemeData get lightTheme => _build(
    brightness: Brightness.light,
    scheme: const ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.primary,
      onPrimary: AppColors.white,
      primaryContainer: AppColors.primarySoft,
      onPrimaryContainer: AppColors.primaryDark,
      secondary: AppColors.accent,
      onSecondary: AppColors.white,
      error: AppColors.danger,
      onError: AppColors.white,
      errorContainer: AppColors.dangerSoft,
      onErrorContainer: AppColors.danger,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      surfaceContainerLowest: AppColors.surface,
      surfaceContainerLow: AppColors.surfaceMuted,
      surfaceContainerHighest: Color(0xFFEAF0F8),
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.border,
      outlineVariant: AppColors.borderStrong,
      shadow: Color(0x1F0F172A),
      scrim: AppColors.overlay,
      inverseSurface: Color(0xFF142033),
      onInverseSurface: AppColors.white,
      inversePrimary: Color(0xFF9BBEFF),
    ),
    scaffold: AppColors.scaffoldBackground,
    success: AppColors.success,
    successSoft: AppColors.successSoft,
    warning: AppColors.warning,
    warningSoft: AppColors.warningSoft,
  );

  static ThemeData get darkTheme => _build(
    brightness: Brightness.dark,
    scheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.darkPrimary,
      onPrimary: Color(0xFF0A1428),
      primaryContainer: AppColors.darkPrimarySoft,
      onPrimaryContainer: AppColors.darkPrimary,
      secondary: AppColors.darkAccent,
      onSecondary: Color(0xFF062A2C),
      error: AppColors.darkDanger,
      onError: Color(0xFF2B0D12),
      errorContainer: AppColors.darkDangerSoft,
      onErrorContainer: AppColors.darkDanger,
      surface: AppColors.darkSurface,
      onSurface: AppColors.darkTextPrimary,
      surfaceContainerLowest: AppColors.darkSurfaceMuted,
      surfaceContainerLow: AppColors.darkSurfaceMuted,
      surfaceContainerHighest: AppColors.darkSurfaceElevated,
      onSurfaceVariant: AppColors.darkTextSecondary,
      outline: AppColors.darkBorder,
      outlineVariant: Color(0xFF33465E),
      shadow: Color(0x66000000),
      scrim: Color(0x99000000),
      inverseSurface: Color(0xFFE8EDF5),
      onInverseSurface: Color(0xFF0A1428),
      inversePrimary: AppColors.primary,
    ),
    scaffold: AppColors.darkScaffoldBackground,
    success: AppColors.darkSuccess,
    successSoft: AppColors.darkSuccessSoft,
    warning: AppColors.darkWarning,
    warningSoft: AppColors.darkWarningSoft,
  );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color scaffold,
    required Color success,
    required Color successSoft,
    required Color warning,
    required Color warningSoft,
  }) {
    final isLight = brightness == Brightness.light;
    final onSurface = scheme.onSurface;
    final secondary = scheme.onSurfaceVariant;
    final border = scheme.outline;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
    );

    TextStyle t({
      required double size,
      required FontWeight weight,
      Color? color,
      double? height,
      double? letterSpacing,
    }) => TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? onSurface,
      height: height,
      letterSpacing: letterSpacing,
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: t(size: 20, weight: FontWeight.w700),
      ),
      textTheme: base.textTheme.copyWith(
        displayLarge: t(size: 34, weight: FontWeight.w800, letterSpacing: -0.5),
        displayMedium: t(
          size: 30,
          weight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        displaySmall: t(size: 26, weight: FontWeight.w800, letterSpacing: -0.5),
        headlineMedium: t(size: 24, weight: FontWeight.w800),
        headlineSmall: t(size: 20, weight: FontWeight.w700),
        titleLarge: t(size: 18, weight: FontWeight.w700),
        titleMedium: t(size: 16, weight: FontWeight.w700),
        titleSmall: t(size: 14, weight: FontWeight.w700),
        bodyLarge: t(size: 16, weight: FontWeight.w500, height: 1.45),
        bodyMedium: t(size: 14, weight: FontWeight.w500, height: 1.45),
        bodySmall: t(size: 12, weight: FontWeight.w500, height: 1.4),
        labelLarge: t(size: 14, weight: FontWeight.w700),
        labelMedium: t(
          size: 12,
          weight: FontWeight.w700,
          letterSpacing: 0.4,
          color: secondary,
        ),
        labelSmall: t(
          size: 11,
          weight: FontWeight.w600,
          letterSpacing: 0.4,
          color: secondary,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: t(size: 14, weight: FontWeight.w500, color: secondary),
        prefixIconColor: secondary,
        suffixIconColor: secondary,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: AppElevation.flat,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 50),
          foregroundColor: onSurface,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: isLight
            ? AppColors.surfaceMuted
            : AppColors.darkSurfaceMuted,
        side: BorderSide(color: border),
        labelStyle: t(size: 12, weight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 0.8, space: 1),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: WidgetStateProperty.all(BorderSide(color: border)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? scheme.primary.withValues(alpha: 0.12)
                : scheme.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            return states.contains(WidgetState.selected)
                ? scheme.primary
                : secondary;
          }),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
          textStyle: WidgetStateProperty.all(
            const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? scheme.primary : null;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? scheme.primary.withValues(alpha: 0.35)
              : null;
        }),
      ),
      extensions: [
        AppStatusColors(
          success: success,
          onSuccess: isLight
              ? AppColors.white
              : AppColors.darkScaffoldBackground,
          successSoft: successSoft,
          warning: warning,
          onWarning: isLight
              ? AppColors.white
              : AppColors.darkScaffoldBackground,
          warningSoft: warningSoft,
        ),
      ],
    );
  }
}

/// Semantic status colors via ThemeExtension — theme-aware, no direct
/// AppColors reads in views for status painting.
@immutable
class AppStatusColors extends ThemeExtension<AppStatusColors> {
  const AppStatusColors({
    required this.success,
    required this.onSuccess,
    required this.successSoft,
    required this.warning,
    required this.onWarning,
    required this.warningSoft,
  });

  final Color success;
  final Color onSuccess;
  final Color successSoft;
  final Color warning;
  final Color onWarning;
  final Color warningSoft;

  @override
  AppStatusColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successSoft,
    Color? warning,
    Color? onWarning,
    Color? warningSoft,
  }) => AppStatusColors(
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    successSoft: successSoft ?? this.successSoft,
    warningSoft: warningSoft ?? this.warningSoft,
  );

  @override
  AppStatusColors lerp(AppStatusColors? other, double t) {
    if (other is! AppStatusColors) return this;
    return AppStatusColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
    );
  }

  static AppStatusColors of(BuildContext context) =>
      Theme.of(context).extension<AppStatusColors>()!;
}
