import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/model/user_model.dart';

/// Identity, employment context, permission matrix, session.
///
/// Same content and sign-out behavior; ledger visual language.
class ProfileTab extends StatelessWidget {
  final UserModel user;
  const ProfileTab({super.key, required this.user});

  bool get isAdmin => user.isAdmin;
  bool get isHr => user.isHr;
  bool get isManager => user.isManager;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.xxxl,
      ),
      children: [
        _IdentityBlock(user: user),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: 'Permissions'),
        const SizedBox(height: AppSpacing.sm),
        _PermissionLedger(
          permissions: [
            _Perm('Create posts', isAdmin || isManager, Icons.post_add_rounded),
            _Perm('Edit / Delete any post', isAdmin, Icons.edit_note_rounded),
            _Perm('Assign tasks', isAdmin || isManager, Icons.task_alt_rounded),
            _Perm(
              'Manage users',
              isAdmin || isHr,
              Icons.manage_accounts_rounded,
            ),
            _Perm(
              'View attendance reports',
              isAdmin || isHr || isManager,
              Icons.bar_chart_rounded,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader(title: 'Account'),
        const SizedBox(height: AppSpacing.sm),
        _SignOutRow(),
      ],
    );
  }
}

class _IdentityBlock extends StatelessWidget {
  final UserModel user;
  const _IdentityBlock({required this.user});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            alignment: Alignment.center,
            child: Text(
              user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
              style: text.displaySmall?.copyWith(color: scheme.primary),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            user.name,
            style: text.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            user.email,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              StatusBadge.neutral(user.role.toUpperCase()),
              StatusBadge.neutral(user.department),
              StatusBadge.neutral(user.title),
            ],
          ),
        ],
      ),
    );
  }
}

class _Perm {
  final String title;
  final bool enabled;
  final IconData icon;
  const _Perm(this.title, this.enabled, this.icon);
}

class _PermissionLedger extends StatelessWidget {
  final List<_Perm> permissions;
  const _PermissionLedger({required this.permissions});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        children: [
          for (var i = 0; i < permissions.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              child: Row(
                children: [
                  Icon(
                    permissions[i].enabled
                        ? permissions[i].icon
                        : Icons.block_rounded,
                    size: 20,
                    color: permissions[i].enabled
                        ? status.success
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(permissions[i].title, style: text.bodyLarge),
                  ),
                  permissions[i].enabled
                      ? StatusBadge.success('Allowed')
                      : StatusBadge.neutral('Denied'),
                ],
              ),
            ),
            if (i < permissions.length - 1)
              Divider(
                height: 1,
                indent: AppSpacing.lg,
                endIndent: AppSpacing.lg,
              ),
          ],
        ],
      ),
    );
  }
}

class _SignOutRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        onTap: () async {
          await FirebaseAuth.instance.signOut();
          if (!context.mounted) return;
          Navigator.pushNamedAndRemoveUntil(
            context,
            RouteName.login,
            (route) => false,
          );
        },
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: scheme.outline),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  Icons.logout_rounded,
                  color: scheme.error,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sign out',
                      style: text.titleMedium?.copyWith(color: scheme.error),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'End this session on the device',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
