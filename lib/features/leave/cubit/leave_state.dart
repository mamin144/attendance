import 'package:equatable/equatable.dart';
import 'package:attendance/features/leave/model/leave_request.dart';

enum LeaveUiStatus { initial, loading, loaded, submitting, submitted, reviewing, reviewed, error }

class LeaveState extends Equatable {
  final LeaveUiStatus status;
  final List<LeaveRequest> items;
  final String? errorMessage;
  final String? successMessage;

  const LeaveState({
    this.status = LeaveUiStatus.initial,
    this.items = const [],
    this.errorMessage,
    this.successMessage,
  });

  LeaveState copyWith({
    LeaveUiStatus? status,
    List<LeaveRequest>? items,
    String? errorMessage,
    String? successMessage,
    bool clearError = false,
    bool clearSuccess = false,
  }) =>
      LeaveState(
        status: status ?? this.status,
        items: items ?? this.items,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        successMessage:
            clearSuccess ? null : (successMessage ?? this.successMessage),
      );

  @override
  List<Object?> get props => [status, items, errorMessage, successMessage];
}