import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/cubit/group_detail_cubit.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/model/message_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/chat/view/add_members_sheet.dart';
import 'package:attendance/features/chat/view/group_info_view.dart';
import 'package:attendance/features/chat/view/widgets/message_bubble.dart';
import 'package:attendance/features/chat/view/widgets/typing_indicator.dart';

class GroupDetailView extends StatefulWidget {
  final ChannelModel channel;
  final UserModel user;

  const GroupDetailView({super.key, required this.channel, required this.user});

  @override
  State<GroupDetailView> createState() => _GroupDetailViewState();
}

class _GroupDetailViewState extends State<GroupDetailView>
    with TickerProviderStateMixin {
  final _msgCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  bool _showScrollBtn = false;
  bool _hasText = false;
  Timer? _typingTimer;
  bool _isTyping = false;

  bool get _canManage =>
      widget.user.uid == widget.channel.createdBy ||
      widget.user.isAdmin ||
      widget.user.isManager;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(() {
      final show = _scrollCtrl.offset > 400;
      if (show != _showScrollBtn) setState(() => _showScrollBtn = show);
    });
    _msgCtrl.addListener(() {
      final has = _msgCtrl.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    _typingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => GroupDetailCubit(
        service: ChatService(),
        channelId: widget.channel.id,
        currentUserId: widget.user.uid,
        currentUserName: widget.user.name,
      ),
      child: Builder(
        builder: (ctx) {
          return Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            appBar: _buildAppBar(ctx),
            body: Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      _buildMessageList(ctx),
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        bottom: _showScrollBtn ? 14 : -70,
                        right: 14,
                        child: FloatingActionButton.small(
                          heroTag: 'scroll_down',
                          onPressed: () => _scrollCtrl.animateTo(
                            0,
                            duration: const Duration(milliseconds: 320),
                            curve: Curves.easeOut,
                          ),
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
                BlocBuilder<GroupDetailCubit, GroupDetailState>(
                  builder: (ctx, state) {
                    if (state is GroupDetailLoaded &&
                        state.typingUsers.isNotEmpty) {
                      return TypingIndicator(names: state.typingUsers);
                    }
                    return const SizedBox.shrink();
                  },
                ),
                BlocBuilder<GroupDetailCubit, GroupDetailState>(
                  builder: (ctx, state) {
                    if (state is GroupDetailLoaded &&
                        state.replyingTo != null) {
                      return _ReplyBanner(
                        message: state.replyingTo!,
                        onCancel: () =>
                            ctx.read<GroupDetailCubit>().setReply(null),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                _buildInputArea(ctx),
              ],
            ),
          );
        },
      ),
    );
  }

  AppBar _buildAppBar(BuildContext ctx) {
    final scheme = Theme.of(ctx).colorScheme;

    return AppBar(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      titleSpacing: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded),
        onPressed: () => Navigator.pop(context),
      ),
      title: StreamBuilder<List<UserModel>>(
        stream: ChatService().watchUsersByIds(widget.channel.memberIds),
        builder: (context, snapshot) {
          final members = snapshot.data ?? const <UserModel>[];
          final onlineCount = members.where((member) => member.isOnline).length;
          final subtitle = onlineCount > 0
              ? '$onlineCount online now'
              : _lastSeenLabel(members);

          return GestureDetector(
            onTap: () => _openGroupInfo(ctx),
            child: Row(
              children: [
                Hero(
                  tag: 'avatar_${widget.channel.id}',
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      widget.channel.name.isNotEmpty
                          ? widget.channel.name[0].toUpperCase()
                          : '#',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.channel.name,
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: onlineCount > 0
                                  ? AppStatusColors.of(context).success
                                  : Theme.of(context).colorScheme.outline,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '$subtitle • ${widget.channel.memberIds.length} members',
                              style: Theme.of(context).textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
      actions: [
        if (_canManage)
          IconButton(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            tooltip: 'Add members',
            onPressed: () => _showAddMembers(ctx),
          ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_horiz_rounded),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          onSelected: (v) => _onMenuAction(ctx, v),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'info', child: Text('Group info')),
            if (_canManage)
              const PopupMenuItem(value: 'delete', child: Text('Delete group')),
          ],
        ),
      ],
    );
  }

  Widget _buildMessageList(BuildContext ctx) {
    return BlocBuilder<GroupDetailCubit, GroupDetailState>(
      builder: (ctx, state) {
        if (state is GroupDetailLoading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state is GroupDetailLoaded) {
          if (state.messages.isEmpty) {
            return const Center(
              child: AppEmptyState(
                icon: Icons.waving_hand_outlined,
                title: 'No messages yet',
                hint: 'Start the conversation with a quick hello.',
              ),
            );
          }
          return ListView.builder(
            controller: _scrollCtrl,
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            itemCount: state.messages.length,
            itemBuilder: (ctx, i) {
              final msg = state.messages[i];
              final isMe = msg.senderId == widget.user.uid;
              final showDate =
                  i == state.messages.length - 1 ||
                  !_sameDay(
                    state.messages[i].createdAt,
                    state.messages[i + 1].createdAt,
                  );
              return Column(
                children: [
                  if (showDate) _DateDivider(date: msg.createdAt),
                  MessageBubble(
                    message: msg,
                    isMe: isMe,
                    currentUserId: widget.user.uid,
                    canManage: _canManage,
                    onReply: () => ctx.read<GroupDetailCubit>().setReply(msg),
                    onDelete: isMe || _canManage
                        ? () =>
                              ctx.read<GroupDetailCubit>().deleteMessage(msg.id)
                        : null,
                    onEdit: isMe ? () => _showEditDialog(ctx, msg) : null,
                    onReact: (emoji) => ctx
                        .read<GroupDetailCubit>()
                        .toggleReaction(messageId: msg.id, emoji: emoji),
                  ),
                ],
              );
            },
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildInputArea(BuildContext ctx) {
    final scheme = Theme.of(ctx).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outline, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                constraints: const BoxConstraints(maxHeight: 120),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(ctx).colorScheme.outline),
                ),
                child: TextField(
                  controller: _msgCtrl,
                  decoration: const InputDecoration(
                    hintText: 'Write a message',
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                  ),
                  maxLines: null,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (v) => _handleTypingChange(ctx, v),
                ),
              ),
            ),
            const SizedBox(width: 10),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: _hasText
                  ? GestureDetector(
                      key: const ValueKey('send'),
                      onTapDown: (_) => HapticFeedback.lightImpact(),
                      onTap: () => _sendMessage(ctx),
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.send_rounded,
                          color: Theme.of(ctx).colorScheme.onPrimary,
                          size: 20,
                        ),
                      ),
                    )
                  : Container(
                      key: const ValueKey('mic'),
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.surfaceContainerLow,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(ctx).colorScheme.outline,
                        ),
                      ),
                      child: Icon(
                        Icons.mic_none_rounded,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _sendMessage(BuildContext ctx) {
    final text = _msgCtrl.text.trim();
    if (text.isEmpty) return;
    ctx.read<GroupDetailCubit>().sendMessage(sender: widget.user, text: text);
    _msgCtrl.clear();
    _isTyping = false;
    _typingTimer?.cancel();
  }

  void _handleTypingChange(BuildContext ctx, String value) {
    if (value.isNotEmpty && !_isTyping) {
      _isTyping = true;
      ctx.read<GroupDetailCubit>().onTyping(true);
    }
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 3), () {
      _isTyping = false;
      ctx.read<GroupDetailCubit>().onTyping(false);
    });
  }

  void _showAddMembers(BuildContext ctx) {
    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      builder: (_) => AddMembersSheet(
        channelId: widget.channel.id,
        requester: widget.user,
        channel: widget.channel,
      ),
    );
  }

  void _openGroupInfo(BuildContext ctx) {
    Navigator.push(
      ctx,
      MaterialPageRoute(
        builder: (_) =>
            GroupInfoView(channel: widget.channel, currentUser: widget.user),
      ),
    );
  }

  void _onMenuAction(BuildContext ctx, String action) {
    if (action == 'info') {
      _openGroupInfo(ctx);
    } else if (action == 'delete') {
      showDialog(
        context: ctx,
        builder: (_) => AlertDialog(
          title: const Text('Delete group'),
          content: const Text(
            'This will permanently delete the group for all members.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: () async {
                await ChatService().deleteChannel(widget.channel.id);
                if (ctx.mounted) {
                  Navigator.pop(ctx);
                  Navigator.pop(ctx);
                }
              },
              child: const Text('Delete'),
            ),
          ],
        ),
      );
    }
  }

  void _showEditDialog(BuildContext ctx, ChannelMessageModel msg) {
    final ctrl = TextEditingController(text: msg.text);
    showDialog(
      context: ctx,
      builder: (_) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(
          controller: ctrl,
          maxLines: null,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Message'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isNotEmpty) {
                ctx.read<GroupDetailCubit>().editMessage(msg.id, t);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  String _lastSeenLabel(List<UserModel> members) {
    final visible = members
        .where((member) => member.lastSeenAt != null)
        .toList();
    if (visible.isEmpty) return 'Offline';
    visible.sort((a, b) => b.lastSeenAt!.compareTo(a.lastSeenAt!));
    return 'Last seen ${DateFormat('MMM d, h:mm a').format(visible.first.lastSeenAt!.toDate())}';
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _DateDivider extends StatelessWidget {
  final DateTime date;
  const _DateDivider({required this.date});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Divider(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _label(date),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Divider(color: Theme.of(context).colorScheme.outlineVariant),
          ),
        ],
      ),
    );
  }

  String _label(DateTime d) {
    final now = DateTime.now();
    if (_same(d, now)) return 'Today';
    if (_same(d, now.subtract(const Duration(days: 1)))) return 'Yesterday';
    return DateFormat('MMMM d, y').format(d);
  }

  bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

class _ReplyBanner extends StatelessWidget {
  final ChannelMessageModel message;
  final VoidCallback onCancel;

  const _ReplyBanner({required this.message, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.20),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 34,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.senderName,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  message.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onCancel,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
