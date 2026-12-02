import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';

part 'tracking_state.dart';

/// Cubit for the admin/manager tracking screen.
///
/// Follows existing conventions: services own Firebase, the cubit owns
/// subscriptions and emits loading/success/error states, everything is
/// cancelled in [close]. No UI dependencies.
///
/// Cost discipline: the employee directory reuses the bounded
/// [AuthService.watchAllUsers] stream; request states are fetched with
/// one-shot reads on manual refresh only. The single exception is a
/// short-lived watch on ONE document right after this viewer requests
/// it (auto-cancelled on response, expiry, or a 2-minute timeout) —
/// never mass listening.
class TrackingCubit extends Cubit<TrackingState> {
  final TrackingService trackingService;
  final AuthService authService;
  final UserModel currentUser;

  /// How long the post-request single-doc watch lives at most.
  static const watchTimeout = Duration(minutes: 2);

  StreamSubscription<List<UserModel>>? _usersSubscription;
  StreamSubscription<LocationRequest?>? _watchSubscription;
  Timer? _watchTimer;
  Timer? _messageTimer;

  TrackingCubit({
    required this.trackingService,
    required this.authService,
    required this.currentUser,
  }) : super(const TrackingState()) {
    _startUsers();
  }

  /// Watch the user directory (bounded stream, existing pattern).
  void _startUsers() {
    _usersSubscription?.cancel();
    _usersSubscription = authService.watchAllUsers().listen(
      (users) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: TrackingStatus.initial,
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
              status: TrackingStatus.error,
              errorMessage: friendlyErrorMessage(e),
            ),
          );
        }
      },
    );
  }

  /// Client-side viewer gate. Rules enforce authoritatively.
  bool get _canView {
    if (currentUser.isAdmin || currentUser.isManager) return true;
    emit(
      state.copyWith(
        status: TrackingStatus.error,
        errorMessage: 'Only admins and managers can view tracking.',
      ),
    );
    return false;
  }

  /// One-shot refresh of every visible employee's live request.
  /// Manual action only — no polling, no persistent per-user listeners.
  Future<void> refreshRequests() async {
    if (!_canView) return;
    try {
      emit(state.copyWith(status: TrackingStatus.loading, errorMessage: null));
      final next = Map<String, LocationRequest?>.of(state.requests);
      for (final user in state.visibleUsersFor(currentUser)) {
        next[user.uid] = await trackingService.getRequest(user.uid);
      }
      if (!isClosed) {
        emit(state.copyWith(status: TrackingStatus.initial, requests: next));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: TrackingStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Request an employee's location (admin: anyone; manager: own dept).
  Future<void> requestLocation(String uid) async {
    if (!_canView) return;
    final target = _findUser(uid);
    if (target == null) {
      emit(
        state.copyWith(
          status: TrackingStatus.error,
          errorMessage: 'Employee not found.',
        ),
      );
      return;
    }
    try {
      TrackingService.checkStaffAllowed(
        requester: currentUser,
        targetDepartment: target.department,
      );
    } catch (e) {
      emit(
        state.copyWith(
          status: TrackingStatus.error,
          errorMessage: friendlyErrorMessage(e),
        ),
      );
      return;
    }
    try {
      emit(state.copyWith(busyUid: uid, errorMessage: null));
      await trackingService.requestLocation(
        employeeId: uid,
        targetDepartment: target.department,
        requester: currentUser,
      );
      _watchOne(uid);
      await refreshRequests();
      if (!isClosed) {
        emit(
          state.copyWith(
            status: TrackingStatus.success,
            successMessage: 'Location requested. Waiting for response…',
            busyUid: null,
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: TrackingStatus.error,
            errorMessage: friendlyErrorMessage(e),
            busyUid: null,
          ),
        );
      }
    }
  }

  /// Explicitly expire a stale pending request.
  Future<void> expireRequest(String uid) async {
    if (!_canView) return;
    final target = _findUser(uid);
    if (target == null) return;
    try {
      emit(state.copyWith(busyUid: uid, errorMessage: null));
      await trackingService.expireRequest(
        employeeId: uid,
        targetDepartment: target.department,
        requester: currentUser,
      );
      await refreshRequests();
      if (!isClosed) {
        emit(
          state.copyWith(
            status: TrackingStatus.success,
            busyUid: null,
            successMessage: 'Request expired.',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: TrackingStatus.error,
            errorMessage: friendlyErrorMessage(e),
            busyUid: null,
          ),
        );
      }
    }
  }

  UserModel? _findUser(String uid) {
    for (final user in state.users) {
      if (user.uid == uid) return user;
    }
    return null;
  }

  /// Short-lived watch on the single document just requested.
  /// Cancelled on response/expiry, on replaced watch, or on timeout.
  void _watchOne(String uid) {
    _cancelWatch();
    _watchSubscription = trackingService.watchRequest(uid).listen((request) {
      if (isClosed) return;
      final next = Map<String, LocationRequest?>.of(state.requests);
      next[uid] = request;
      emit(state.copyWith(requests: next));
      if (request == null || request.isResponded || request.isExpired) {
        _cancelWatch();
      }
    }, onError: (_) => _cancelWatch());
    _watchTimer = Timer(watchTimeout, _cancelWatch);
  }

  void _cancelWatch() {
    _watchTimer?.cancel();
    _watchTimer = null;
    _watchSubscription?.cancel();
    _watchSubscription = null;
  }

  /// Clear error and success messages
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: TrackingStatus.initial,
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

  /// Cleanup resources. Idempotent: safe to call more than once
  /// (e.g. test teardown plus provider disposal).
  @override
  Future<void> close() async {
    if (isClosed) return;
    _messageTimer?.cancel();
    _messageTimer = null;
    _cancelWatch();

    await _usersSubscription?.cancel();
    _usersSubscription = null;

    return super.close();
  }
}
