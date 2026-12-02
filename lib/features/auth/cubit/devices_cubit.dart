import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

part 'devices_state.dart';

/// Cubit for admin device management.
///
/// Follows the existing cubit conventions: the service owns Firebase,
/// the cubit owns the subscription and emits loading/success/error
/// states, subscriptions are cancelled in [close]. No UI dependencies.
/// Client-side admin gating only; Firestore rules are the enforcement.
class DevicesCubit extends Cubit<DevicesState> {
  final AuthService authService;
  final UserModel currentUser;

  StreamSubscription<List<UserModel>>? _usersSubscription;
  Timer? _messageTimer;

  DevicesCubit({required this.authService, required this.currentUser})
    : super(const DevicesState()) {
    _startWatchingUsers();
  }

  /// Watch the user directory (admin management view).
  void _startWatchingUsers() {
    _usersSubscription?.cancel();
    _usersSubscription = authService.watchAllUsers().listen(
      (users) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: DevicesStatus.initial,
              users: users,
              errorMessage: null,
            ),
          );
        }
      },
      onError: (e) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: DevicesStatus.error,
              errorMessage: friendlyErrorMessage(e),
            ),
          );
        }
      },
    );
  }

  /// Client-side search over the device directory (item 10). Purely a
  /// state filter — no network reads, no reload.
  void setQuery(String value) => emit(state.copyWith(query: value));

  /// Client-side admin gate. Firestore rules are the real enforcement;
  /// this only produces an early, friendly error in the UI.
  bool get _isAdmin {
    if (!currentUser.isAdmin) {
      emit(
        state.copyWith(
          status: DevicesStatus.error,
          errorMessage: 'Only admins can manage devices.',
        ),
      );
      return false;
    }
    return true;
  }

  /// Explicit admin unbind/reset. Clears the binding so the next valid
  /// login may claim a new first binding. Never called implicitly.
  Future<void> unbindDevice({required String uid}) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: DevicesStatus.loading, errorMessage: null));
      await authService.unbindDevice(uid: uid);
      if (!isClosed) {
        emit(
          state.copyWith(
            status: DevicesStatus.success,
            successMessage: 'Device unbound. Next login may bind anew. ✓',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: DevicesStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Clear error and success messages
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: DevicesStatus.initial,
          errorMessage: null,
          successMessage: null,
        ),
      );
    }
  }

  /// Clear messages after a delay (auto-dismiss)
  void _clearMessagesAfterDelay(Duration delay) {
    _messageTimer?.cancel();
    _messageTimer = Timer(delay, clearMessages);
  }

  /// Refresh the user directory.
  void refreshUsers() {
    _startWatchingUsers();
  }

  /// Cleanup resources. Idempotent: safe to call more than once
  /// (e.g. test teardown plus provider disposal).
  @override
  Future<void> close() async {
    if (isClosed) return;
    _messageTimer?.cancel();
    _messageTimer = null;

    await _usersSubscription?.cancel();
    _usersSubscription = null;

    return super.close();
  }
}
