import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/company/company_repository.dart';
import '../../core/company/company_scope.dart';
import '../../core/routes/route_name.dart';
import '../attendance/offline/offline_bootstrap.dart';
import '../auth/model/user_model.dart';

/// Owner enters [company]: sets the scope, then replaces the whole stack
/// so every screen (and its cubits) is rebuilt for the new company.
void enterCompany(
  BuildContext context, {
  required UserModel user,
  required CompanyInfo company,
  String route = RouteName.appShell,
}) {
  CompanyScope.set(id: company.id, name: company.name);
  // Remembered on this device so the owner skips the picker next time.
  unawaited(
    OfflineBootstrapService().rememberCompany(
      uid: user.uid,
      id: company.id,
      name: company.name,
    ),
  );
  final Object args = route == RouteName.adminUsers
      ? AdminUsersArgs(user: user)
      : AppShellArgs(user: user);
  Navigator.of(
    context,
  ).pushNamedAndRemoveUntil(route, (_) => false, arguments: args);
}
