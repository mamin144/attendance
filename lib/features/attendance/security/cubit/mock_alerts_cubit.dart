import 'package:bloc/bloc.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/attendance/security/service/mock_alert_service.dart';

import '../state/mock_alerts_state.dart';

/// Admin-side controller for the mock-location alerts screen.
///
/// One concern: load the recent alert list, newest first. There is no
/// decision to record and nothing to mutate — alerts are immutable audit
/// evidence (rules allow create-only for the employee, read-only for the
/// admin, nothing else). Pull-to-refresh is the only re-fetch trigger.
class MockAlertsCubit extends Cubit<MockAlertsState> {
  MockAlertsCubit({
    required MockAlertService service,
    required UserModel currentUser,
  }) : _service = service,
       _currentUser = currentUser,
       super(const MockAlertsState());

  final MockAlertService _service;
  final UserModel _currentUser;

  /// Loads recent alerts, newest first.
  Future<void> load() async {
    if (!_currentUser.isAdmin) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'Only admins can view mock-location alerts.',
        ),
      );
      return;
    }
    emit(state.copyWith(isLoading: true, clearError: true));
    try {
      final alerts = await _service.fetchRecent();
      emit(state.copyWith(isLoading: false, alerts: alerts));
    } catch (_) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'Could not load the alerts. Pull to retry.',
        ),
      );
    }
  }

  void clearError() => emit(state.copyWith(clearError: true));
}
