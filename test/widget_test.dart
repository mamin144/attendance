import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/attendance/reports/model/report_builder.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';

/// Project invariant tests (replaces the stale default counter test that
/// never matched this application).
///
/// Pure-Dart checks with zero Firebase/platform dependencies: safe to run
/// anywhere `flutter test` runs, and they pin the contracts other phases
/// rely on (routes, collections, thresholds, defaults).
void main() {
  group('app routing contracts', () {
    test('route names are non-empty and unique', () {
      final routes = [
        RouteName.splash,
        RouteName.login,
        RouteName.signup,
        RouteName.home,
        RouteName.appShell,
        RouteName.adminSites,
        RouteName.adminDevices,
        RouteName.tracking,
        RouteName.reports,
      ];
      expect(routes.every((r) => r.isNotEmpty), isTrue);
      expect(routes.toSet().length, routes.length);
    });

    test('workspace ships attendance-focused by default', () {
      // Flipping this restores hidden sections; the default must stay
      // attendance-focused per the approved plan.
      expect(FeatureFlags.fullWorkspace, isFalse);
    });
  });

  group('firestore collection contracts', () {
    test('collection names are non-empty and unique', () {
      final collections = [
        AppConstants.usersCollection,
        AppConstants.postsCollection,
        AppConstants.tasksCollection,
        AppConstants.attendanceCollection,
        AppConstants.faceProfilesCollection,
        AppConstants.ticketsCollection,
        AppConstants.sitesCollection,
        AppConstants.locationRequestsCollection,
      ];
      expect(collections.every((c) => c.isNotEmpty), isTrue);
      expect(collections.toSet().length, collections.length);
    });
  });

  group('attendance policy constants', () {
    test('default site radius is 100m', () {
      expect(SiteModel.defaultRadiusMeters, 100.0);
    });

    test('anomaly threshold is conservative and documented', () {
      // Faster than any plausible same-day ground travel between sites.
      expect(ReportBuilder.maxPlausibleSpeedKmh, 300.0);
    });

    test('report queries stay explicitly bounded', () {
      // Imported for its constant only; the bound itself is the contract.
      expect(ReportsService.reportPageLimit, 500);
    });
  });
}
