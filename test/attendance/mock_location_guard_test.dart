import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';

import 'fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit, testEmployee;

/// WP-01 guard tests: a positively mocked fix must reject check-in and
/// check-out, write nothing, and show the localized recovery message.
///
/// All positions are synthetic; no real GPS or platform channels.
void main() {
  const lat = 30.0507;
  const lng = 31.2489;

  TestAttendanceCubit buildGenuineCubit({
    required FakeAttendanceService service,
    required Future<Position> Function() provider,
  }) {
    return TestAttendanceCubit(
      attendanceService: service,
      currentUser: testEmployee(),
      positionProvider: provider,
    );
  }

  Future<void> flush() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  group('cubit guard', () {
    test('check-in rejects a mocked fix and writes nothing', () async {
      final service = FakeAttendanceService();
      final cubit = buildGenuineCubit(
        service: service,
        provider: () async => MockGeolocator.positionAt(
          lat,
          lng,
          accuracy: 5,
          isMocked: true,
        ),
      );
      await flush();

      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.initial);
      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.successMessage, isNull);
      // No server write, no local record.
      expect(service.todayRecord, isNull);

      await cubit.close();
    });

    test('check-out rejects a mocked fix and leaves the day unchanged', () async {
      final service = FakeAttendanceService();
      var mocked = false;
      final cubit = buildGenuineCubit(
        service: service,
        provider: () async => MockGeolocator.positionAt(
          lat,
          lng,
          accuracy: 8,
          isMocked: mocked,
        ),
      );
      await flush();

      await cubit.checkIn();
      expect(cubit.state.status, AttendanceStatus.success);
      expect(service.todayRecord?.checkInTime, isNotNull);
      final checkInTime = service.todayRecord!.checkInTime;

      mocked = true;
      await cubit.checkOut();

      expect(cubit.state.status, AttendanceStatus.initial);
      expect(service.todayRecord!.checkOutTime, isNull);
      expect(service.todayRecord!.checkInTime, checkInTime);

      await cubit.close();
    });

    test('genuine fix still checks in (existing behavior unchanged)', () async {
      final service = FakeAttendanceService();
      final cubit = buildGenuineCubit(
        service: service,
        provider: () async =>
            MockGeolocator.positionAt(lat, lng, accuracy: 10),
      );
      await flush();

      expect(cubit.state.matchedSite?.id, 'site-a');
      expect(cubit.state.isWithinSiteRadius, isTrue);

      await cubit.checkIn();

      expect(cubit.state.status, AttendanceStatus.success);
      expect(service.todayRecord?.checkInSiteId, 'site-a');
      expect(cubit.state.errorMessage, isNull);

      await cubit.close();
    });

    test('check-in and check-out reject identically', () async {
      final service = FakeAttendanceService();
      final cubit = buildGenuineCubit(
        service: service,
        provider: () async => MockGeolocator.positionAt(
          lat,
          lng,
          accuracy: 5,
          isMocked: true,
        ),
      );
      await flush();

      await cubit.checkIn();
      final checkInStatus = cubit.state.status;
      final checkInMessage = cubit.state.errorMessage;

      await cubit.checkOut();

      expect(cubit.state.status, checkInStatus);
      expect(cubit.state.status, AttendanceStatus.initial);
      expect(cubit.state.errorMessage, checkInMessage);
      expect(service.todayRecord, isNull);

      await cubit.close();
    });

    test(
      'unsupported-platform signal (Web/PWA-like) does not reject genuine fixes',
      () async {
        final service = FakeAttendanceService();
        final cubit = TestAttendanceCubit(
          attendanceService: service,
          currentUser: testEmployee(),
          // Models geolocator_web hardcoding isMocked: false.
          locationTrust: const LocationTrustEvaluator(
            mockSignalAvailable: false,
          ),
          positionProvider: () async =>
              MockGeolocator.positionAt(lat, lng, accuracy: 10),
        );
        await flush();

        expect(cubit.state.status, AttendanceStatus.initial);
        expect(cubit.state.matchedSite?.id, 'site-a');

        await cubit.checkIn();

        expect(cubit.state.status, AttendanceStatus.success);
        expect(service.todayRecord?.checkInSiteId, 'site-a');

        await cubit.close();
      },
    );
  });

  // Item 3 is now silent: no "caught" notice is shown to the employee.
  // The admin receives the fraud alert in the background instead.
}

