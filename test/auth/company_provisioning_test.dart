import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

void main() {
  tearDown(CompanyScope.clear);

  test('new managed users belong to the active company', () {
    CompanyScope.set(id: 'A', name: 'Co A');
    final p = AuthService.buildManagedProfile(
      uid: 'u1',
      name: ' Sara ',
      email: 's@x.com',
      phoneNumber: '1',
      title: 't',
      department: 'HR',
      role: UserRole.admin,
      employeeId: null,
    );
    expect(p.companyIds, ['A']);
    expect(p.toFirestore()['companyIds'], ['A']);
    expect(p.name, 'Sara');
  });

  test('the owner role can never be provisioned from the app', () {
    CompanyScope.set(id: 'A', name: 'Co A');
    expect(
      () => AuthService.buildManagedProfile(
        uid: 'u1',
        name: 'x',
        email: 'x@x.com',
        phoneNumber: '',
        title: '',
        department: 'HR',
        role: UserRole.owner,
        employeeId: null,
      ),
      throwsA(isA<AppException>()),
    );
    expect(UserRole.all, isNot(contains(UserRole.owner)));
  });

  test('provisioning without an active company fails', () {
    expect(
      () => AuthService.buildManagedProfile(
        uid: 'u1',
        name: 'x',
        email: 'x@x.com',
        phoneNumber: '',
        title: '',
        department: 'HR',
        role: UserRole.employee,
        employeeId: null,
      ),
      throwsStateError,
    );
  });
}
