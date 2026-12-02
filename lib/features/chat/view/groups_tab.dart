import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_motion.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/cubit/groups_cubit.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/chat/view/group_detail_view.dart';

/// Channel directory — comfortable, fast-feeling, readable.
///
/// Masthead + ledger rows with presence, unread and swipe actions.
/// Same streams, same routing, same delete/leave semantics.
class GroupsTab extends StatelessWidget {
  final UserModel user;
  const GroupsTab({super.key, required this.user});

  bool get _canCreate => user.isAdmin || user.isManager;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => GroupsCubit(service: ChatService(), userId: user.uid),
      child: Builder(
        builder: (context) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButton: _canCreate
                ? _CreateGroupFab(user: user)
                : null,
            body: BlocBuilder<GroupsCubit, GroupsState>(
              builder: (context, state) {
                if (state is GroupsLoading) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state is GroupsError) {
                  return AppErrorState(message: state.message);
                }
                if (state is GroupsLoaded) {
                  return CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.sm,
                            AppSpacing.lg,
                            AppSpacing.lg,
                          ),
                          child: _GroupsMasthead(
                            user: user,
                            count: state.channels.length,
                            canCreate: _canCreate,
                          ),
                        ),
                      ),
                      if (state.channels.isEmpty)
                        SliverFillRemaining(
                          child: AppEmptyState(
                            icon: Icons.forum_outlined,
                            title: 'No chat groups yet',
                            hint: _canCreate
                                ? 'Create the first group to start team conversations.'
                                : 'You have not been added to any groups yet.',
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            0,
                            AppSpacing.lg,
                            100,
                          ),
                          sliver: SliverList.separated(
                            itemCount: state.channels.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: AppSpacing.sm),
                            itemBuilder: (context, i) => _StaggeredChannelCard(
                              index: i,
                              channel: state.channels[i],
                              user: user,
                            ),
                          ),
                        ),
                    ],
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          );
        },
      ),
    );
  }
}

class _GroupsMasthead extends StatelessWidget {
  final UserModel user;
  final int count;
  final bool canCreate;

  const _GroupsMasthead({
    required this.user,
    required this.count,
    required this.canCreate,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('CHANNELS', style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Text('Team chat', style: text.headlineSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '$count groups  •  ${user.department}',
          style: AppType.numeric(
            text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

class _StaggeredChannelCard extends StatefulWidget {
  final int index;
  final ChannelModel channel;
  final UserModel user;

  const _StaggeredChannelCard({
    required this.index,
    required this.channel,
    required this.user,
  });

  @override
  State<_StaggeredChannelCard> createState() => _StaggeredChannelCardState();
}

class _StaggeredChannelCardState extends State<_StaggeredChannelCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _fade;
  late Animation<Offset> _slide;

  bool get _isCreator => widget.channel.createdBy == widget.user.uid;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: AppMotion.slow);
    // CurveTween (see login_view note): no disposable CurvedAnimation wrappers.
    _fade = CurveTween(curve: Curves.easeOut).animate(_ctrl);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.10),
      end: Offset.zero,
    ).animate(CurveTween(curve: Curves.easeOutCubic).animate(_ctrl));

    Future.delayed(Duration(milliseconds: widget.index * 45), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(
        position: _slide,
        child: Dismissible(
          key: ValueKey(widget.channel.id),
          direction: DismissDirection.endToStart,
          confirmDismiss: (_) => _confirmDismiss(context),
          background: _swipeBackground(context),
          child: _ChannelCard(channel: widget.channel, user: widget.user),
        ),
      ),
    );
  }

  Widget _swipeBackground(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = AppStatusColors.of(context);
    final isDelete = _isCreator || widget.user.isAdmin;
    final color = isDelete ? scheme.error : status.warning;
    final soft = isDelete ? scheme.errorContainer : status.warningSoft;
    return Container(
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isDelete ? Icons.delete_rounded : Icons.exit_to_app_rounded,
            color: color,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            isDelete ? 'Delete' : 'Leave',
            style: TextStyle(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDismiss(BuildContext context) async {
    final isDelete = _isCreator || widget.user.isAdmin;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(isDelete ? 'Delete group?' : 'Leave group?'),
        content: Text(
          isDelete
              ? 'This will permanently delete "${widget.channel.name}".'
              : 'You will need to be added again by a manager or admin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isDelete
                  ? Theme.of(context).colorScheme.error
                  : AppStatusColors.of(context).warning,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(isDelete ? 'Delete' : 'Leave'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      if (isDelete) {
        await ChatService().deleteChannel(widget.channel.id);
      } else {
        await ChatService().removeMember(widget.channel.id, widget.user.uid);
      }
    }
    return false;
  }
}

class _ChannelCard extends StatelessWidget {
  final ChannelModel channel;
  final UserModel user;

  const _ChannelCard({required this.channel, required this.user});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    final hasLastMsg =
        channel.lastMessage != null && channel.lastMessage!.trim().isNotEmpty;
    final timeStr = channel.lastMessageAt != null
        ? _formatTime(channel.lastMessageAt!)
        : '';

    return StreamBuilder<List<UserModel>>(
      stream: ChatService().watchUsersByIds(channel.memberIds),
      builder: (context, membersSnapshot) {
        final members = membersSnapshot.data ?? const <UserModel>[];
        final onlineCount = members.where((member) => member.isOnline).length;
        final activityStatus = onlineCount > 0
            ? '$onlineCount online now'
            : _lastSeenLabel(members);

        return StreamBuilder<int>(
          stream: ChatService().watchUnreadCount(channel.id, user.uid),
          builder: (context, snapshot) {
            final unreadCount = snapshot.data ?? 0;
            return Material(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                onTap: () => Navigator.push(
                  context,
                  PageRouteBuilder(
                    transitionDuration: AppMotion.slow,
                    pageBuilder: (context, anim, secondaryAnimation) =>
                        SlideTransition(
                          position:
                              Tween<Offset>(
                                begin: const Offset(1, 0),
                                end: Offset.zero,
                              ).animate(
                                // CurveTween: leak-tracked CurvedAnimation
                                // wrapper left undisposed after the page
                                // route ends; CurveTween is disposable-free.
                                CurveTween(
                                  curve: Curves.easeOutCubic,
                                ).animate(anim),
                              ),
                          child: GroupDetailView(channel: channel, user: user),
                        ),
                  ),
                ),
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: scheme.outline),
                  ),
                  child: Row(
                    children: [
                      Stack(
                        children: [
                          Hero(
                            tag: 'avatar_${channel.id}',
                            child: Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                channel.name.isNotEmpty
                                    ? channel.name[0].toUpperCase()
                                    : '#',
                                style: text.titleLarge?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: onlineCount > 0
                                    ? status.success
                                    : scheme.outline,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: scheme.surface,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    channel.name,
                                    style: text.titleMedium,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (timeStr.isNotEmpty)
                                  Text(
                                    timeStr,
                                    style: AppType.numeric(text.bodySmall),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              hasLastMsg
                                  ? channel.lastMessage!
                                  : '${channel.memberIds.length} members',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(
                                color: unreadCount > 0
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                                fontWeight: unreadCount > 0
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    activityStatus,
                                    style: text.bodySmall,
                                  ),
                                ),
                                _UnreadBadge(count: unreadCount),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _lastSeenLabel(List<UserModel> members) {
    final visible = members
        .where((member) => member.lastSeenAt != null)
        .toList();
    if (visible.isEmpty) return 'No one online';
    visible.sort((a, b) => b.lastSeenAt!.compareTo(a.lastSeenAt!));
    return 'Last seen ${DateFormat('MMM d, h:mm a').format(visible.first.lastSeenAt!.toDate())}';
  }

  String _formatTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) return DateFormat('h:mm a').format(dt);
    if (diff.inDays < 7) return DateFormat('EEE').format(dt);
    return DateFormat('MMM d').format(dt);
  }
}

class _UnreadBadge extends StatelessWidget {
  final int count;
  const _UnreadBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : count.toString(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: scheme.onError,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _CreateGroupFab extends StatelessWidget {
  final UserModel user;
  const _CreateGroupFab({required this.user});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton.extended(
      onPressed: () => _showCreateSheet(context),
      icon: const Icon(Icons.add_comment_rounded),
      label: const Text('New Group'),
    );
  }

  void _showCreateSheet(BuildContext context) {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final cubit = context.read<GroupsCubit>();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          left: AppSpacing.xl,
          right: AppSpacing.xl,
          top: AppSpacing.lg,
          bottom: MediaQuery.of(context).viewInsets.bottom + AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 5,
                decoration: BoxDecoration(
                  color: scheme.outline,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('New chat group', style: text.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Create a space for project updates and quick team collaboration.',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Group name',
                prefixIcon: Icon(Icons.group_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: descCtrl,
              maxLines: 2,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Description',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isNotEmpty) {
                  cubit.createChannel(
                    name: name,
                    description: descCtrl.text.trim(),
                  );
                  Navigator.pop(context);
                }
              },
              child: const Text('Create group'),
            ),
          ],
        ),
      ),
    );
  }
}
