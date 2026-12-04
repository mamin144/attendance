import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/face/view/face_settings_view.dart';
import 'package:attendance/features/face/view/my_face_view.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/main.dart';
import 'package:attendance/features/chat/cubit/groups_cubit.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/chat/view/group_detail_view.dart';
import 'package:attendance/features/shell/view/widgets/offline_banner.dart';
import 'package:attendance/features/tickets/view/employee_tickets_view.dart';
import 'package:attendance/features/tickets/view/it_team_dashboard_view.dart';
import 'package:attendance/features/tickets/view/manager_department_tracking_view.dart';
import 'package:attendance/features/overtime/view/overtime_view.dart';
import 'package:attendance/features/leave/view/leave_view.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// App drawer — identity, workspace role, navigation, tools, session.
///
/// Same routes, same role gates, same streams as before; only the visual
/// language changed to Industrial Precision (ledger rows, hairlines).
///
/// [offlineMode] hides every destination that needs live server data
/// (sites, devices, users, tracking, reports) and shows an offline note
/// instead. Defaults to false: existing online navigation is unchanged.
Widget buildDrawer(
  BuildContext context,
  UserModel user, {
  bool offlineMode = false,
}) {
  final canCreate = user.isAdmin || user.isManager;
  final l = AppLocalizations.of(context)!;
  // Captured before the builder below shadows `user` with a live copy.
  final drawerUser = user;

  return Drawer(
    width: (MediaQuery.sizeOf(context).width * 0.84).clamp(0, 360).toDouble(),
    backgroundColor: Theme.of(context).colorScheme.surface,
    child: SafeArea(
      child: Column(
        children: [
          StreamBuilder<List<UserModel>>(
            stream: _watchSelf(user.uid),
            builder: (context, snapshot) {
              final currentUser = snapshot.data?.isNotEmpty == true
                  ? snapshot.data!.first
                  : user;
              return _DrawerHeader(user: currentUser);
            },
          ),
          Expanded(
            // Live re-read of the same user: the role gates below must
            // track Firestore, not the login-time object. Previously only
            // the header refreshed, so a role granted while signed in
            // showed ADMIN up top while every admin card stayed hidden.
            // `user` shadows the parameter so every gate below is live.
            child: StreamBuilder<List<UserModel>>(
              stream: _watchSelf(user.uid),
              builder: (context, snapshot) {
                final user = snapshot.data?.isNotEmpty == true
                    ? snapshot.data!.first
                    : drawerUser;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.md,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  children: [
                    if (CompanyScope.currentName != null) ...[
                      _CompanyChip(name: CompanyScope.currentName!),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    CompanyDrawerSection(user: user, offlineMode: offlineMode),
                    // Restricted offline mode: no live-server destinations.
                    // Router guards mirror this (defense in depth); the
                    // drawer simply offers nothing to tap.
                    if (offlineMode) ...[
                      const OfflineModeBanner(),
                      const SizedBox(height: AppSpacing.md),
                      SectionHeader(title: l.drawerLimitedAccess),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    // Phase 2 visibility gate: hidden with the workspace, code stays.
                    if (FeatureFlags.fullWorkspace) ...[
                      SectionHeader(title: l.drawerWorkspace),
                      const SizedBox(height: AppSpacing.sm),
                      _NavRow(
                        icon: Icons.support_agent_rounded,
                        title: l.drawerSupportTickets,
                        subtitle: user.isITTeam
                            ? l.drawerSupportTicketsIt
                            : user.isManager
                            ? l.drawerSupportTicketsManager
                            : l.drawerSupportTicketsEmployee,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) {
                                if (user.isITTeam) {
                                  return ITTeamDashboardView(user: user);
                                }
                                if (user.isManager) {
                                  return ManagerDepartmentTrackingView(
                                    user: user,
                                  );
                                }
                                return EmployeeTicketsView(user: user);
                              },
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (!offlineMode && (user.isAdmin || user.isManager)) ...[
                      SectionHeader(title: l.drawerOperations),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                    // Phase 1: admin entry point for attendance sites.
                    // Visible to admins only; rules enforce server-side.
                    // Hidden in offline mode (needs live server data).
                    if (!offlineMode && user.isAdmin)
                      _NavRow(
                        icon: Icons.place_rounded,
                        title: l.drawerAttendanceSites,
                        subtitle: l.drawerAttendanceSitesSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.adminSites,
                            arguments: AdminSitesArgs(user: user),
                          );
                        },
                      ),
                    // Phase 3: admin entry point for device bindings.
                    // Visible to admins only; rules enforce server-side.
                    // Hidden in offline mode (needs live server data).
                    if (!offlineMode && user.isAdmin)
                      _NavRow(
                        icon: Icons.smartphone_rounded,
                        title: l.drawerManagedDevices,
                        subtitle: l.drawerManagedDevicesSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.adminDevices,
                            arguments: AdminDevicesArgs(user: user),
                          );
                        },
                      ),
                    // Face check: company switch, strictness, fail mode.
                    if (!offlineMode && user.isAdmin)
                      _NavRow(
                        icon: Icons.face_retouching_natural,
                        title: l.faceSettingsTitle,
                        subtitle: l.faceSettingsSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FaceSettingsView(),
                            ),
                          );
                        },
                      ),
                    // Item 3: admin entry point for mock-location fraud
                    // alerts. Visible to admins only; rules enforce
                    // server-side. Hidden in offline mode (live Firestore).
                    if (!offlineMode && user.isAdmin)
                      _NavRow(
                        icon: Icons.gpp_maybe_outlined,
                        title: l.drawerMockAlerts,
                        subtitle: l.drawerMockAlertsSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.mockAlerts,
                            arguments: MockAlertsArgs(user: user),
                          );
                        },
                      ),
                    // Admin user provisioning: create/edit/activate team
                    // members. Visible to admins only; rules enforce
                    // server-side per document.
                    // Hidden in offline mode (needs live server data).
                    if (!offlineMode && user.isAdmin)
                      _NavRow(
                        icon: Icons.group_outlined,
                        title: l.drawerTeamMembers,
                        subtitle: l.drawerTeamMembersSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.adminUsers,
                            arguments: AdminUsersArgs(user: user),
                          );
                        },
                      ),
                    // Phase 4: team tracking entry point.
                    // Visible to admins and managers (managers see their own
                    // department); rules enforce server-side per document.
                    // Hidden in offline mode (needs live server data; no
                    // tracking requests may be issued offline).
                    if (!offlineMode && (user.isAdmin || user.isManager))
                      _NavRow(
                        icon: Icons.radar_outlined,
                        title: l.drawerTeamTracking,
                        subtitle: l.drawerTeamTrackingSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.tracking,
                            arguments: TrackingArgs(user: user),
                          );
                        },
                      ),
                    // Every member: register or test their own face.
                    if (!offlineMode)
                      _NavRow(
                        icon: Icons.face,
                        title: l.myFaceTitle,
                        subtitle: l.myFaceSubtitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MyFaceView(
                                uid: user.uid,
                                isAdmin: user.isAdmin,
                              ),
                            ),
                          );
                        },
                      ),
                    // Phase 5: reports entry point, visible to every signed-in
                    // role. Scope is forced per role inside the cubit
                    // (employee: self; manager: own department); rules enforce
                    // server-side per document.
                    // Hidden in offline mode (needs live server data).
                    if (!offlineMode)
                      _NavRow(
                        icon: Icons.assessment_outlined,
                        title: l.reportsTitle,
                        subtitle: l.reportsMenu,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.pushNamed(
                            context,
                            RouteName.reports,
                            arguments: ReportsArgs(user: user),
                          );
                        },
                      ),
                    const SizedBox(height: AppSpacing.md),
                    // Hidden pending release approval (see FeatureFlags).
                    if (!offlineMode && FeatureFlags.overtime)
                      _NavRow(
                        icon: Icons.more_time_rounded,
                        title: l.overtimeTitle,
                        subtitle: l.overtimeListTitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => OvertimeView(user: user),
                            ),
                          );
                        },
                      ),
                    // Hidden pending release approval (see FeatureFlags).
                    if (!offlineMode && FeatureFlags.leaves)
                      _NavRow(
                        icon: Icons.event_available_rounded,
                        title: l.leaveTitle,
                        subtitle: l.leaveListTitle,
                        onTap: () {
                          Navigator.pop(context);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LeaveView(user: user),
                            ),
                          );
                        },
                      ),
                    SectionHeader(title: l.drawerSession),
                    const SizedBox(height: AppSpacing.sm),
                    _SignOutRow(),
                    const SizedBox(height: AppSpacing.md),
                    SectionHeader(title: l.drawerLanguage),
                    const SizedBox(height: AppSpacing.sm),
                    ListTile(
                      leading: const Icon(Icons.language),
                      title: Text(l.drawerChooseLanguage),
                      trailing: DropdownButton<Locale>(
                        value: MyApp.of(context) ?? const Locale('ar'),
                        items: const [
                          DropdownMenuItem(
                            value: Locale('ar'),
                            child: Text('العربية'),
                          ),
                          DropdownMenuItem(
                            value: Locale('en'),
                            child: Text('English'),
                          ),
                        ],
                        onChanged: (locale) {
                          if (locale != null) {
                            MyApp.setLocale(context, locale);
                            Navigator.pop(context);
                          }
                        },
                      ),
                    ),
                    // Phase 2 visibility gate: hidden with the workspace, code stays.
                    if (FeatureFlags.fullWorkspace) ...[
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          Expanded(
                            child: SectionHeader(title: l.drawerChatGroups),
                          ),
                          if (canCreate)
                            IconButton(
                              tooltip: l.drawerNewGroup,
                              onPressed: () => _showCreateGroupSheet(context),
                              icon: const Icon(
                                Icons.add_circle_outline_rounded,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      BlocBuilder<GroupsCubit, GroupsState>(
                        builder: (context, state) {
                          if (state is GroupsLoading) {
                            return const Padding(
                              padding: EdgeInsets.all(AppSpacing.xxl),
                              child: Center(child: CircularProgressIndicator()),
                            );
                          }
                          if (state is GroupsError) {
                            return Padding(
                              padding: const EdgeInsets.all(AppSpacing.lg),
                              child: Text(
                                state.message,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            );
                          }
                          if (state is GroupsLoaded) {
                            if (state.channels.isEmpty) {
                              return AppEmptyState(
                                icon: Icons.forum_outlined,
                                title: l.drawerNoGroups,
                                hint: canCreate ? l.drawerNoGroupsHint : null,
                              );
                            }
                            return Column(
                              children: state.channels.map((channel) {
                                return Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: AppSpacing.sm,
                                  ),
                                  child: _DrawerChannelTile(
                                    channel: channel,
                                    user: user,
                                  ),
                                );
                              }).toList(),
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  l.drawerVersion,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Identity block — avatar initial, connectivity, role chips.
///
/// The dot/lab** connectivity is THIS device's network state, not chat
/// presence. Showing `UserModel.isOnline` here (a Firestore presence flag
/// written from app lifecycle, and stale for one's own account) told the
/// signed-in user "Offline" on a perfectly connected phone.
class _DrawerHeader extends StatefulWidget {
  final UserModel user;
  const _DrawerHeader({required this.user});

  @override
  State<_DrawerHeader> createState() => _DrawerHeaderState();
}

class _DrawerHeaderState extends State<_DrawerHeader> {
  bool _connected = true;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  @override
  void initState() {
    super.initState();
    try {
      _sub = Connectivity().onConnectivityChanged.listen((results) {
        if (!mounted) return;
        setState(() => _connected = _hasConnection(results));
      });
      Connectivity()
          .checkConnectivity()
          .then((results) {
            if (!mounted) return;
            setState(() => _connected = _hasConnection(results));
          })
          .catchError((_) {});
    } catch (_) {
      // Never break the drawer over a status badge.
    }
  }

  /// `none` means genuinely offline; any other transport counts as usable
  /// (connectivity_plus reports transports, not reachability).
  static bool _hasConnection(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return !results.every((r) => r == ConnectivityResult.none);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final status = AppStatusColors.of(context);
    final l = AppLocalizations.of(context)!;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Stack(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                alignment: Alignment.center,
                child: Text(
                  user.name.isNotEmpty ? user.name[0].toUpperCase() : 'U',
                  style: text.headlineSmall?.copyWith(color: scheme.primary),
                ),
              ),
              Positioned(
                right: 2,
                bottom: 2,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: _connected ? status.success : scheme.outline,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: scheme.surfaceContainerLow,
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
                Text(user.name, style: text.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _connected ? l.commonOnline : l.commonOffline,
                  style: text.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (user.email.isNotEmpty) StatusBadge.neutral(user.email),
                    if (user.department.isNotEmpty)
                      StatusBadge.neutral(user.department),
                    if (user.title.isNotEmpty) StatusBadge.neutral(user.title),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ledger navigation row — hairline-separated, chevron-terminated.
class _NavRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _NavRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.md,
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(icon, color: scheme.primary, size: 20),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: text.titleMedium),
                    const SizedBox(height: 2),
                    Text(subtitle, style: text.bodySmall),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignOutRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () async {
          // P1: drop the cached offline session (best-effort; sign-out
          // itself is never blocked by a cache failure). Queued rows stay
          // owner-isolated in SQLite and can only sync under the same uid.
          try {
            await OfflineBootstrapService().clearSession();
          } catch (_) {
            // Sign-out proceeds regardless.
          }
          await FirebaseAuth.instance.signOut();
          if (!context.mounted) return;
          Navigator.pushNamedAndRemoveUntil(
            context,
            RouteName.login,
            (route) => false,
          );
        },
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.md,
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
                      l.signOut,
                      style: text.titleMedium?.copyWith(color: scheme.error),
                    ),
                    const SizedBox(height: 2),
                    Text(l.drawerSignOutSubtitle, style: text.bodySmall),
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

class _DrawerChannelTile extends StatelessWidget {
  final ChannelModel channel;
  final UserModel user;

  const _DrawerChannelTile({required this.channel, required this.user});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final chatService = ChatService();
    final l = AppLocalizations.of(context)!;
    return StreamBuilder<List<UserModel>>(
      stream: chatService.watchUsersByIds(channel.memberIds),
      builder: (context, snapshot) {
        final members = snapshot.data ?? const <UserModel>[];
        final onlineCount = members.where((member) => member.isOnline).length;

        return StreamBuilder<int>(
          stream: chatService.watchUnreadCount(channel.id, user.uid),
          builder: (context, unreadSnapshot) {
            final unreadCount = unreadSnapshot.data ?? 0;
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          GroupDetailView(channel: channel, user: user),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      _ChannelAvatar(name: channel.name),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              channel.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              channel.lastMessage?.trim().isNotEmpty == true
                                  ? channel.lastMessage!
                                  : l.chatMemberSummary(
                                      '$onlineCount',
                                      '${channel.memberIds.length}',
                                    ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (unreadCount > 0)
                        Container(
                          constraints: const BoxConstraints(minWidth: 22),
                          height: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          decoration: BoxDecoration(
                            color: scheme.error,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Center(
                            child: Text(
                              unreadCount > 99 ? '99+' : '$unreadCount',
                              style: text.labelSmall?.copyWith(
                                color: scheme.onError,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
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
}

class _ChannelAvatar extends StatelessWidget {
  final String name;
  const _ChannelAvatar({required this.name});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      alignment: Alignment.center,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '#',
        style: text.titleLarge?.copyWith(color: scheme.primary),
      ),
    );
  }
}

void _showCreateGroupSheet(BuildContext context) {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  final cubit = context.read<GroupsCubit>();
  final scheme = Theme.of(context).colorScheme;
  final text = Theme.of(context).textTheme;
  final l = AppLocalizations.of(context)!;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.lg,
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom + AppSpacing.xl,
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
          Text(l.chatNewGroupTitle, style: text.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(
            l.chatNewGroupSubtitle,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: nameCtrl,
            decoration: InputDecoration(labelText: l.chatGroupName),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: descCtrl,
            maxLines: 2,
            decoration: InputDecoration(labelText: l.chatGroupDescription),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              cubit.createChannel(
                name: name,
                description: descCtrl.text.trim(),
              );
              Navigator.pop(sheetContext);
            },
            child: Text(l.chatCreateGroup),
          ),
        ],
      ),
    ),
  );
}

/// The signed-in user's own profile, live. A single-document read (not a
/// list query), so the company rules allow it for every role.
Stream<List<UserModel>> _watchSelf(String uid) => FirebaseFirestore.instance
    .collection(AppConstants.usersCollection)
    .doc(uid)
    .snapshots()
    .map((d) => d.exists ? [UserModel.fromFirestore(d)] : const <UserModel>[]);

/// Which company the app is working in right now.
class _CompanyChip extends StatelessWidget {
  const _CompanyChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Row(
        children: [
          Icon(
            Icons.business_rounded,
            size: 18,
            color: scheme.onPrimaryContainer,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              name,
              key: const Key('drawerCompanyName'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Company rows of the drawer: "switch company" for anyone who works in
/// more than one company (and the owner), "companies" for the owner only.
/// Hidden offline: both destinations need live server data.
class CompanyDrawerSection extends StatelessWidget {
  final UserModel user;
  final bool offlineMode;

  const CompanyDrawerSection({
    super.key,
    required this.user,
    this.offlineMode = false,
  });

  @override
  Widget build(BuildContext context) {
    if (offlineMode || !user.canSwitchCompany) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: user.isOwner ? 'المالك' : 'شركاتك'),
        const SizedBox(height: AppSpacing.sm),
        _NavRow(
          icon: Icons.swap_horiz_rounded,
          title: 'تبديل الشركة',
          subtitle: 'اختار شركة تانية تشتغل عليها',
          onTap: () {
            Navigator.pop(context);
            Navigator.pushNamed(
              context,
              RouteName.companyPicker,
              arguments: user,
            );
          },
        ),
        if (user.isOwner)
          _NavRow(
            icon: Icons.business_rounded,
            title: 'الشركات',
            subtitle: 'إضافة شركة وإدارة أدمنز كل شركة',
            onTap: () {
              Navigator.pop(context);
              Navigator.pushNamed(
                context,
                RouteName.companiesAdmin,
                arguments: user,
              );
            },
          ),
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}
