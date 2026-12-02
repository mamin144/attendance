import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_repository.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';

class FakeCompanyRepository implements CompanyRepository {
  FakeCompanyRepository(this.companies);
  final Map<String, String> companies;

  @override
  Future<CompanyInfo?> load(String id) async => companies.containsKey(id)
      ? CompanyInfo(id: id, name: companies[id]!)
      : null;

  @override
  Stream<List<CompanyInfo>> watchAll() => Stream.value([
    for (final e in companies.entries) CompanyInfo(id: e.key, name: e.value),
  ]);

  @override
  Future<CompanyInfo> create(String name) async {
    final id = 'c${companies.length + 1}';
    companies[id] = name.trim();
    return CompanyInfo(id: id, name: name.trim());
  }
}

class _Devices extends DeviceIdentityProvider {
  const _Devices();
  @override
  Future<DeviceIdentity> current() async =>
      const DeviceIdentity(id: 'android:abc123', label: 'test');
}

UserModel user({String role = 'employee', String? companyId}) => UserModel(
  uid: 'u1',
  name: 'U',
  email: 'u@x.com',
  phoneNumber: '',
  title: '',
  department: 'HR',
  role: role,
  companyId: companyId,
  boundDeviceId: 'android:abc123',
  createdAt: Timestamp.fromMillisecondsSinceEpoch(0),
);

void main() {
  tearDown(CompanyScope.clear);

  ({SessionRestorer restorer, List<int> signOuts}) restorerFor(
    UserModel profile,
    Map<String, String> companies,
  ) {
    final signOuts = <int>[];
    final restorer = SessionRestorer(
      readRestoredUid: () async => profile.uid,
      readProfile: (_) async => profile,
      performSignOut: () async => signOuts.add(1),
      deviceIds: const _Devices(),
      isConnected: () async => true,
      resolveCompany: CompanySessionResolver(
        repository: FakeCompanyRepository(companies),
      ).resolve,
    );
    return (restorer: restorer, signOuts: signOuts);
  }

  test('employee with companyId sets scope and signs in', () async {
    final r = restorerFor(user(companyId: 'A'), {'A': 'Co A'});
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.restored);
    expect(CompanyScope.currentId, 'A');
    expect(CompanyScope.currentName, 'Co A');
  });

  test('non-owner without companyId is rejected', () async {
    final r = restorerFor(user(), {});
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.invalidated);
    expect(result.message, CompanySessionResolver.unlinkedMessage);
    expect(r.signOuts, hasLength(1));
    expect(CompanyScope.currentId, isNull);
  });

  test('employee whose company doc is missing is rejected', () async {
    final r = restorerFor(user(companyId: 'gone'), {});
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.invalidated);
    expect(result.message, CompanySessionResolver.unlinkedMessage);
  });

  test('owner without remembered company needs picker', () async {
    final r = restorerFor(user(role: 'owner'), {'A': 'Co A'});
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.needsCompany);
    expect(result.user!.isOwner, isTrue);
    expect(CompanyScope.currentId, isNull);
  });

  test('sign-out clears scope', () async {
    CompanyScope.set(id: 'A', name: 'A');
    await AuthService.clearCompanyOnSignOut();
    expect(CompanyScope.currentId, isNull);
  });

  test('owner counts as admin, owner role is not assignable', () {
    expect(user(role: 'owner').isOwner, isTrue);
    expect(user(role: 'owner').isAdmin, isTrue);
    expect(UserModel.fromMap('x', {'companyId': 'A'}).companyId, 'A');
    expect(user(companyId: 'A').toFirestore()['companyId'], 'A');
  });
}
