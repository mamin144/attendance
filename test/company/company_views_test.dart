import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/routes/app_router.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/company/view/companies_admin_view.dart';
import 'package:attendance/features/company/view/company_picker_view.dart';

import '../auth/company_session_test.dart' show FakeCompanyRepository;

UserModel owner() => UserModel(
  uid: 'o1',
  name: 'Owner',
  email: 'o@x.com',
  phoneNumber: '',
  title: '',
  department: 'HR',
  role: 'owner',
  createdAt: Timestamp.fromMillisecondsSinceEpoch(0),
);

Widget host(Widget home, List<String> opened) => MaterialApp(
  home: home,
  onGenerateRoute: (s) {
    opened.add(s.name!);
    return MaterialPageRoute(
      builder: (_) => Scaffold(body: Text('ROUTE ${s.name}')),
    );
  },
);

void main() {
  tearDown(CompanyScope.clear);

  testWidgets('tapping a company sets scope and opens shell', (tester) async {
    final opened = <String>[];
    final repo = FakeCompanyRepository({'A': 'Co A', 'B': 'Co B'});
    await tester.pumpWidget(
      host(CompanyPickerView(user: owner(), repository: repo), opened),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Co B'));
    await tester.pumpAndSettle();
    expect(CompanyScope.currentId, 'B');
    expect(CompanyScope.currentName, 'Co B');
    expect(opened, [RouteName.appShell]);
  });

  testWidgets('picker with no companies offers to add one', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      host(
        CompanyPickerView(user: owner(), repository: FakeCompanyRepository({})),
        opened,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة شركة'));
    await tester.pumpAndSettle();
    expect(opened, [RouteName.companiesAdmin]);
  });

  testWidgets('adding a company calls create with trimmed name', (
    tester,
  ) async {
    final repo = FakeCompanyRepository({});
    await tester.pumpWidget(
      host(CompaniesAdminView(user: owner(), repository: repo), []),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('addCompany')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('companyName')), '  Co New  ');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    expect(repo.companies.values, ['Co New']);
  });

  testWidgets('company users button switches scope and opens users screen', (
    tester,
  ) async {
    final opened = <String>[];
    final repo = FakeCompanyRepository({'A': 'Co A'});
    await tester.pumpWidget(
      host(CompaniesAdminView(user: owner(), repository: repo), opened),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('companyUsers-A')));
    await tester.pumpAndSettle();
    expect(CompanyScope.currentId, 'A');
    expect(opened, [RouteName.adminUsers]);
  });

  testWidgets('a member sees only their own companies', (tester) async {
    final member = UserModel.fromMap('m1', {
      'role': 'admin',
      'companyIds': ['A', 'B'],
    });
    final repo = FakeCompanyRepository({'A': 'Co A', 'B': 'Co B', 'C': 'Co C'});
    await tester.pumpWidget(
      host(CompanyPickerView(user: member, repository: repo), []),
    );
    await tester.pumpAndSettle();
    expect(find.text('Co A'), findsOneWidget);
    expect(find.text('Co B'), findsOneWidget);
    expect(find.text('Co C'), findsNothing);
    expect(find.text('إضافة شركة'), findsNothing);
  });

  test('picker is for the owner and multi-company members only', () {
    final one = UserModel.fromMap('a', {
      'role': 'admin',
      'companyIds': ['A'],
    });
    final two = UserModel.fromMap('b', {
      'role': 'employee',
      'companyIds': ['A', 'B'],
    });
    expect(AppRouter.redirectsFromPicker(null), isTrue);
    expect(AppRouter.redirectsFromPicker(one), isTrue);
    expect(AppRouter.redirectsFromPicker(two), isFalse);
    expect(AppRouter.redirectsFromPicker(owner()), isFalse);
  });

  test('non-owner cannot open companies admin or picker', () {
    expect(AppRouter.redirectsNonOwner(null), isTrue);
    final admin = UserModel.fromMap('a', {
      'role': 'admin',
      'companyIds': ['A'],
    });
    expect(AppRouter.redirectsNonOwner(admin), isTrue);
    expect(AppRouter.redirectsNonOwner(owner()), isFalse);
  });
}
