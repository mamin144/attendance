import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';

part 'add_members_state.dart';

class AddMembersCubit extends Cubit<AddMembersState> {
  final ChatService _chatService;
  final TasksService _tasksService;
  final String _channelId;
  final UserModel requester; // public so the sheet can read department

  StreamSubscription? _usersSub;
  StreamSubscription? _channelSub;

  List<String> _currentMemberIds = [];
  List<UserModel> _allUsers = [];
  String _query = '';
  final Set<String> _selectedIds = {};

  AddMembersCubit({
    required ChatService chatService,
    required TasksService tasksService,
    required String channelId,
    required this.requester,
  }) : _chatService = chatService,
       _tasksService = tasksService,
       _channelId = channelId,
       super(AddMembersInitial()) {
    _init();
  }

  void _init() {
    emit(AddMembersLoading());

    // Watch LIVE channel so memberIds are never stale —
    // this is the core fix for "can't add anyone".
    _channelSub = _chatService.watchChannel(_channelId).listen((ch) {
      _currentMemberIds = ch?.memberIds ?? [];
      _rebuildList();
    });

    // Watch all users (no department filter — BUG FIX 1)
    _usersSub = _tasksService.watchAssignableUsers(requester: requester).listen(
      (users) {
        _allUsers = users;
        _rebuildList();
      },
      onError: (e) => emit(AddMembersError(friendlyErrorMessage(e))),
    );
  }

  // ─── Public actions ──────────────────────────────────────────

  void search(String query) {
    _query = query;
    _rebuildList();
  }

  void toggleUser(String uid) {
    if (_selectedIds.contains(uid)) {
      _selectedIds.remove(uid);
    } else {
      _selectedIds.add(uid);
    }
    _rebuildList();
  }

  Future<void> addSelected() async {
    if (_selectedIds.isEmpty) return;
    emit(AddMembersAdding());
    try {
      await _chatService.addMembers(_channelId, _selectedIds.toList());
      emit(AddMembersSuccess(_selectedIds.length));
    } catch (e) {
      emit(AddMembersError(friendlyErrorMessage(e)));
    }
  }

  // ─── Internal ────────────────────────────────────────────────

  void _rebuildList() {
    final q = _query.trim().toLowerCase();

    // Remove already-members and self
    final available = _allUsers
        .where(
          (u) => !_currentMemberIds.contains(u.uid) && u.uid != requester.uid,
        )
        .where((u) {
          if (q.isEmpty) return true;
          return u.name.toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q) ||
              u.department.toLowerCase().contains(q) ||
              u.title.toLowerCase().contains(q);
        })
        .toList();

    // Split into suggested (same dept) vs others for UI sections
    final suggested = available
        .where((u) => u.department == requester.department)
        .toList();
    final others = available
        .where((u) => u.department != requester.department)
        .toList();

    emit(
      AddMembersLoaded(
        suggested: suggested,
        others: others,
        selectedIds: Set.from(_selectedIds),
        currentMemberCount: _currentMemberIds.length,
      ),
    );
  }

  @override
  Future<void> close() {
    _usersSub?.cancel();
    _channelSub?.cancel();
    return super.close();
  }
}
