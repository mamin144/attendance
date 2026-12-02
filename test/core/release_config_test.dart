import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/routes/route_name.dart';

/// Release-configuration gates.
///
/// These assertions guard a failure that is invisible on a developer
/// machine: `kReleaseMode` is false under `flutter test`, so a
/// release-only mistake never shows up locally and only appears in a
/// shipped APK.
void main() {
  group('FeatureFlags', () {
    test('full workspace is still off', () {
      // Not a release gate, but pinned so a flip cannot slip through
      // unnoticed in the same file.
      expect(FeatureFlags.fullWorkspace, isFalse);
    });
  });

  group('route names', () {
    test('no duplicate paths', () {
      final names = <String>[
        RouteName.splash,
        RouteName.login,
        RouteName.signup,
        RouteName.forgetPassword,
        RouteName.layout,
        RouteName.addEvent,
        RouteName.home,
        RouteName.appShell,
        RouteName.favorite,
        RouteName.viewDetails,
        RouteName.editEvent,
        RouteName.theme,
        RouteName.onBoarding,
        RouteName.adminSites,
        RouteName.adminDevices,
        RouteName.adminUsers,
        RouteName.tracking,
        RouteName.reports,
      ];

      expect(names.toSet().length, names.length);
    });
  });
}