import 'dart:async';

import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/cubit/overtime_cubit.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';
import 'package:attendance/features/overtime/service/overtime_service.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends OvertimeService {
  _Service() : super(siteService: SiteService());
  final all = StreamController<List<OvertimeSession>>.broadcast();

  @override
  Stream<List<OvertimeSession>> watchAll() => all.stream;

  @override
  Stream<List<OvertimeSession>> watchForUser(String userId) => all.stream
      .map((l) => l.where((s) => s.userId == userId).toList());
}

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

OvertimeSession _s(String id, String userId, String status,
        {String department = 'IT'}) =>
    OvertimeSession(
      id: id,
      userId: userId,
      userName: userId,
      department: department,
      date: DateTime(2026, 12, 4),
      startTime: DateTime(2026, 12, 4, 18),
      reason: 'Release',
      status: status,
      createdAt: DateTime(2026, 12, 4, 18),
    );

void main() {
  test('admin sees who is on overtime right now, not only ended ones', () async {
    final svc = _Service();
    final cubit = OvertimeCubit(service: svc, user: _user('admin', 'admin'));
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await Future<void>.delayed(Duration.zero);
    svc.all.add([
      _s('a', 'emp1', OvertimeStatus.inProgress),
      _s('b', 'emp2', OvertimeStatus.pending),
      _s('c', 'admin', OvertimeStatus.inProgress),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect([for (final s in cubit.othersInProgress) s.id], ['a']);
  });

  test('the admin list stays live: a session started later shows up', () async {
    final svc = _Service();
    final cubit = OvertimeCubit(service: svc, user: _user('admin', 'admin'));
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await Future<void>.delayed(Duration.zero);
    svc.all.add([]);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.items, isEmpty);
    svc.all.add([_s('a', 'emp1', OvertimeStatus.pending)]);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.items, hasLength(1));
  });

  test('a manager sees only their own department on overtime now', () async {
    final svc = _Service();
    final cubit = OvertimeCubit(service: svc, user: _user('mgr', 'manager'));
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await Future<void>.delayed(Duration.zero);
    svc.all.add([
      _s('a', 'emp1', OvertimeStatus.inProgress),
      _s('b', 'emp2', OvertimeStatus.inProgress, department: 'Sales'),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect([for (final s in cubit.othersInProgress) s.id], ['a']);
  });

  test('an employee has no such list', () async {
    final svc = _Service();
    final cubit = OvertimeCubit(service: svc, user: _user('emp1', 'employee'));
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await Future<void>.delayed(Duration.zero);
    svc.all.add([_s('a', 'emp1', OvertimeStatus.inProgress)]);
    await Future<void>.delayed(Duration.zero);
    expect(cubit.othersInProgress, isEmpty);
  });
}
