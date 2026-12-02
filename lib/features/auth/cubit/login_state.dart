part of 'login_cubit.dart';

/// Base state for Login
sealed class LoginState extends Equatable {
  const LoginState();

  /// True while a sign-in attempt is in flight. Lets the view disable
  /// interactive controls (e.g. the "remember me" switch) instead of
  /// letting them change mid-request.
  bool get isLoginInProgress => this is LoginLoading;
}

/// Initial login state
class LoginInitial extends LoginState {
  const LoginInitial();

  @override
  List<Object?> get props => [];
}

/// Loading state while attempting login
class LoginLoading extends LoginState {
  const LoginLoading();

  @override
  List<Object?> get props => [];
}

/// Success state with logged-in user
class LoginSuccess extends LoginState {
  final UserModel user;

  const LoginSuccess(this.user);

  @override
  List<Object?> get props => [user];
}

/// Error state with error message
class LoginError extends LoginState {
  final String message;

  const LoginError(this.message);

  @override
  List<Object?> get props => [message];
}

/// Signed in as the owner: pick a company before entering the shell.
class LoginNeedsCompany extends LoginState {
  final UserModel user;

  const LoginNeedsCompany(this.user);

  @override
  List<Object?> get props => [user];
}
