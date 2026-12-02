/// Shape language — restrained geometry, concentric nesting.
///
/// field < card < sheet. Children never rounder than their parent:
/// inner radius = outer radius − gap (see design-system nested radii).
class AppRadius {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double pill = 999;
}
