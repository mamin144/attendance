import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../attendance/fake_attendance_service.dart'
    show
        FakeAttendanceService,
        FakeCaptureService,
        FakeConnectivityProbe,
        TestAttendanceCubit,
        testEmployee,
        testSite;

/// Records the face result handed to an offline capture, then fails
/// (the rest of the capture path has its own tests).
class _RecordingCapture extends FakeCaptureService {
  FaceCheckResult? inFace;
  FaceCheckResult? outFace;

  @override
  Future<OfflineCaptureResult> captureCheckIn({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    inFace = face;
    throw StateError('recorded');
  }

  @override
  Future<OfflineCaptureResult> captureCheckOut({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    required AttendanceRecord? todayRecordEvidence,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    outFace = face;
    throw StateError('recorded');
  }
}

/// The face result picked on the camera screen must travel unchanged
/// through the cubit to the online write, on both punches.
void main() {
  TestAttendanceCubit cubitFor(FakeAttendanceService service) =>
      TestAttendanceCubit(
        attendanceService: service,
        currentUser: testEmployee(),
        positionProvider: () async =>
            MockGeolocator.positionAt(30.0507, 31.2489),
      );

  test('check-in passes the face result to the service', () async {
    final service = FakeAttendanceService(sites: [testSite()]);
    final cubit = cubitFor(service);
    final face = FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.9);
    await cubit.checkIn(face: face);
    expect(service.lastCheckInFace, same(face));
    expect(service.todayRecord!.checkInVerified, isTrue);
    expect(
      service.todayRecord!.checkInVerification.method,
      AttendanceVerificationMethod.onDeviceFace,
    );
    await cubit.close();
  });

  test('check-out passes the face result to the service', () async {
    final service = FakeAttendanceService(sites: [testSite()]);
    final cubit = cubitFor(service);
    await cubit.checkIn();
    expect(service.lastCheckInFace, same(FaceCheckResult.none));
    final face = FaceCheckResult.fromOutcome(FaceOutcome.review, 0.2);
    await cubit.checkOut(face: face);
    expect(service.lastCheckOutFace, same(face));
    expect(service.todayRecord!.checkOutVerified, isFalse);
    await cubit.close();
  });

  test('offline punches pass the face result to local capture', () async {
    final capture = _RecordingCapture();
    final cubit = TestAttendanceCubit(
      attendanceService: FakeAttendanceService(sites: [testSite()]),
      currentUser: testEmployee(),
      positionProvider: () async =>
          MockGeolocator.positionAt(30.0507, 31.2489),
      connectivity: FakeConnectivityProbe.offline(),
      captureService: capture,
    );
    final face = FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.9);
    await cubit.checkIn(face: face);
    expect(capture.inFace, same(face));
    await cubit.checkOut(face: face);
    expect(capture.outFace, same(face));
    await cubit.close();
  });

  test('verification state follows the face outcome', () {
    expect(
      AttendanceVerification.fromFace(FaceCheckResult.none).state,
      AttendanceVerificationState.notAttempted,
    );
    expect(
      AttendanceVerification.fromFace(
        FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.8),
      ).isVerified,
      isTrue,
    );
    expect(
      AttendanceVerification.fromFace(
        FaceCheckResult.fromOutcome(FaceOutcome.review, 0.1),
      ).state,
      AttendanceVerificationState.failed,
    );
  });
}
