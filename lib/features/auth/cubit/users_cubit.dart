import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

part 'users_state.dart';

/// Cubit for admin user management.
///
/// Follows the existing cubit conventions: the service owns Firebase,
/// the cubit owns the subscription and emits loading/success/error
/// states, subscriptions are cancelled in [close]. Client-side admin
/// gating only; Firestore rules are the enforcement.
class UsersCubit extends Cubit<UsersState> {
  final AuthService authService;
  final UserModel currentUser;

  StreamSubscription<List<UserModel>>? _usersSubscription;
  Timer? _messageTimer;

  UsersCubit({required this.authService, required this.currentUser})
    : super(const UsersState()) {
    _startWatchingUsers();
  }

  /// Watch the user directory (admin management view, bounded stream).
  ///
  /// Fresh directory data never wipes an already-shown message: an error
  /// set by a just-rejected action must survive background stream events
  /// (only explicit actions and [clearMessages] change feedback).
  void _startWatchingUsers() {
    _usersSubscription?.cancel();
    _usersSubscription = authService.watchAllUsers().listen(
      (users) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: UsersStatus.initial,
              users: users,
              errorMessage: state.errorMessage,
              successMessage: state.successMessage,
            ),
          );
        }
      },
      onError: (e) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: UsersStatus.error,
              errorMessage: friendlyErrorMessage(e),
            ),
          );
        }
      },
    );
  }

  /// Client-side admin gate. Firestore rules are the real enforcement;
  /// this only produces an early, friendly error in the UI.
  bool get _isAdmin {
    if (!currentUser.isAdmin) {
      emit(
        state.copyWith(
          status: UsersStatus.error,
          errorMessage: 'Only admins can manage users.',
        ),
      );
      return false;
    }
    return true;
  }

  /// Manual refresh (pull-to-refresh reuses the live stream: re-subscribe).
  Future<void> refreshUsers() async {
    if (!_isAdmin) return;
    emit(state.copyWith(status: UsersStatus.loading));
    _startWatchingUsers();
  }

  /// Provision a complete user (Auth + profile + invitation email).
  Future<void> createUser({
    required String name,
    required String email,
    required String phoneNumber,
    String? employeeId,
    required String title,
    required String department,
    required String role,
    List<String> assignedSiteIds = const [],
  }) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: UsersStatus.loading));
      final created = await authService.provisionManagedUser(
        name: name,
        email: email,
        phoneNumber: phoneNumber,
        employeeId: employeeId,
        title: title,
        department: department,
        role: role,
        assignedSiteIds: assignedSiteIds,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.initial,
            errorMessage: null,
            successMessage:
                'User created. An invitation email was sent to ${created.email}.',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 3));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Update approved profile fields (email/createdAt immutable by design).
  Future<void> updateUser({
    required String uid,
    String? name,
    String? phoneNumber,
    String? title,
    String? department,
    String? role,
    String? status,
    String? employeeId,
    bool clearEmployeeId = false,
    List<String>? assignedSiteIds,
  }) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: UsersStatus.loading));
      await authService.updateManagedUser(
        uid: uid,
        name: name,
        phoneNumber: phoneNumber,
        title: title,
        department: department,
        role: role,
        status: status,
        employeeId: employeeId,
        clearEmployeeId: clearEmployeeId,
        assignedSiteIds: assignedSiteIds,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.initial,
            errorMessage: null,
            successMessage: 'User updated.',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Activate/deactivate account (login gate reads status).
  Future<void> setUserStatus({
    required String uid,
    required bool active,
  }) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: UsersStatus.loading));
      await authService.updateManagedUser(
        uid: uid,
        status: active ? UserModel.statusActive : UserModel.statusInactive,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.initial,
            errorMessage: null,
            successMessage: active ? 'User activated.' : 'User deactivated.',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: UsersStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  void setQuery(String value) =>
      emit(state.copyWith(status: UsersStatus.initial, query: value));

  void setDepartmentFilter(String value) => emit(
    state.copyWith(status: UsersStatus.initial, departmentFilter: value),
  );

  void setRoleFilter(String value) =>
      emit(state.copyWith(status: UsersStatus.initial, roleFilter: value));

  void setStatusFilter(String value) =>
      emit(state.copyWith(status: UsersStatus.initial, statusFilter: value));

  /// Clear error and success messages
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: UsersStatus.initial,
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

  @override
  Future<void> close() {
    _messageTimer?.cancel();
    _usersSubscription?.cancel();
    return super.close();
  }
}
