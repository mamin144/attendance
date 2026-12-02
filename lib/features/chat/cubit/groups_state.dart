part of 'groups_cubit.dart';

abstract class GroupsState extends Equatable {
  @override
  List<Object?> get props => [];
}

class GroupsInitial extends GroupsState {}

class GroupsLoading extends GroupsState {}

class GroupsLoaded extends GroupsState {
  final List<ChannelModel> channels;

  GroupsLoaded(this.channels);

  @override
  List<Object?> get props => [channels];
}

class GroupsError extends GroupsState {
  final String message;

  GroupsError(this.message);

  @override
  List<Object?> get props => [message];
}
