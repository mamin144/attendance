import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_attendance_service.dart'
    show FakeAttendanceService, TestAttendanceCubit, testEmployee;

/// The GPS fix is started when the punch button is tapped, so it is
/// ready by the time the face check ends instead of starting then.
void main() {
  test('a prefetched fix is used by the punch, not read again', () async {
    var reads = 0;
    final cubit = TestAttendanceCubit(
      attendanceService: FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async {
        reads++;
        return MockGeolocator.positionAt(30.0507, 31.2489);
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final before = reads;
    cubit.prefetchLocation();
    await cubit.checkIn();
    expect(cubit.state.status, AttendanceStatus.success);
    expect(reads - before, 1);
    await cubit.close();
  });

  test('a prefetch that failed is read again at the punch', () async {
    var reads = 0;
    var fail = false;
    final cubit = TestAttendanceCubit(
      attendanceService: FakeAttendanceService(),
      currentUser: testEmployee(),
      positionProvider: () async {
        reads++;
        if (fail) {
          fail = false;
          throw StateError('permission not granted yet');
        }
        return MockGeolocator.positionAt(30.0507, 31.2489);
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final before = reads;
    fail = true;
    cubit.prefetchLocation();
    await Future<void>.delayed(Duration.zero);
    await cubit.checkIn();
    expect(cubit.state.status, AttendanceStatus.success);
    expect(reads - before, 2);
    await cubit.close();
  });
}
