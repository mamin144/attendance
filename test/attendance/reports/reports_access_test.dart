import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/reports/model/report_models.dart';
import 'package:attendance/features/attendance/reports/service/reports_service.dart';

import '../../auth/fake_auth_service.dart' show testAuthUser;

/// Phase 5 access tests: scope resolution per role (pure production
/// gate; Firestore rules enforce the same boundaries per document —
/// verified statically, emulator unavailable).
void main() {
  group('ReportsService.resolveScope', () {
    test('admin: free scope (user, department, everyone)', () {
      const admin = 'admin-1';
      final byUser = ReportsService.resolveScope(
        requester: testAuthUser(role: 'admin', uid: admin),
        userId: 'u9',
      );
      expect(byUser, const ReportScope(userId: 'u9'));

      final byDept = ReportsService.resolveScope(
        requester: testAuthUser(role: 'admin', uid: admin),
        department: 'IT',
      );
      expect(byDept, const ReportScope(department: 'IT'));

      final all = ReportsService.resolveScope(
        requester: testAuthUser(role: 'admin', uid: admin),
      );
      expect(all, const ReportScope.everyone());
    });

    test('manager: own department forced', () {
      final scope = ReportsService.resolveScope(
        requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
      );
      // testAuthUser department is Sales.
      expect(scope, const ReportScope(department: 'Sales'));
    });

    test('manager: explicit own department accepted', () {
      final scope = ReportsService.resolveScope(
        requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
        department: 'Sales',
      );
      expect(scope, const ReportScope(department: 'Sales'));
    });

    test('manager: other department denied', () {
      expect(
        () => ReportsService.resolveScope(
          requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
          department: 'IT',
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('manager: single-user targeting denied', () {
      expect(
        () => ReportsService.resolveScope(
          requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
          userId: 'u9',
        ),
        throwsA(isA<AppException>()),
      );
    });

    test('employee: self only, forced on empty', () {
      final self = ReportsService.resolveScope(
        requester: testAuthUser(uid: 'emp-1'),
      );
      expect(self, const ReportScope(userId: 'emp-1'));

      final explicitSelf = ReportsService.resolveScope(
        requester: testAuthUser(uid: 'emp-1'),
        userId: 'emp-1',
      );
      expect(explicitSelf, const ReportScope(userId: 'emp-1'));
    });

    test('employee: other records denied', () {
      expect(
        () => ReportsService.resolveScope(
          requester: testAuthUser(uid: 'emp-1'),
          userId: 'emp-2',
        ),
        throwsA(isA<AppException>()),
      );
      expect(
        () => ReportsService.resolveScope(
          requester: testAuthUser(uid: 'emp-1'),
          department: 'Sales',
        ),
        throwsA(isA<AppException>()),
      );
    });
  });

  // The Excel export reuses this same gate: it renders the report the
  // service already authorised, so these must hold for daily too — the
  // only difference is the ReportRange.
  group('daily reports use the identical scope gate', () {
    test('daily range resolves the same scopes as week and month', () {
      final admin = ReportsService.resolveScope(
        requester: testAuthUser(role: 'admin', uid: 'admin-1'),
      );
      final manager = ReportsService.resolveScope(
        requester: testAuthUser(role: 'manager', uid: 'mgr-1'),
      );
      final employee = ReportsService.resolveScope(
        requester: testAuthUser(uid: 'emp-1'),
      );

      expect(admin, const ReportScope.everyone());
      expect(manager, const ReportScope(department: 'Sales'));
      expect(employee, const ReportScope(userId: 'emp-1'));
    });

    test('a daily report cannot widen scope through the range alone', () {
      // resolveScope never receives a range, so there is no argument the
      // caller could use to escape it — the range only narrows dates.
      final scope = ReportsService.resolveScope(
        requester: testAuthUser(uid: 'emp-1'),
      );

      expect(scope.userId, 'emp-1');
      expect(scope.all, isFalse);
      expect(scope.department, isNull);
    });
  });
}
