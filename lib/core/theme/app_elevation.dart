import 'package:flutter/material.dart';

/// Depth hierarchy — flat-first. Borders separate; shadows float.
///
/// - flat: cards, rows, sections (hairline border, no shadow).
/// - floating: nav bar, FAB, sheets, dialogs, menus (one tinted shadow).
/// - overlay: scrim only, no shadow.
class AppElevation {
  static const double flat = 0;

  static List<BoxShadow> floating(Color shadowColor) => [
    BoxShadow(color: shadowColor, blurRadius: 16, offset: const Offset(0, 6)),
  ];

  static List<BoxShadow> sheet(Color shadowColor) => [
    BoxShadow(color: shadowColor, blurRadius: 24, offset: const Offset(0, -8)),
  ];
}
