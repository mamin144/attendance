import 'dart:async';

import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Global flutter_test bootstrap, automatically loaded before every suite.
///
/// Leak tracking is ON for the whole unit + widget suite: [LeakTesting.enable]
/// makes flutter_test route retention detection through leak_tracker, so a
/// test fails when a widget or its resources are torn down while still
/// retained — undisposed State/ChangeNotifier/Bloc, AnimationController,
/// Timers, or WidgetsBinding observers that were added and never removed.
///
/// Scope choice: tracking starts INSIDE each test (per-isolation defaults),
/// which keeps unrelated suites from flagging each other on async teardown
/// noise.
///
/// Triage history (first full run, 2026-10-26): the only app-owned leak was
/// `CurvedAnimation` wrappers created in initState and never disposed —
/// fixed at the source by switching to disposable-free `CurveTween` in
/// login_view.dart, app_shell.dart and groups_tab.dart. What remains is
/// package-internal noise, allowlisted below with reasons; re-evaluate on
/// dependency upgrades.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LeakTesting.settings = LeakTesting.settings.withIgnored(
    classes: [
      // flutter_map internals: MapInteractiveViewer creates its state
      // ValueNotifier<bool>s inside a LayoutBuilder layout pass; when the map
      // is torn down in the same frame (widget tests pump once) the package
      // never disposes them. Nothing app-side can free these, and the class
      // is generated exclusively by the package in this suite.
      'ValueNotifier<bool>',
      // OSM tile pipeline: TileImage keeps a live image + a keepAlive handle
      // in the flutter ImageCache while tiles are resolving; map teardown
      // inside testWidgets abandons them before disposal. Framework/keep-
      // alive noise, not retained app state.
      'ImageStreamCompleterHandle',
      '_LiveImage',
    ],
  );
  LeakTesting.enable();
  await testMain();
}
