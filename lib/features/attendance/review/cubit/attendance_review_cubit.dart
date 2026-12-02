import 'dart:async' show unawaited;

import 'package:bloc/bloc.dart';
import 'package:attendance/features/attendance/offline/attendance_review_request.dart';
import 'package:attendance/features/attendance/offline/attendance_review_store.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'attendance_review_state.dart';

/// Admin-side controller for the attendance review queue.
///
/// Responsibilities: load the pending queue, track the selection, and
/// record one verdict per request. Recording a verdict is the STORE's
/// transaction: an approval applies the request's frozen evidence to the
/// official daily record and the decision together (P7-Review.1), a
/// rejection writes the decision only. The Firestore Rules are the real
/// enforcement — neither write commits without the other — and this
/// class mirrors their contract (admin-only, decision-once, evidence
/// immutable, accepted attendance never overwritten).
class AttendanceReviewCubit extends Cubit<AttendanceReviewState> {
  AttendanceReviewCubit({
    required AttendanceReviewStore store,
    required UserModel currentUser,
  }) : _store = store,
       _currentUser = currentUser,
       super(const AttendanceReviewState());

  final AttendanceReviewStore _store;
  final UserModel _currentUser;

  /// Loads the pending queue, newest event first.
  Future<void> load() async {
    if (!_currentUser.isAdmin) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'Only admins can review attendance.',
        ),
      );
      return;
    }
    emit(state.copyWith(isLoading: true, clearError: true, clearSuccess: true));
    try {
      final pending = await _store.listPending();
      emit(state.copyWith(isLoading: false, pending: pending));
    } catch (_) {
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'Could not load the review queue. Pull to retry.',
        ),
      );
    }
  }

  /// Expands (or collapses) one request's evidence panel.
  void select(String? eventId) {
    if (eventId == null) {
      emit(state.copyWith(clearSelection: true));
      return;
    }
    if (state.selectedEventId == eventId) {
      emit(state.copyWith(clearSelection: true));
      return;
    }
    emit(state.copyWith(selectedEventId: eventId, clearError: true));
  }

  /// Records one verdict. [approved] selects the terminal status; [note]
  /// is bounded server-side, so an over-long note is rejected locally
  /// instead of failing at the endpoint.
  Future<void> decide({required bool approved, String note = ''}) async {
    final request = state.selected;
    if (request == null) {
      emit(state.copyWith(errorMessage: 'Select a request first.'));
      return;
    }
    if (state.isDeciding) return;
    if (!_currentUser.isAdmin) {
      emit(
        state.copyWith(
          errorMessage: 'Only admins can decide on attendance.',
        ),
      );
      return;
    }
    if (note.trim().length >
        AttendanceReviewCollection.maxDecisionNoteLength) {
      emit(
        state.copyWith(
          errorMessage:
              'The note must be at most '
              '${AttendanceReviewCollection.maxDecisionNoteLength} '
              'characters.',
        ),
      );
      return;
    }
    emit(state.copyWith(isDeciding: true, clearError: true, clearSuccess: true));

    try {
      final outcome = await _store.decide(
        eventId: request.eventId,
        status: approved
            ? AttendanceReviewStatus.approved
            : AttendanceReviewStatus.rejected,
        adminUid: _currentUser.uid,
        adminName: _currentUser.name,
        note: note,
      );

      if (outcome == ReviewDecisionOutcome.decided) {
        final decision = AttendanceReviewDecision(
          eventId: request.eventId,
          status: approved
              ? AttendanceReviewStatus.approved
              : AttendanceReviewStatus.rejected,
          decidedBy: _currentUser.uid,
          decidedByName: _currentUser.name,
          decidedAt: DateTime.now(),
          decisionNote: note.trim(),
        );
        emit(
          state.copyWith(
            isDeciding: false,
            pending: _without(request.eventId),
            clearSelection: true,
            decidedThisSession: Map.unmodifiable({
              ...state.decidedThisSession,
              request.eventId: decision,
            }),
            successMessage: approved
                ? 'Approved ${request.ownerName} — '
                      '${request.kind == 'in' ? 'check-in' : 'check-out'} '
                      'on ${request.deviceEventTime.toLocal()}'
                : 'Rejected ${request.ownerName} — '
                      '${request.kind == 'in' ? 'check-in' : 'check-out'} '
                      'on ${request.deviceEventTime.toLocal()}',
          ),
        );
        return;
      }

      if (outcome == ReviewDecisionOutcome.alreadyDecided) {
        emit(
          state.copyWith(
            isDeciding: false,
            pending: _without(request.eventId),
            clearSelection: true,
            errorMessage: 'Already decided by another admin.',
          ),
        );
        // Pull the fresh copy so the queue reflects the real state.
        unawaited(load());
        return;
      }

      // Approval blocked WITHOUT any write: the request stays pending so
      // the admin can explicitly reject it with a note. The selection is
      // kept on purpose — rejecting the same request is the likely next
      // step.
      if (outcome == ReviewDecisionOutcome.conflictExistingRecord ||
          outcome == ReviewDecisionOutcome.conflictNoCheckIn) {
        emit(
          state.copyWith(
            isDeciding: false,
            errorMessage: outcome == ReviewDecisionOutcome.conflictNoCheckIn
                ? 'Approval blocked: no accepted check-in exists for this '
                    'day, so the check-out cannot be applied. Nothing was '
                    'changed; reject this request with a note instead.'
                : request.kind == 'in'
                    ? 'Approval blocked: the official record for this day '
                        'already exists and is never overwritten. Nothing '
                        'was changed; reject this request with a note '
                        'instead.'
                    : 'Approval blocked: this record already has an accepted '
                        'check-out, which is never overwritten. Nothing was '
                        'changed; reject this request with a note instead.',
          ),
        );
        return;
      }

      emit(
        state.copyWith(
          isDeciding: false,
          pending: _without(request.eventId),
          clearSelection: true,
          errorMessage: 'This request no longer exists.',
        ),
      );
      unawaited(load());
    } catch (_) {
      emit(
        state.copyWith(
          isDeciding: false,
          errorMessage: 'Could not record the decision. Nothing was saved.',
        ),
      );
    }
  }

  List<AttendanceReviewRequest> _without(String eventId) {
    return List.unmodifiable([
      for (final request in state.pending)
        if (request.eventId != eventId) request,
    ]);
  }

  void clearMessages() {
    emit(state.copyWith(clearError: true, clearSuccess: true));
  }
}
