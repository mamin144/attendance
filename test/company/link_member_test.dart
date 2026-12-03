import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_repository.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/company/view/companies_admin_view.dart';

import '../auth/company_session_test.dart' show FakeCompanyRepository;
import 'company_views_test.dart' show owner;

class _TakenEmailAuthService extends AuthService {
  _TakenEmailAuthService() : super(firestore: FakeFirebaseFirestore());
  @override
  Future<String> createProvisionedAuthUser({
    required String email,
    required String password,
  }) async => throw FirebaseAuthException(code: 'email-already-in-use');
}

void main() {
  late FakeFirebaseFirestore db;
  late CompanyRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = CompanyRepository(firestore: db);
  });
  tearDown(CompanyScope.clear);

  Future<List<dynamic>?> idsOf(String uid) async =>
      (await db.collection('users').doc(uid).get()).data()!['companyIds']
          as List<dynamic>?;

  test('links an existing member to another company', () async {
    await db.collection('users').doc('u1').set({
      'email': 'sara@x.com',
      'role': 'admin',
      'companyIds': ['A'],
    });
    expect(
      await repo.linkMemberByEmail(' Sara@X.com ', 'B'),
      LinkResult.linked,
    );
    expect(await idsOf('u1'), ['A', 'B']);
  });

  test('a legacy single companyId is kept when linking', () async {
    await db.collection('users').doc('u1').set({
      'email': 'sara@x.com',
      'role': 'admin',
      'companyId': 'A',
    });
    expect(await repo.linkMemberByEmail('sara@x.com', 'B'), LinkResult.linked);
    expect(await idsOf('u1'), ['A', 'B']);
  });

  test('already a member changes nothing', () async {
    await db.collection('users').doc('u1').set({
      'email': 'sara@x.com',
      'role': 'admin',
      'companyIds': ['A'],
    });
    expect(
      await repo.linkMemberByEmail('sara@x.com', 'A'),
      LinkResult.alreadyMember,
    );
    expect(await idsOf('u1'), ['A']);
  });

  test('unknown email and the owner are refused', () async {
    await db.collection('users').doc('o1').set({
      'email': 'boss@x.com',
      'role': 'owner',
    });
    expect(
      await repo.linkMemberByEmail('nobody@x.com', 'A'),
      LinkResult.notFound,
    );
    expect(await repo.linkMemberByEmail('boss@x.com', 'A'), LinkResult.owner);
    expect(await idsOf('o1'), isNull);
  });

  test('an admin creating a taken email is told the owner links it', () async {
    CompanyScope.set(id: 'A', name: 'Co A');
    await expectLater(
      _TakenEmailAuthService().provisionManagedUser(
        name: 'Sara',
        email: 'sara@x.com',
        phoneNumber: '',
        title: '',
        department: 'HR',
        role: 'employee',
      ),
      throwsA(
        isA<AppException>().having(
          (e) => e.message,
          'message',
          contains('المالك'),
        ),
      ),
    );
  });

  testWidgets('owner links an email from the companies screen', (tester) async {
    final fake = FakeCompanyRepository({'A': 'Co A'});
    await tester.pumpWidget(
      MaterialApp(
        home: CompaniesAdminView(user: owner(), repository: fake),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('companyLink-A')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('linkEmail')), 'sara@x.com');
    await tester.tap(find.text('ربط'));
    await tester.pumpAndSettle();
    expect(fake.links, [('sara@x.com', 'A')]);
  });
}
