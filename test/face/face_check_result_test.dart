import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/face/core/face_policy.dart';

void main() {
  test('no face check: unverified, method none, no score', () {
    const r = FaceCheckResult.none;
    expect(r.verified, isFalse);
    expect(r.method, 'none');
    expect(r.score, isNull);
  });

  test('only a verified outcome is verified', () {
    expect(
      FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.7).verified,
      isTrue,
    );
    final review = FaceCheckResult.fromOutcome(FaceOutcome.review, 0.2);
    expect(review.verified, isFalse);
    expect(review.method, 'onDeviceFace');
    expect(review.score, 0.2);
    expect(review.needsReview, isTrue);
  });

  test('check-out map carries the face result', () {
    final map = AttendanceService.checkOutWriteMap(
      location: const GeoPoint(1, 2),
      photoUrl: null,
      siteId: 's',
      siteName: 'S',
      face: FaceCheckResult.fromOutcome(FaceOutcome.verified, 0.66),
    );
    expect(map['checkOutVerified'], isTrue);
    expect(map['checkOutFaceMethod'], 'onDeviceFace');
    expect(map['checkOutFaceScore'], 0.66);
  });
}
