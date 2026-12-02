part of 'tasks_cubit.dart';

/// View mode for tasks list
enum TasksView { assignedToMe, createdByMe }

/// State for tasks with list and view mode
class TasksState extends Equatable {
  final bool isLoading;
  final List<TaskModel> tasks;
  final String? errorMessage;
  final TasksView view;

  const TasksState({
    this.isLoading = true,
    this.tasks = const [],
    this.errorMessage,
    this.view = TasksView.assignedToMe,
  });

  /// Copy with for creating modified copies
  TasksState copyWith({
    bool? isLoading,
    List<TaskModel>? tasks,
    String? errorMessage,
    TasksView? view,
  }) {
    return TasksState(
      isLoading: isLoading ?? this.isLoading,
      tasks: tasks ?? this.tasks,
      errorMessage: errorMessage,
      view: view ?? this.view,
    );
  }

  @override
  List<Object?> get props => [isLoading, tasks, errorMessage, view];
}
