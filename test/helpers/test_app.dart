import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_repository.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/core/theme/app_theme.dart';

/// Pumps [child] inside the real theme with ScreenUtil initialized, so
/// components using .w/.h/.sp/.r and theme extensions resolve in tests.
/// Use for every widget test of a redesigned surface.
Future<void> pumpThemedApp(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

/// Company resolution that always succeeds (company "A"), for tests that
/// exercise the login form rather than the company rules.
Future<CompanyResolution> readyCompany(UserModel _) async {
  CompanyScope.set(id: 'A', name: 'Company A');
  return const CompanyReady(CompanyInfo(id: 'A', name: 'Company A'));
}
