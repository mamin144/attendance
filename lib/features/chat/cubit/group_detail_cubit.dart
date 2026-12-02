import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/model/message_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';

part 'group_detail_state.dart';

class GroupDetailCubit extends Cubit<GroupDetailState> {
  final ChatService _service;
  final String _channelId;
  final String _currentUserId;
  final String _currentUserName;

  StreamSubscription? _msgSub;
  StreamSubscription? _typingSub;
  ChannelMessageModel? _replyingTo;

  GroupDetailCubit({
    required ChatService service,
    required String channelId,
    required String currentUserId,
    required String currentUserName,
  }) : _service = service,
       _channelId = channelId,
       _currentUserId = currentUserId,
       _currentUserName = currentUserName,
       super(GroupDetailInitial()) {
    _init();
  }

  void _init() {
    emit(GroupDetailLoading());

    _msgSub = _service
        .watchMessages(_channelId)
        .listen(
          (messages) => _emitLoaded(messages),
          onError: (e) => emit(GroupDetailError(friendlyErrorMessage(e))),
        );

    _typingSub = _service.watchTyping(_channelId, _currentUserId).listen((
      typingUsers,
    ) {
      final current = state;
      if (current is GroupDetailLoaded) {
        emit(current.copyWith(typingUsers: typingUsers));
      }
    });
  }

  void _emitLoaded(List<ChannelMessageModel> messages) {
    final current = state;
    final typingUsers = current is GroupDetailLoaded
        ? current.typingUsers
        : <String>[];

    unawaited(_service.markMessagesSeen(_channelId, _currentUserId, messages));

    emit(
      GroupDetailLoaded(
        messages: messages,
        replyingTo: _replyingTo,
        typingUsers: typingUsers,
      ),
    );
  }

  void setReply(ChannelMessageModel? message) {
    _replyingTo = message;
    final current = state;
    if (current is GroupDetailLoaded) {
      emit(current.copyWith(replyingTo: _replyingTo));
    }
  }

  Future<void> sendMessage({
    required UserModel sender,
    required String text,
  }) async {
    try {
      await _service.sendMessage(
        channelId: _channelId,
        sender: sender,
        text: text,
        replyToId: _replyingTo?.id,
        replyToText: _replyingTo?.text,
        replyToSenderName: _replyingTo?.senderName,
      );
      setReply(null);
      await _service.setTyping(
        channelId: _channelId,
        userId: _currentUserId,
        userName: _currentUserName,
        isTyping: false,
      );
    } catch (e) {
      emit(GroupDetailError(friendlyErrorMessage(e)));
    }
  }

  Future<void> editMessage(String messageId, String newText) async {
    try {
      await _service.editMessage(
        channelId: _channelId,
        messageId: messageId,
        newText: newText,
      );
    } catch (e) {
      emit(GroupDetailError(friendlyErrorMessage(e)));
    }
  }

  Future<void> deleteMessage(String messageId) async {
    try {
      await _service.deleteMessage(_channelId, messageId);
    } catch (e) {
      emit(GroupDetailError(friendlyErrorMessage(e)));
    }
  }

  Future<void> toggleReaction({
    required String messageId,
    required String emoji,
  }) async {
    try {
      await _service.toggleReaction(
        channelId: _channelId,
        messageId: messageId,
        emoji: emoji,
        userId: _currentUserId,
      );
    } catch (e) {
      emit(GroupDetailError(friendlyErrorMessage(e)));
    }
  }

  Future<void> onTyping(bool isTyping) async {
    await _service.setTyping(
      channelId: _channelId,
      userId: _currentUserId,
      userName: _currentUserName,
      isTyping: isTyping,
    );
  }

  @override
  Future<void> close() {
    _service.setTyping(
      channelId: _channelId,
      userId: _currentUserId,
      userName: _currentUserName,
      isTyping: false,
    );
    _msgSub?.cancel();
    _typingSub?.cancel();
    return super.close();
  }
}
