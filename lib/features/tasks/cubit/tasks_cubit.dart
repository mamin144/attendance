import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/tasks/model/task_model.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';

part 'tasks_state.dart';

/// Cubit for managing tasks state
///
/// Responsibilities:
/// - Stream tasks (assigned to or created by user)
/// - Switch between views
/// - Create tasks
/// - Update task status
/// - Handle errors
class TasksCubit extends Cubit<TasksState> {
  final TasksService tasksService;
  final UserModel user;
  StreamSubscription<List<TaskModel>>? _subscription;

  TasksCubit({required this.tasksService, required this.user})
    : super(const TasksState()) {
    _subscribe();
  }

  /// Start watching tasks based on current view
  void _subscribe() {
    _subscription?.cancel();
    emit(state.copyWith(isLoading: true, errorMessage: null));

    final stream = state.view == TasksView.assignedToMe
        ? tasksService.watchTasksAssignedTo(user.uid)
        : tasksService.watchTasksCreatedBy(user.uid);

    _subscription = stream.listen(
      (tasks) => emit(state.copyWith(isLoading: false, tasks: tasks)),
      onError: (e) => emit(
        state.copyWith(isLoading: false, errorMessage: friendlyErrorMessage(e)),
      ),
    );
  }

  /// Switch between tasks views
  void switchView(TasksView view) {
    if (view == state.view) return;
    emit(state.copyWith(view: view));
    _subscribe();
  }

  /// Create a new task
  Future<void> createTask({
    required UserModel assignedTo,
    required String title,
    required String description,
    DateTime? dueAt,
  }) async {
    try {
      await tasksService.createTask(
        createdBy: user,
        assignedTo: assignedTo,
        title: title,
        description: description,
        dueAt: dueAt,
      );
      clearError();
    } catch (e) {
      emit(state.copyWith(errorMessage: friendlyErrorMessage(e)));
    }
  }

  /// Update task status
  Future<void> updateStatus({
    required TaskModel task,
    required String status,
  }) async {
    try {
      await tasksService.updateStatus(taskId: task.id, status: status);
      clearError();
    } catch (e) {
      emit(state.copyWith(errorMessage: friendlyErrorMessage(e)));
    }
  }

  /// Clear error message
  void clearError() => emit(state.copyWith(errorMessage: null));

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
