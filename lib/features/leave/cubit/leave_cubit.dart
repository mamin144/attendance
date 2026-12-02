import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/leave/model/leave_request.dart';
import 'package:attendance/features/leave/service/leave_service.dart';
import 'package:attendance/features/leave/cubit/leave_state.dart';

class LeaveCubit extends Cubit<LeaveState> {
  final LeaveService _service;
  final UserModel user;

  LeaveCubit({LeaveService? service, required this.user})
      : _service = service ?? LeaveService(),
        super(const LeaveState());

  bool get canReview => user.isAdmin || user.isManager;

  Future<void> load() async {
    emit(state.copyWith(status: LeaveUiStatus.loading, clearError: true));
    try {
      final stream = canReview
          ? _service.watchAll()
          : _service.watchForUser(user.uid);
      await for (final items in stream.take(1)) {
        emit(state.copyWith(status: LeaveUiStatus.loaded, items: items));
      }
    } catch (e) {
      emit(state.copyWith(status: LeaveUiStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> submit({
    required String type,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    String? attachmentUrl,
  }) async {
    emit(state.copyWith(status: LeaveUiStatus.submitting, clearError: true, clearSuccess: true));
    try {
      final r = await _service.submit(
        user: user,
        type: type,
        startDate: startDate,
        endDate: endDate,
        reason: reason,
        attachmentUrl: attachmentUrl,
      );
      emit(state.copyWith(
        status: LeaveUiStatus.submitted,
        items: [r, ...state.items],
        successMessage: 'Leave requested',
      ));
    } catch (e) {
      emit(state.copyWith(status: LeaveUiStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> approve(String id, {String? note}) async {
    emit(state.copyWith(status: LeaveUiStatus.reviewing, clearError: true));
    try {
      await _service.review(id: id, reviewerUid: user.uid, status: LeaveStatus.approved, note: note);
      final updated = state.items
          .map((r) => r.id == id ? r.copyWith(status: LeaveStatus.approved, reviewedBy: user.uid, reviewedAt: DateTime.now(), reviewNote: note) : r)
          .toList();
      emit(state.copyWith(status: LeaveUiStatus.reviewed, items: updated, successMessage: 'Approved'));
    } catch (e) {
      emit(state.copyWith(status: LeaveUiStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> reject(String id, {String? note}) async {
    emit(state.copyWith(status: LeaveUiStatus.reviewing, clearError: true));
    try {
      await _service.review(id: id, reviewerUid: user.uid, status: LeaveStatus.rejected, note: note);
      final updated = state.items
          .map((r) => r.id == id ? r.copyWith(status: LeaveStatus.rejected, reviewedBy: user.uid, reviewedAt: DateTime.now(), reviewNote: note) : r)
          .toList();
      emit(state.copyWith(status: LeaveUiStatus.reviewed, items: updated, successMessage: 'Rejected'));
    } catch (e) {
      emit(state.copyWith(status: LeaveUiStatus.error, errorMessage: e.toString()));
    }
  }
}