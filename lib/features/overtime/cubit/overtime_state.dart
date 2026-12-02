import 'package:equatable/equatable.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';

enum OvertimeUiStatus { initial, loading, loaded, submitting, submitted, reviewing, reviewed, error }

class OvertimeState extends Equatable {
  final OvertimeUiStatus status;
  final List<OvertimeSession> items;
  final String? errorMessage;
  final String? successMessage;

  const OvertimeState({
    this.status = OvertimeUiStatus.initial,
    this.items = const [],
    this.errorMessage,
    this.successMessage,
  });

  OvertimeState copyWith({
    OvertimeUiStatus? status,
    List<OvertimeSession>? items,
    String? errorMessage,
    String? successMessage,
    bool clearError = false,
    bool clearSuccess = false,
  }) =>
      OvertimeState(
        status: status ?? this.status,
        items: items ?? this.items,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        successMessage:
            clearSuccess ? null : (successMessage ?? this.successMessage),
      );

  @override
  List<Object?> get props => [status, items, errorMessage, successMessage];
}