import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/shell/view/widgets/drawer_widgets.dart';

final drawerKey = GlobalKey<ScaffoldState>();

Widget host(Widget child, List<String> opened) => MaterialApp(
  home: Scaffold(
    key: drawerKey,
    drawer: Drawer(child: ListView(children: [child])),
    body: const SizedBox(),
  ),
  onGenerateRoute: (s) {
    opened.add(s.name!);
    return MaterialPageRoute(builder: (_) => Text('ROUTE ${s.name}'));
  },
);

UserModel member(String role, List<String> ids) =>
    UserModel.fromMap('u1', {'role': role, 'companyIds': ids});

void main() {
  testWidgets('owner sees switch and companies', (tester) async {
    await tester.pumpWidget(
      host(CompanyDrawerSection(user: member('owner', const [])), []),
    );
    drawerKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('تبديل الشركة'), findsOneWidget);
    expect(find.text('الشركات'), findsOneWidget);
  });

  testWidgets('multi-company member sees switch only', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(
      host(CompanyDrawerSection(user: member('employee', ['A', 'B'])), opened),
    );
    drawerKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('تبديل الشركة'), findsOneWidget);
    expect(find.text('الشركات'), findsNothing);
    await tester.tap(find.text('تبديل الشركة'));
    await tester.pumpAndSettle();
    expect(opened, [RouteName.companyPicker]);
  });

  testWidgets('single-company admin sees nothing', (tester) async {
    await tester.pumpWidget(
      host(CompanyDrawerSection(user: member('admin', ['A'])), []),
    );
    drawerKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('تبديل الشركة'), findsNothing);
    expect(find.text('الشركات'), findsNothing);
  });

  testWidgets('offline hides the section', (tester) async {
    await tester.pumpWidget(
      host(
        CompanyDrawerSection(
          user: member('owner', const []),
          offlineMode: true,
        ),
        [],
      ),
    );
    drawerKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('تبديل الشركة'), findsNothing);
  });

  test('canSwitchCompany', () {
    expect(member('owner', const []).canSwitchCompany, isTrue);
    expect(member('admin', ['A', 'B']).canSwitchCompany, isTrue);
    expect(member('admin', ['A']).canSwitchCompany, isFalse);
  });
}
