import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/features/chat/model/message_model.dart';
import 'package:attendance/features/chat/view/widgets/reaction_row.dart';

/// A single chat message — theme-aware bubbles, tabular time.
///
/// Same grouping, reply/edit/delete/react behavior; comfortable
/// readable surfaces instead of hardcoded blue/grey.
class MessageBubble extends StatelessWidget {
  final ChannelMessageModel message;
  final bool isMe;
  final String currentUserId;
  final bool canManage;
  final VoidCallback onReply;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final void Function(String emoji) onReact;

  static const _quickEmojis = ['👍', '❤️', '😂', '😮', '😢', '🔥'];

  const MessageBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.currentUserId,
    required this.canManage,
    required this.onReply,
    this.onDelete,
    this.onEdit,
    required this.onReact,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bubble = isMe ? scheme.primary : scheme.surfaceContainerLow;
    final onBubble = isMe ? scheme.onPrimary : scheme.onSurface;
    return GestureDetector(
      onLongPress: () => _showContextMenu(context),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // ── Reply quote ─────────────────────────────────
            if (message.replyToId != null) _buildReplyQuote(context),

            // ── Bubble ──────────────────────────────────────
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              decoration: BoxDecoration(
                color: bubble,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(AppRadius.md),
                  topRight: const Radius.circular(AppRadius.md),
                  bottomLeft: isMe
                      ? const Radius.circular(AppRadius.md)
                      : Radius.zero,
                  bottomRight: isMe
                      ? Radius.zero
                      : const Radius.circular(AppRadius.md),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Sender name (only for others' messages)
                  if (!isMe)
                    Text(
                      message.senderName,
                      style: text.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  Text(
                    message.text,
                    style: text.bodyLarge?.copyWith(color: onBubble),
                  ),
                ],
              ),
            ),

            // ── Timestamp + edited + seen ──────────────────
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    DateFormat('h:mm a').format(message.createdAt),
                    style: AppType.numeric(
                      text.bodySmall?.copyWith(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (message.edited) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      '✎ edited',
                      style: text.bodySmall?.copyWith(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (isMe && message.seenBy.length > 1) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Icon(Icons.done_all, size: 12, color: scheme.primary),
                  ],
                ],
              ),
            ),

            // ── Reactions ───────────────────────────────────
            if (message.reactions.isNotEmpty)
              ReactionsRow(
                reactions: message.reactions,
                currentUserId: currentUserId,
                onTap: onReact,
              ),

            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      ),
    );
  }

  // ─── Reply quote ───────────────────────────────────────────

  Widget _buildReplyQuote(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final onBubble = isMe ? scheme.onPrimary : scheme.onSurface;
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width * 0.72,
      ),
      decoration: BoxDecoration(
        color: (isMe ? scheme.onPrimary : scheme.primary).withValues(
          alpha: 0.14,
        ),
        borderRadius: const BorderRadius.all(Radius.circular(AppRadius.xs)),
        // Directional edge: mirrors correctly in RTL layouts.
        border: BorderDirectional(
          start: BorderSide(color: isMe ? onBubble : scheme.primary, width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message.replyToSenderName ?? '',
            style: text.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: onBubble,
            ),
          ),
          Text(
            message.replyToText ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: onBubble),
          ),
        ],
      ),
    );
  }

  // ─── Long-press context menu ───────────────────────────────

  void _showContextMenu(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Quick emoji reaction row
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.md,
                horizontal: AppSpacing.lg,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: _quickEmojis
                    .map(
                      (e) => GestureDetector(
                        onTap: () {
                          Navigator.pop(context);
                          onReact(e);
                        },
                        child: Text(e, style: const TextStyle(fontSize: 28)),
                      ),
                    )
                    .toList(),
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.reply),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(context);
                onReply();
              },
            ),
            if (onEdit != null)
              ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('Edit'),
                onTap: () {
                  Navigator.pop(context);
                  onEdit!();
                },
              ),
            if (onDelete != null)
              ListTile(
                leading: Icon(Icons.delete, color: scheme.error),
                title: Text('Delete', style: TextStyle(color: scheme.error)),
                onTap: () {
                  Navigator.pop(context);
                  onDelete!();
                },
              ),
          ],
        ),
      ),
    );
  }
}
