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

  final links = <(String, String)>[];
  LinkResult linkResult = LinkResult.linked;

  @override
  Future<LinkResult> linkMemberByEmail(String email, String companyId) async {
    links.add((email, companyId));
    return linkResult;
  }
}

class _Devices extends DeviceIdentityProvider {
  const _Devices();
  @override
  Future<DeviceIdentity> current() async =>
      const DeviceIdentity(id: 'android:abc123', label: 'test');
}

UserModel user({
  String role = 'employee',
  String? companyId,
  List<String>? companyIds,
}) => UserModel(
  uid: 'u1',
  name: 'U',
  email: 'u@x.com',
  phoneNumber: '',
  title: '',
  department: 'HR',
  role: role,
  companyIds: companyIds ?? [?companyId],
  boundDeviceId: 'android:abc123',
  createdAt: Timestamp.fromMillisecondsSinceEpoch(0),
);

void main() {
  tearDown(CompanyScope.clear);

  ({SessionRestorer restorer, List<int> signOuts}) restorerFor(
    UserModel profile,
    Map<String, String> companies, {
    String? remembered,
  }) {
    final signOuts = <int>[];
    final restorer = SessionRestorer(
      readRestoredUid: () async => profile.uid,
      readProfile: (_) async => profile,
      performSignOut: () async => signOuts.add(1),
      deviceIds: const _Devices(),
      isConnected: () async => true,
      resolveCompany: CompanySessionResolver(
        repository: FakeCompanyRepository(companies),
        rememberedCompany: (_) async => remembered,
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

  test(
    'member of two companies without a remembered pick gets the picker',
    () async {
      final r = restorerFor(user(companyIds: ['A', 'B']), {
        'A': 'Co A',
        'B': 'Co B',
      });
      final result = await r.restorer.restore();
      expect(result.verdict, SessionRestoreVerdict.needsCompany);
      expect(CompanyScope.currentId, isNull);
    },
  );

  test('member of two companies enters the remembered one', () async {
    final r = restorerFor(user(companyIds: ['A', 'B']), {
      'A': 'Co A',
      'B': 'Co B',
    }, remembered: 'B');
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.restored);
    expect(CompanyScope.currentId, 'B');
  });

  test('a remembered company the member left is ignored', () async {
    final r = restorerFor(user(companyIds: ['A', 'B']), {
      'A': 'Co A',
      'B': 'Co B',
      'C': 'Co C',
    }, remembered: 'C');
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.needsCompany);
  });

  test('deleted companies are skipped; one left enters directly', () async {
    final r = restorerFor(user(companyIds: ['gone', 'A']), {'A': 'Co A'});
    final result = await r.restorer.restore();
    expect(result.verdict, SessionRestoreVerdict.restored);
    expect(CompanyScope.currentId, 'A');
  });

  test('sign-out clears scope', () async {
    CompanyScope.set(id: 'A', name: 'A');
    await AuthService.clearCompanyOnSignOut();
    expect(CompanyScope.currentId, isNull);
  });

  test('owner counts as admin, owner role is not assignable', () {
    expect(user(role: 'owner').isOwner, isTrue);
    expect(user(role: 'owner').isAdmin, isTrue);
    // Legacy single-company documents read as a one-item list.
    expect(UserModel.fromMap('x', {'companyId': 'A'}).companyIds, ['A']);
    expect(
      UserModel.fromMap('x', {
        'companyIds': ['A', 'B'],
      }).companyIds,
      ['A', 'B'],
    );
    expect(user(companyId: 'A').toFirestore()['companyIds'], ['A']);
    expect(
      user(companyId: 'A').toFirestore().containsKey('companyId'),
      isFalse,
    );
  });
}
