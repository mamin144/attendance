import 'package:cloud_firestore/cloud_firestore.dart';

/// Item 3 (WP-03): one logged mock-location fraud attempt.
///
/// Written fire-and-forget the moment the trust evaluator positively
/// flags a fix as mocked — BEFORE any attendance decision, so it is
/// audit evidence, not part of the attendance flow. The employee is
/// never told: no error, notice or snack is emitted (user decision
/// 2026-11-15) and the alert itself never reaches their UI.
///
/// The coordinates stored are the fix the DEVICE reported. While a mock
/// provider is active the OS routes every fused fix through it, so a
/// client cannot obtain the underlying true position; the record marks
/// the reading as fake instead of pretending otherwise.
class MockAlertModel {
  final String id;
  final String uid;
  final String name;
  final String email;
  final String department;
  final String jobTitle;
  final double latitude;
  final double longitude;
  final double? accuracy;
  final bool isCheckIn;
  final DateTime? reportedAt;

  const MockAlertModel({
    required this.id,
    required this.uid,
    required this.name,
    required this.email,
    required this.department,
    required this.jobTitle,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.isCheckIn = true,
    this.reportedAt,
  });

  factory MockAlertModel.fromFirestore(DocumentSnapshot snap) {
    final data = snap.data()! as Map<String, dynamic>;
    final ts = data['reportedAt'];
    return MockAlertModel(
      id: snap.id,
      uid: (data['uid'] ?? '') as String,
      name: (data['name'] ?? '') as String,
      email: (data['email'] ?? '') as String,
      department: (data['department'] ?? '') as String,
      jobTitle: (data['jobTitle'] ?? '') as String,
      latitude: (data['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (data['longitude'] as num?)?.toDouble() ?? 0,
      accuracy: (data['accuracy'] as num?)?.toDouble(),
      isCheckIn: (data['isCheckIn'] ?? true) as bool,
      reportedAt: ts is Timestamp ? ts.toDate() : null,
    );
  }

  Map<String, dynamic> toFirestore() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'department': department,
      'jobTitle': jobTitle,
      'latitude': latitude,
      'longitude': longitude,
      if (accuracy != null) 'accuracy': accuracy,
      'isCheckIn': isCheckIn,
      // Server-stamped so the employee cannot choose the clock.
      'reportedAt': FieldValue.serverTimestamp(),
    };
  }
}
