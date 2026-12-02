import 'package:flutter/widgets.dart';

/// Structural breakpoints — central, no magic widths in screens.
///
/// ScreenUtil scales dimensions; THESE decide structure. Anything that
/// depends on available space (columns, rails, tables) branches on
/// [AppBreakpoint], never on scaled pixels.
enum AppBreakpoint { compact, medium, expanded }

class AppBreakpoints {
  static const double mediumMinWidth = 600;
  static const double expandedMinWidth = 1024;

  /// Max content width so phone UI doesn't stretch on tablets/desktop.
  static const double maxContentWidth = 720;

  static AppBreakpoint of(BuildContext context) {
    final width = MediaQuery.widthOf(context);
    if (width >= expandedMinWidth) return AppBreakpoint.expanded;
    if (width >= mediumMinWidth) return AppBreakpoint.medium;
    return AppBreakpoint.compact;
  }
}

extension AppBreakpointX on AppBreakpoint {
  bool get isCompact => this == AppBreakpoint.compact;
  bool get isMedium => this == AppBreakpoint.medium;
  bool get isExpanded => this == AppBreakpoint.expanded;
  bool get isMediumOrExpanded => this != AppBreakpoint.compact;
}
