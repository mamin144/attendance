import 'package:equatable/equatable.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';

/// UI state for the admin review queue.
///
/// Deliberately holds no raw Firestore objects: every field is either a
/// decoded model or a plain flag, so the state stays Equatable and every
/// transition is diffable in tests.
class AttendanceReviewState extends Equatable {
  final bool isLoading;
  final bool isDeciding;

  /// Pending requests, newest event first.
  final List<AttendanceReviewRequest> pending;

  /// Event id currently expanded in the detail panel.
  final String? selectedEventId;

  final String? errorMessage;
  final String? successMessage;

  /// Verdicts already recorded during this session, so a decision never
  /// silently disappears from the screen before the reload lands.
  final Map<String, AttendanceReviewDecision> decidedThisSession;

  const AttendanceReviewState({
    this.isLoading = false,
    this.isDeciding = false,
    this.pending = const [],
    this.selectedEventId,
    this.errorMessage,
    this.successMessage,
    this.decidedThisSession = const {},
  });

  bool get hasLoaded => pending.isNotEmpty || decidedThisSession.isNotEmpty;

  AttendanceReviewRequest? get selected {
    final id = selectedEventId;
    if (id == null) return null;
    for (final request in pending) {
      if (request.eventId == id) return request;
    }
    return null;
  }

  AttendanceReviewState copyWith({
    bool? isLoading,
    bool? isDeciding,
    List<AttendanceReviewRequest>? pending,
    String? selectedEventId,
    bool clearSelection = false,
    String? errorMessage,
    bool clearError = false,
    String? successMessage,
    bool clearSuccess = false,
    Map<String, AttendanceReviewDecision>? decidedThisSession,
  }) {
    return AttendanceReviewState(
      isLoading: isLoading ?? this.isLoading,
      isDeciding: isDeciding ?? this.isDeciding,
      pending: pending ?? this.pending,
      selectedEventId: clearSelection
          ? null
          : (selectedEventId ?? this.selectedEventId),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearSuccess ? null : (successMessage ?? this.successMessage),
      decidedThisSession: decidedThisSession ?? this.decidedThisSession,
    );
  }

  @override
  List<Object?> get props => [
    isLoading,
    isDeciding,
    pending,
    selectedEventId,
    errorMessage,
    successMessage,
    decidedThisSession,
  ];
}
