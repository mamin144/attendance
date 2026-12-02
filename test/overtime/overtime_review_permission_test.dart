import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/cubit/overtime_cubit.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';

/// `canReviewSession` must mirror `overtimeReviewOk` in firestore.rules
/// (2026-11-30): admins/CEO decide any pending session (their own too);
/// managers only pending sessions of their own department, never their own.
UserModel _user(String uid, String role, {String department = 'IT'}) =>
    UserModel(
      uid: uid,
      name: uid,
      email: '$uid@example.com',
      phoneNumber: '',
      title: '',
      department: department,
      role: role,
      createdAt: Timestamp.fromDate(DateTime(2026)),
    );

OvertimeSession _session({
  String userId = 'emp',
  String department = 'IT',
  String status = OvertimeStatus.pending,
}) =>
    OvertimeSession(
      id: 's1',
      userId: userId,
      userName: userId,
      department: department,
      date: DateTime(2026, 11, 30),
      startTime: DateTime(2026, 11, 30, 18),
      reason: 'Release',
      status: status,
      createdAt: DateTime(2026, 11, 30, 18),
    );

bool _can(UserModel u, OvertimeSession s) {
  final cubit = OvertimeCubit(user: u);
  addTearDown(cubit.close);
  return cubit.canReviewSession(s);
}

void main() {
  test('admin may review any pending session, including their own', () {
    final admin = _user('admin', 'admin');
    expect(_can(admin, _session()), isTrue);
    expect(_can(admin, _session(userId: 'admin')), isTrue);
    expect(_can(admin, _session(department: 'Sales')), isTrue);
  });

  test('ceo counts as admin', () {
    expect(_can(_user('ceo', 'ceo'), _session(userId: 'ceo')), isTrue);
  });

  test('manager: same department only, never their own', () {
    final mgr = _user('mgr', 'manager');
    expect(_can(mgr, _session()), isTrue);
    expect(_can(mgr, _session(department: 'Sales')), isFalse);
    expect(_can(mgr, _session(userId: 'mgr')), isFalse);
    expect(_can(_user('m2', 'manager', department: ''), _session(department: '')), isFalse);
  });

  test('employees never review', () {
    expect(_can(_user('emp2', 'employee'), _session()), isFalse);
  });

  test('only pending sessions are reviewable', () {
    final admin = _user('admin', 'admin');
    expect(_can(admin, _session(status: OvertimeStatus.inProgress)), isFalse);
    expect(_can(admin, _session(status: OvertimeStatus.approved)), isFalse);
    expect(_can(admin, _session(status: OvertimeStatus.rejected)), isFalse);
  });
}
