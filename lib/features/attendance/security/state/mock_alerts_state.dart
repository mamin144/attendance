import 'package:equatable/equatable.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';

/// UI state for the admin mock-location alerts screen.
///
/// Holds decoded models only (same discipline as the review state), so
/// every transition stays Equatable and diffable in tests.
class MockAlertsState extends Equatable {
  final bool isLoading;

  /// Alerts, newest first (server `reportedAt` ordering).
  final List<MockAlertModel> alerts;

  final String? errorMessage;

  const MockAlertsState({
    this.isLoading = false,
    this.alerts = const [],
    this.errorMessage,
  });

  bool get isEmpty => !isLoading && alerts.isEmpty && errorMessage == null;

  MockAlertsState copyWith({
    bool? isLoading,
    List<MockAlertModel>? alerts,
    String? errorMessage,
    bool clearError = false,
  }) {
    return MockAlertsState(
      isLoading: isLoading ?? this.isLoading,
      alerts: alerts ?? this.alerts,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [isLoading, alerts, errorMessage];
}
