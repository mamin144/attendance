import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

part 'login_state.dart';

/// Cubit for handling login logic
///
/// Responsibilities:
/// - Emit login states (Initial, Loading, Success, Error)
/// - Delegate authentication to AuthService
/// - Handle errors gracefully
class LoginCubit extends Cubit<LoginState> {
  final AuthService authService;

  /// Decides the company after a successful sign-in (and sets the scope).
  /// Required on purpose: there is no "skip" default that would let a
  /// user in without a company.
  final Future<CompanyResolution> Function(UserModel user) resolveCompany;

  LoginCubit({required this.authService, required this.resolveCompany})
    : super(const LoginInitial());

  /// Attempt to login with email and password.
  ///
  /// [rememberMe] is forwarded to [AuthService.signIn], which applies the
  /// Firebase session policy before authenticating.
  Future<void> login({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    emit(const LoginLoading());
    try {
      final user = await authService.signIn(
        email: email.trim(),
        password: password,
        rememberMe: rememberMe,
      );
      final company = await resolveCompany(user);
      // The login screen may have closed meanwhile (navigation, rebuild).
      if (isClosed) return;
      switch (company) {
        case CompanyReady():
          emit(LoginSuccess(user));
        case CompanyNeedsPicker():
          emit(LoginNeedsCompany(user));
        case CompanyUnlinked():
          try {
            await authService.signOut();
          } catch (_) {}
          if (isClosed) return;
          emit(const LoginError(CompanySessionResolver.unlinkedMessage));
      }
    } catch (e) {
      if (isClosed) return;
      emit(LoginError(friendlyErrorMessage(e)));
    }
  }
}
