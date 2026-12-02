import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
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

  LoginCubit({required this.authService}) : super(const LoginInitial());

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
      emit(LoginSuccess(user));
    } catch (e) {
      emit(LoginError(friendlyErrorMessage(e)));
    }
  }
}
