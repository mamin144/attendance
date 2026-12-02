part of 'add_members_cubit.dart';

abstract class AddMembersState extends Equatable {
  const AddMembersState();

  @override
  List<Object?> get props => [];
}

class AddMembersInitial extends AddMembersState {
  const AddMembersInitial();
}

class AddMembersLoading extends AddMembersState {
  const AddMembersLoading();
}

class AddMembersLoaded extends AddMembersState {
  final List<UserModel> suggested;
  final List<UserModel> others;
  final Set<String> selectedIds;
  final int currentMemberCount;

  const AddMembersLoaded({
    required this.suggested,
    required this.others,
    required this.selectedIds,
    required this.currentMemberCount,
  });

  List<UserModel> get allAvailable => [...suggested, ...others];

  @override
  List<Object?> get props => [
    suggested,
    others,
    selectedIds,
    currentMemberCount,
  ];
}

class AddMembersAdding extends AddMembersState {
  const AddMembersAdding();
}

class AddMembersSuccess extends AddMembersState {
  final int count;

  const AddMembersSuccess(this.count);

  @override
  List<Object?> get props => [count];
}

class AddMembersError extends AddMembersState {
  final String message;

  const AddMembersError(this.message);

  @override
  List<Object?> get props => [message];
}
