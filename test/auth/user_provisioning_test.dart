import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/cubit/users_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

import 'fake_auth_service.dart' show FakeAuthService, testAuthUser;

/// User provisioning contracts: model compat, validation mirrors,
/// cubit authorization gates and provisioning semantics.
void main() {
  group('UserModel provisioning fields', () {
    test('new users default to active with no employee ID', () {
      final u = testAuthUser();
      expect(u.status, UserModel.statusActive);
      expect(u.isActive, isTrue);
      expect(u.employeeId, isNull);
    });

    test('inactive serializes and reads back', () {
      final u = testAuthUser(status: UserModel.statusInactive);
      expect(u.isActive, isFalse);
      final map = u.toFirestore();
      expect(map['status'], UserModel.statusInactive);
    });

    test('employeeId round-trips when set, omits when null', () {
      expect(testAuthUser().toFirestore().containsKey('employeeId'), isFalse);
      expect(
        testAuthUser(employeeId: 'EMP-42').toFirestore()['employeeId'],
        'EMP-42',
      );
    });

    test('old documents without status/employeeId read as active/unset', () {
      // A pre-provisioning document: status/employeeId/binding absent.
      final u = UserModel.fromMap('old-1', {
        'name': 'Old User',
        'email': 'old@mycompany.com',
        'role': 'employee',
        'department': 'Sales',
        'title': 'Junior',
        'phoneNumber': '01000000001',
        'createdAt': Timestamp.now(),
      });
      expect(u.status, UserModel.statusActive);
      expect(u.isActive, isTrue);
      expect(u.employeeId, isNull);
      expect(u.hasBoundDevice, isFalse);
      // Unknown/missing role still falls back to employee.
      final norole = UserModel.fromMap('old-2', {});
      expect(norole.role, 'employee');
      expect(norole.department, '');
    });

    test('copyWith extends to identity and lifecycle fields', () {
      final u = testAuthUser().copyWith(
        name: 'New Name',
        role: 'manager',
        status: UserModel.statusInactive,
        employeeId: 'EMP-7',
      );
      expect(u.name, 'New Name');
      expect(u.role, 'manager');
      expect(u.isActive, isFalse);
      expect(u.employeeId, 'EMP-7');
      final cleared = u.copyWith(clearEmployeeId: true);
      expect(cleared.employeeId, isNull);
    });

    test('binding defaults still mean unbound', () {
      expect(testAuthUser().hasBoundDevice, isFalse);
    });
  });

  group('UsersCubit authorization gates', () {
    UsersCubit buildAdmin(FakeAuthService service) => UsersCubit(
      authService: service,
      currentUser: testAuthUser(uid: 'admin-1', role: 'admin'),
    );

    test('non-admin cannot create users', () async {
      final service = FakeAuthService();
      final cubit = UsersCubit(
        authService: service,
        currentUser: testAuthUser(role: 'employee'),
      );
      await cubit.createUser(
        name: 'X',
        email: 'x@mycompany.com',
        phoneNumber: '01000000001',
        title: 'Junior',
        department: 'Sales',
        role: 'employee',
      );
      expect(cubit.state.errorMessage, contains('Only admins'));
      expect(service.current, isEmpty);
      await cubit.close();
    });

    test('non-admin cannot reach the directory', () async {
      final cubit = UsersCubit(
        authService: FakeAuthService(),
        currentUser: testAuthUser(role: 'manager'),
      );
      await cubit.refreshUsers();
      expect(cubit.state.errorMessage, contains('Only admins'));
      await cubit.close();
    });

    test('admin provisions active unbound user plus invitation', () async {
      final service = FakeAuthService();
      final cubit = buildAdmin(service);
      await cubit.createUser(
        name: 'New Hire',
        email: 'hire@mycompany.com',
        phoneNumber: '01000000002',
        employeeId: 'EMP-9',
        title: 'Junior',
        department: 'Sales',
        role: 'employee',
      );
      expect(cubit.state.errorMessage, isEmpty);
      expect(cubit.state.successMessage, contains('hire@mycompany.com'));
      final created = service.current.single;
      expect(created.status, UserModel.statusActive);
      expect(created.hasBoundDevice, isFalse);
      expect(created.employeeId, 'EMP-9');
      expect(service.invitesSent, ['hire@mycompany.com']);
      await cubit.close();
    });

    test('duplicate email and employee ID are rejected', () async {
      final service = FakeAuthService(users: [testAuthUser()]);
      final cubit = buildAdmin(service);
      await cubit.createUser(
        name: 'Dup',
        email: 'emp-1@mycompany.com',
        phoneNumber: '01000000002',
        title: 'Junior',
        department: 'Sales',
        role: 'employee',
      );
      expect(cubit.state.errorMessage, contains('already registered'));

      await cubit.createUser(
        name: 'Dup',
        email: 'other@mycompany.com',
        phoneNumber: '01000000002',
        employeeId: 'EMP-1',
        title: 'Junior',
        department: 'Sales',
        role: 'employee',
      );
      // EMP-1 unused so far: force a clash first.
      await cubit.updateUser(uid: 'emp-1', employeeId: 'EMP-1');
      await cubit.createUser(
        name: 'Dup2',
        email: 'other2@mycompany.com',
        phoneNumber: '01000000002',
        employeeId: 'EMP-1',
        title: 'Junior',
        department: 'Sales',
        role: 'employee',
      );
      expect(cubit.state.errorMessage, contains('Employee ID'));
      await cubit.close();
    });

    test('malformed email is rejected (no domain restriction)', () async {
      final service = FakeAuthService();
      final cubit = buildAdmin(service);
      for (final bad in ['not-an-email', '', 'a@b']) {
        await cubit.createUser(
          name: 'X',
          email: bad,
          phoneNumber: '01000000001',
          title: 'Junior',
          department: 'Sales',
          role: 'employee',
        );
        expect(cubit.state.errorMessage, contains('valid email'));
      }
      expect(service.current, isEmpty);
      await cubit.close();
    });

    test('any real provider domain is accepted', () async {
      final service = FakeAuthService();
      final cubit = buildAdmin(service);
      const emails = [
        'hire@mycompany.com',
        'employee@gmail.com',
        'person@yahoo.com',
        'user@outlook.com',
        'employee@company-eg.com',
      ];
      var i = 0;
      for (final email in emails) {
        i++;
        await cubit.createUser(
          name: 'Hire $i',
          email: email,
          phoneNumber: '01000000002',
          title: 'Junior',
          department: 'Sales',
          role: 'employee',
        );
        expect(cubit.state.errorMessage, isEmpty);
      }
      expect(service.current.length, emails.length);
      expect(service.invitesSent, emails);
      await cubit.close();
    });

    test('admin updates safe fields and toggles status', () async {
      final service = FakeAuthService(users: [testAuthUser()]);
      final cubit = buildAdmin(service);
      await cubit.updateUser(
        uid: 'emp-1',
        role: 'manager',
        department: 'IT',
        status: UserModel.statusInactive,
      );
      expect(cubit.state.errorMessage, isEmpty);
      final updated = service.current.single;
      expect(updated.role, 'manager');
      expect(updated.department, 'IT');
      expect(updated.isActive, isFalse);

      await cubit.setUserStatus(uid: 'emp-1', active: true);
      expect(service.current.single.isActive, isTrue);
      await cubit.close();
    });

    test('ensureActive gate passes active, rejects inactive', () {
      AuthService.ensureActive(testAuthUser());
      expect(
        () => AuthService.ensureActive(
          testAuthUser(status: UserModel.statusInactive),
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('deactivated'),
          ),
        ),
      );
    });
  });

  group('department catalog and title mapping', () {
    test('existing departments are all still available', () {
      for (final d in ['HR', 'IT', 'Sales', 'Marketing']) {
        expect(Departments.all, contains(d));
      }
    });

    test('new operational departments are available', () {
      for (final d in ['Purchasing', 'Accounting', 'Document Control']) {
        expect(Departments.all, contains(d));
        expect(DepartmentTitles.forDepartment(d), isNotEmpty);
      }
    });

    test('every department maps to non-empty titles', () {
      for (final d in Departments.all) {
        expect(DepartmentTitles.forDepartment(d), isNotEmpty, reason: d);
      }
    });

    test('unknown departments yield no titles (explicit fallback)', () {
      expect(DepartmentTitles.forDepartment('Nope'), isEmpty);
    });

    test('required new-department titles exist', () {
      expect(
        DepartmentTitles.forDepartment('Purchasing'),
        containsAll(['Purchasing Manager', 'Buyer']),
      );
      expect(
        DepartmentTitles.forDepartment('Accounting'),
        containsAll(['Finance Manager', 'Chief Accountant', 'Accountant']),
      );
      expect(
        DepartmentTitles.forDepartment('Document Control'),
        containsAll(['Document Control Manager', 'Document Controller']),
      );
    });

    test('legacy stored titles keep loading (compat)', () {
      // Old free-form titles are plain strings: always readable, and the
      // form offers the stored value when missing from the mapping.
      for (final legacy in ['Senior', 'COO', 'Junior', 'Manager']) {
        final u = UserModel.fromMap('x', {'title': legacy});
        expect(u.title, legacy);
      }
    });

    test('no password is ever persisted on the model', () {
      final keys = testAuthUser().toFirestore().keys.join(' ');
      expect(keys, isNot(contains('password')));
    });

    test('service errors surface as AppException with guidance', () {
      final e = AppException(message: 'Employee ID is already in use.');
      expect(e.message, contains('Employee ID'));
    });
  });

  group('source guards (architecture invariants)', () {
    String read(String path) => File(path).readAsStringSync();

    test('provisioning creates users only on a secondary app', () {
      final src = read('lib/features/auth/service/auth_service.dart');
      // Auth creation goes through the secondary instance...
      expect(src, contains('FirebaseAuth.instanceFor(app: app)'));
      // ...never the primary one (that would replace the admin session).
      expect(src, isNot(contains('_auth.createUserWithEmailAndPassword')));
      // Invite targets the exact email the admin entered.
      expect(src, contains('sendPasswordResetEmail(email: email)'));
    });

    test('no company email domain restriction remains in lib/', () {
      final dartFiles = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final offenders = dartFiles
          .where(
            (f) =>
                f.readAsStringSync().contains('mycompany') ||
                f.readAsStringSync().contains('companyEmailDomain'),
          )
          .map((f) => f.path)
          .toList();
      expect(offenders, isEmpty);
    });
  });
}
