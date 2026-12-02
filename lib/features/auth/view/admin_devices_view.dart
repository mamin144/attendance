import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/cubit/devices_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Admin-only screen for device bindings.
///
/// Shows who is bound to which device label, when, and offers an
/// explicit unbind action behind a confirmation dialog. Only the device
/// label (phone model) is shown — never the raw identifier, and never
/// to the employee. Firestore rules remain the real enforcement.
class AdminDevicesView extends StatelessWidget {
  final UserModel user;
  final DevicesCubit? devicesCubit;

  const AdminDevicesView({super.key, required this.user, this.devicesCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          devicesCubit ??
          DevicesCubit(authService: AuthService(), currentUser: user),
      child: _AdminDevicesBody(user: user),
    );
  }
}

class _AdminDevicesBody extends StatelessWidget {
  final UserModel user;

  const _AdminDevicesBody({required this.user});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(l.devicesTitle)),
      body: BlocListener<DevicesCubit, DevicesState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            showAppSnack(
              context,
              state.errorMessage!,
              kind: AppSnackKind.error,
            );
            context.read<DevicesCubit>().clearMessages();
          } else if (state.successMessage != null) {
            showAppSnack(
              context,
              state.successMessage!,
              kind: AppSnackKind.success,
            );
            context.read<DevicesCubit>().clearMessages();
          }
        },
        child: BlocBuilder<DevicesCubit, DevicesState>(
          builder: (context, state) {
            if (!user.isAdmin) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(
                    l.devicesAdminOnly,
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            if (state.isLoading) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: SkeletonList(rows: 4),
              );
            }

            if (state.users.isEmpty) {
              return AppEmptyState(
                icon: Icons.smartphone_outlined,
                title: l.devicesNoUsers,
              );
            }

            return RefreshIndicator(
              onRefresh: () async =>
                  context.read<DevicesCubit>().refreshUsers(),
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                itemCount: state.visibleUsers.isEmpty
                    ? 2
                    : state.visibleUsers.length + 1,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  // Item 10: client-side search over the fetched
                  // snapshot — same fields the team directory searches,
                  // plus the bound device label.
                  if (index == 0) {
                    return TextField(
                      decoration: InputDecoration(
                        hintText: l.devicesSearchHint,
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                      textInputAction: TextInputAction.search,
                      onChanged: context.read<DevicesCubit>().setQuery,
                    );
                  }
                  // Search matched nothing (directory itself is not
                  // empty): an inline hint instead of an empty screen.
                  if (state.visibleUsers.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.lg,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 40,
                            color: scheme.outline,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(l.usersNoMatch, textAlign: TextAlign.center),
                        ],
                      ),
                    );
                  }
                  return _DeviceRow(entry: state.visibleUsers[index - 1]);
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Trust ledger row — employee, device label, binding state/date, action.
///
/// Bound reads as verified (teal); unbound reads as muted. The raw device
/// identifier is never displayed anywhere on this screen.
class _DeviceRow extends StatelessWidget {
  final UserModel entry;

  const _DeviceRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    final bound = entry.hasBoundDevice;
    final boundAt = entry.boundDeviceAt?.toDate();
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: bound
                      ? scheme.secondaryContainer
                      : scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  bound ? Icons.smartphone_rounded : Icons.smartphone_outlined,
                  size: 20,
                  color: bound ? scheme.secondary : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.name, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      bound
                          ? (entry.boundDeviceLabel ?? l.devicesBoundDevice)
                          : l.devicesNoDevice,
                      style: text.bodySmall,
                    ),
                    if (entry.email.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        entry.email,
                        style: AppType.numeric(
                          text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    if (entry.department.isNotEmpty ||
                        entry.title.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (entry.department.isNotEmpty)
                            StatusBadge.neutral(entry.department),
                          if (entry.title.isNotEmpty)
                            StatusBadge.neutral(entry.title),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              bound
                  ? StatusBadge.verified(l.devicesBound)
                  : StatusBadge.neutral(l.devicesUnbound),
            ],
          ),
          if (bound) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    boundAt == null
                        ? l.devicesBindingUnknown
                        : l.devicesBoundOn(
                            DateFormat('MMM d, y').format(boundAt),
                          ),
                    style: AppType.numeric(
                      text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    side: BorderSide(color: scheme.error),
                  ),
                  onPressed: () => _confirmUnbind(context, entry),
                  child: Text(l.devicesUnbind),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmUnbind(BuildContext context, UserModel entry) async {
    final cubit = context.read<DevicesCubit>();
    final l = AppLocalizations.of(context)!;
    final confirmed = await confirmDestructiveAction(
      context: context,
      title: l.devicesUnbindTitle,
      message: l.devicesUnbindMessage(entry.name),
      confirmLabel: l.devicesUnbind,
    );
    if (confirmed) {
      cubit.unbindDevice(uid: entry.uid);
    }
  }
}
