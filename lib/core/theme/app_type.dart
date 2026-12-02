import 'package:flutter/material.dart';

/// Typography helpers — hierarchy lives in [ThemeData.textTheme];
/// this file holds what the theme cannot: numeral treatment.
///
/// Operational readings (times, distances, hours, counts, timestamps)
/// render with tabular figures so columns of numbers align like a ledger.
class AppType {
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  /// Applies ledger-style numerals to any text style.
  static TextStyle numeric(TextStyle? style) =>
      (style ?? const TextStyle()).copyWith(fontFeatures: tabularFigures);

  /// Display numerals (hero times, KPI values).
  static TextStyle metric(BuildContext context) => numeric(
    Theme.of(context).textTheme.displaySmall?.copyWith(letterSpacing: -0.5) ??
        const TextStyle(),
  );
}
