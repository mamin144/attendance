import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/feed/cubit/feed_cubit.dart';
import 'package:attendance/features/feed/model/post_model.dart';
import 'package:attendance/features/feed/service/feed_service.dart';
import 'package:attendance/features/feed/view/comments_view.dart';

/// Team feed — editorial stream, not a social app.
///
/// Masthead + composer entry, ledger post rows with author identity,
/// tabular timestamps, and quiet like/comment actions.
class FeedTab extends StatefulWidget {
  final UserModel user;
  const FeedTab({super.key, required this.user});

  @override
  State<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends State<FeedTab> {
  late final FeedCubit _feedCubit;

  bool get canCreatePost => widget.user.canAssignTasks;
  bool get canEditAnyPost => widget.user.isAdmin;
  bool get canDeleteAnyPost => widget.user.isAdmin;

  @override
  void initState() {
    super.initState();
    _feedCubit = FeedCubit(feedService: FeedService());
  }

  @override
  void dispose() {
    _feedCubit.close();
    super.dispose();
  }

  Future<void> _openCreatePost(BuildContext context) async {
    final controller = TextEditingController();
    try {
      final res = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => Padding(
          padding: EdgeInsets.only(
            left: AppSpacing.xl,
            right: AppSpacing.xl,
            top: AppSpacing.lg,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + AppSpacing.xl,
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
                    color: Theme.of(context).colorScheme.outline,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Share an update',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Post a team announcement, update, or quick note.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: controller,
                maxLines: 6,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: "What's on your mind?",
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, controller.text),
                      child: const Text('Post'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

      if (res == null) return;
      final text = res.trim();
      if (text.isEmpty) return;
      if (!context.mounted) return;
      _feedCubit.createPost(user: widget.user, text: text);
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _feedCubit,
      child: BlocConsumer<FeedCubit, FeedState>(
        listener: (context, state) {
          if (!context.mounted) return;
          if (state.errorMessage != null) {
            showAppSnack(
              context,
              state.errorMessage!,
              kind: AppSnackKind.error,
            );
            context.read<FeedCubit>().clearError();
          }
        },
        builder: (context, state) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: _FeedMasthead(
                      user: widget.user,
                      onCreate: () => _openCreatePost(context),
                    ),
                  ),
                ),
                if (state.isLoading)
                  const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (state.posts.isEmpty)
                  SliverFillRemaining(
                    child: AppEmptyState(
                      icon: Icons.feed_outlined,
                      title: 'No posts yet',
                      hint: canCreatePost
                          ? 'Start the conversation with a fresh update for the whole team.'
                          : 'New company updates will appear here.',
                      actionLabel: canCreatePost ? 'Create post' : null,
                      onAction: canCreatePost
                          ? () => _openCreatePost(context)
                          : null,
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
                      itemCount: state.posts.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: AppSpacing.md),
                      itemBuilder: (context, i) => _PostCard(
                        user: widget.user,
                        post: state.posts[i],
                        canEditAnyPost: canEditAnyPost,
                        canDeleteAnyPost: canDeleteAnyPost,
                        index: i,
                      ),
                    ),
                  ),
              ],
            ),
            floatingActionButton: canCreatePost
                ? FloatingActionButton.extended(
                    onPressed: () => _openCreatePost(context),
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text('Post'),
                  )
                : null,
          );
        },
      ),
    );
  }
}

/// Editorial masthead — section mark, headline, composer entry.
class _FeedMasthead extends StatelessWidget {
  final UserModel user;
  final VoidCallback onCreate;

  const _FeedMasthead({required this.user, required this.onCreate});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('TEAM FEED', style: text.labelMedium),
        const SizedBox(height: AppSpacing.xs),
        Text('Team feed', style: text.headlineSmall),
        const SizedBox(height: AppSpacing.md),
        Material(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: InkWell(
            onTap: onCreate,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(color: scheme.outline),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
                      style: text.titleMedium?.copyWith(color: scheme.primary),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      'Share something with the team...',
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_upward_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PostCard extends StatelessWidget {
  final UserModel user;
  final PostModel post;
  final bool canEditAnyPost;
  final bool canDeleteAnyPost;
  final int index;

  const _PostCard({
    required this.user,
    required this.post,
    required this.canEditAnyPost,
    required this.canDeleteAnyPost,
    required this.index,
  });

  @override
  Widget build(BuildContext context) {
    final post = this.post;
    final isLiked = post.isLikedBy(user.uid);
    final likeCount = post.likeUserIds.length;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 320 + (index * 45)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        final eased = Curves.easeOutCubic.transform(value);
        return Opacity(
          opacity: eased,
          child: Transform.translate(
            offset: Offset(0, (1 - eased) * 18),
            child: child,
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: scheme.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.lg,
                AppSpacing.sm,
                0,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      post.authorName.isNotEmpty
                          ? post.authorName[0].toUpperCase()
                          : '?',
                      style: text.titleMedium?.copyWith(color: scheme.primary),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(post.authorName, style: text.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          _formatDate(post.createdAt.toDate()),
                          style: AppType.numeric(text.bodySmall),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      color: scheme.onSurfaceVariant,
                    ),
                    onSelected: (value) {
                      showAppSnack(
                        context,
                        '$value is not implemented yet',
                        kind: AppSnackKind.info,
                      );
                    },
                    itemBuilder: (context) => [
                      if (canEditAnyPost)
                        const PopupMenuItem(
                          value: 'Edit post',
                          child: Text('Edit'),
                        ),
                      if (canDeleteAnyPost)
                        const PopupMenuItem(
                          value: 'Delete post',
                          child: Text('Delete'),
                        ),
                      const PopupMenuItem(
                        value: 'Report post',
                        child: Text('Report'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Text(post.text, style: text.bodyLarge),
            ),
            Divider(color: scheme.outline, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  _ActionButton(
                    icon: isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    label: likeCount > 0 ? '$likeCount likes' : 'Like',
                    color: isLiked ? scheme.error : null,
                    onTap: () => context.read<FeedCubit>().toggleLike(post),
                  ),
                  _ActionButton(
                    icon: Icons.mode_comment_outlined,
                    label: post.commentCount > 0
                        ? '${post.commentCount} comments'
                        : 'Comment',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            CommentsView(postId: post.id, user: user),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: c),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
