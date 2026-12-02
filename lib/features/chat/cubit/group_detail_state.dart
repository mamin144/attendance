part of 'group_detail_cubit.dart';

abstract class GroupDetailState extends Equatable {
  @override
  List<Object?> get props => [];
}

class GroupDetailInitial extends GroupDetailState {}

class GroupDetailLoading extends GroupDetailState {}

class GroupDetailLoaded extends GroupDetailState {
  final List<ChannelMessageModel> messages;
  final ChannelMessageModel? replyingTo;
  final List<String> typingUsers;

  GroupDetailLoaded({
    required this.messages,
    this.replyingTo,
    this.typingUsers = const [],
  });

  GroupDetailLoaded copyWith({
    List<ChannelMessageModel>? messages,
    ChannelMessageModel? replyingTo,
    List<String>? typingUsers,
    bool clearReply = false,
  }) => GroupDetailLoaded(
    messages: messages ?? this.messages,
    replyingTo: clearReply ? null : (replyingTo ?? this.replyingTo),
    typingUsers: typingUsers ?? this.typingUsers,
  );

  @override
  List<Object?> get props => [messages, replyingTo, typingUsers];
}

class GroupDetailError extends GroupDetailState {
  final String message;

  GroupDetailError(this.message);

  @override
  List<Object?> get props => [message];
}
