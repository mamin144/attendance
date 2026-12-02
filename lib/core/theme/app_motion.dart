/// Motion language — one signature feel: quick, weighted, quiet.
///
/// Micro-interactions ~150ms, larger transitions ~220ms, ease-out.
/// Motion explains a state change; it never decorates.
class AppMotion {
  static const Duration micro = Duration(milliseconds: 150);
  static const Duration standard = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 320);
}
