import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';

part 'groups_state.dart';

class GroupsCubit extends Cubit<GroupsState> {
  final ChatService _service;
  final String _userId;
  StreamSubscription? _sub;

  GroupsCubit({required ChatService service, required String userId})
    : _service = service,
      _userId = userId,
      super(GroupsInitial()) {
    _init();
  }

  void _init() {
    emit(GroupsLoading());
    _sub = _service
        .watchUserChannels(_userId)
        .listen(
          (channels) => emit(GroupsLoaded(channels)),
          onError: (e) => emit(GroupsError(friendlyErrorMessage(e))),
        );
  }

  /// Create a new channel. The stream will automatically push
  /// the new channel to the drawer / groups list.
  Future<void> createChannel({
    required String name,
    required String description,
  }) async {
    try {
      await _service.createChannel(
        name: name,
        description: description,
        creatorId: _userId,
      );
      // No need to emit — the Firestore stream handles the update.
    } catch (e) {
      emit(GroupsError(friendlyErrorMessage(e)));
    }
  }

  @override
  Future<void> close() {
    _sub?.cancel();
    return super.close();
  }
}
