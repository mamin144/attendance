import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_repository.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/features/auth/cubit/login_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

class _SignIn extends AuthService {
  @override
  Future<UserModel> signIn({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async => UserModel(
    uid: 'u1',
    name: 'U',
    email: email,
    phoneNumber: '',
    title: '',
    department: '',
    role: 'employee',
    companyIds: const ['A'],
    createdAt: Timestamp.fromMillisecondsSinceEpoch(0),
  );
}

void main() {
  test('closing the login screen during the company check never throws',
      () async {
    final gate = Completer<CompanyResolution>();
    final cubit = LoginCubit(
      authService: _SignIn(),
      resolveCompany: (_) => gate.future,
    );
    final login = cubit.login(email: 'u@x.com', password: 'secret123');
    await Future<void>.delayed(Duration.zero);
    await cubit.close();
    gate.complete(const CompanyReady(CompanyInfo(id: 'A', name: 'A')));
    await expectLater(login, completes);
  });
}
