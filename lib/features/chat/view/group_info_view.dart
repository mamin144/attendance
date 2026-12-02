import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';

class GroupInfoView extends StatelessWidget {
  final ChannelModel channel;
  final UserModel currentUser;

  const GroupInfoView({
    super.key,
    required this.channel,
    required this.currentUser,
  });

  bool get _canManage =>
      currentUser.uid == channel.createdBy ||
      currentUser.isAdmin ||
      currentUser.isManager;

  Future<List<UserModel>> _fetchMembers() async {
    if (channel.memberIds.isEmpty) return [];

    final chunks = <List<String>>[];
    for (var i = 0; i < channel.memberIds.length; i += 30) {
      final end = (i + 30 > channel.memberIds.length)
          ? channel.memberIds.length
          : i + 30;
      chunks.add(channel.memberIds.sublist(i, end));
    }

    final results = <UserModel>[];
    for (final chunk in chunks) {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      results.addAll(snap.docs.map(UserModel.fromFirestore));
    }

    results.sort(
      (a, b) =>
          channel.memberIds.indexOf(a.uid) - channel.memberIds.indexOf(b.uid),
    );

    return results;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(title: const Text('Group info')),
      body: FutureBuilder<List<UserModel>>(
        future: _fetchMembers(),
        builder: (context, snap) {
          final members = snap.data ?? [];
          final isLoading = snap.connectionState == ConnectionState.waiting;

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xxxl,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: scheme.outline),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        channel.name.isNotEmpty
                            ? channel.name[0].toUpperCase()
                            : '#',
                        style: text.displaySmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      channel.name,
                      style: text.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    if (channel.description.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        channel.description,
                        textAlign: TextAlign.center,
                        style: text.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      alignment: WrapAlignment.center,
                      children: [
                        StatusBadge.neutral(
                          '${channel.memberIds.length} members',
                        ),
                        StatusBadge.neutral(currentUser.department),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              const SectionHeader(title: 'Members'),
              const SizedBox(height: AppSpacing.sm),
              if (isLoading)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(color: scheme.outline),
                  ),
                  child: Column(
                    children: members.map((member) {
                      return _MemberTile(
                        member: member,
                        isCreator: member.uid == channel.createdBy,
                        isMe: member.uid == currentUser.uid,
                        canRemove:
                            _canManage &&
                            member.uid != currentUser.uid &&
                            member.uid != channel.createdBy,
                        onRemove: () => _removeMember(context, member),
                      );
                    }).toList(),
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              if (channel.createdBy != currentUser.uid)
                FilledButton.tonalIcon(
                  onPressed: () => _leaveGroup(context),
                  icon: const Icon(Icons.exit_to_app_rounded),
                  label: const Text('Leave group'),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _leaveGroup(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Leave group?'),
        content: const Text('You will need to be added again by an admin.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      await ChatService().removeMember(channel.id, currentUser.uid);
      if (context.mounted) {
        Navigator.pop(context);
        Navigator.pop(context);
      }
    }
  }

  Future<void> _removeMember(BuildContext context, UserModel member) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Remove member?'),
        content: Text('Remove ${member.name} from this group?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      await ChatService().removeMember(channel.id, member.uid);
      if (context.mounted) Navigator.pop(context);
    }
  }
}

class _MemberTile extends StatelessWidget {
  final UserModel member;
  final bool isCreator;
  final bool isMe;
  final bool canRemove;
  final VoidCallback onRemove;

  const _MemberTile({
    required this.member,
    required this.isCreator,
    required this.isMe,
    required this.canRemove,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xs,
      ),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Text(
          member.name.isNotEmpty ? member.name[0].toUpperCase() : '?',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(color: scheme.primary),
        ),
      ),
      title: Text(isMe ? '${member.name} (You)' : member.name),
      subtitle: Text('${member.department} • ${member.title}'),
      trailing: isCreator
          ? StatusBadge.neutral('Admin')
          : canRemove
          ? IconButton(
              tooltip: 'Remove ${member.name}',
              icon: const Icon(Icons.remove_circle_outline_rounded),
              onPressed: onRemove,
            )
          : null,
    );
  }
}
