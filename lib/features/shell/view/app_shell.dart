import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/view/binding_invalidation_watcher.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/features/attendance/view/attendance_tab.dart';
import 'package:attendance/features/chat/cubit/groups_cubit.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/feed/view/feed_tab.dart';
import 'package:attendance/features/profile/view/profile_tab.dart';
import 'package:attendance/features/tasks/view/tasks_tab.dart';
import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:attendance/features/shell/view/widgets/drawer_widgets.dart';
import 'package:attendance/features/shell/view/widgets/offline_banner.dart';
import 'package:attendance/core/theme/app_breakpoints.dart';
import 'package:attendance/core/theme/app_motion.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';

class AppShell extends StatefulWidget {
  final UserModel user;

  /// True only for the restricted offline entry path: shows the offline
  /// indicator and hides every destination that needs live server data.
  /// Defaults to false so existing online navigation is unchanged.
  final bool offlineMode;

  /// Test seam mirroring [AttendanceTab]: injected in widget tests so
  /// the shell never touches real GPS/Firestore there. Production
  /// passes nothing (the tab builds its own cubit as before).
  final AttendanceCubit? attendanceCubit;

  const AppShell({
    super.key,
    required this.user,
    this.offlineMode = false,
    this.attendanceCubit,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  int _index = 0;
  late final AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;
  final _chatService = ChatService();

  /// Live connectivity for the restricted-mode shell.
  ///
  /// [AppShell.offlineMode] is fixed at navigation time, so a user who
  /// entered offline stayed in LIMITED ACCESS forever — the drawer never
  /// came back even after the network returned. The restriction now
  /// follows the actual connection, and the navigation flag only acts as
  /// the initial value.
  bool _connected = true;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  static bool _hasConnection(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return !results.every((r) => r == ConnectivityResult.none);
  }

  /// True when destinations needing live server data must stay hidden.
  bool get _restricted => widget.offlineMode && !_connected;

  static const _navItems = [
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Home'),
    _NavItem(Icons.task_alt_outlined, Icons.task_alt_rounded, 'Tasks'),
    _NavItem(
      Icons.location_on_outlined,
      Icons.location_on_rounded,
      'Attendance',
    ),
    _NavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Profile'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fadeCtrl = AnimationController(vsync: this, duration: AppMotion.standard);
    // CurveTween instead of CurvedAnimation (see login_view note): the
    // wrapper object previously outlived disposal and tracked as a leak.
    _fadeAnim = CurveTween(curve: Curves.easeOut).animate(_fadeCtrl);
    _fadeCtrl.forward();
    // Phase 2: presence tracking belongs to the chat workspace, which is
    // hidden. Only run it with the full workspace to avoid stray writes.
    if (FeatureFlags.fullWorkspace) {
      _chatService.setUserPresence(userId: widget.user.uid, isOnline: true);
    }
    // Keep the restricted shell in step with the real connection so the
    // drawer and banner heal themselves the moment the network returns.
    if (widget.offlineMode) {
      _connected = false;
      try {
        Connectivity().checkConnectivity().then((results) {
          if (mounted) setState(() => _connected = _hasConnection(results));
        }).catchError((_) {});
        _connectivitySub = Connectivity().onConnectivityChanged.listen(
          (results) {
            if (!mounted) return;
            final online = _hasConnection(results);
            // Restoring the connection deserves a one-shot sync attempt.
            setState(() => _connected = online);
            if (online) _syncAfterRestoring();
          },
          onError: (_) {},
        );
      } catch (_) {
        // Never break the shell over a status signal.
      }
    }
  }

  /// Best-effort reconnect sync. Failures are invisible by design: the
  /// engine retries on its own schedule and the user sees the queue
  /// banner either way.
  Future<void> _syncAfterRestoring() async {
    try {
      final attendance = context.read<AttendanceCubit>();
      await attendance.syncNow();
    } catch (_) {
      // Sync stays best-effort.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (FeatureFlags.fullWorkspace) {
      _chatService.setUserPresence(userId: widget.user.uid, isOnline: false);
    }
    _fadeCtrl.dispose();
    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!FeatureFlags.fullWorkspace) return;
    final isOnline = state == AppLifecycleState.resumed;
    _chatService.setUserPresence(userId: widget.user.uid, isOnline: isOnline);
  }

  void _onTabTap(int i) {
    if (i == _index) return;
    HapticFeedback.selectionClick();
    _fadeCtrl.reverse().then((_) {
      if (!mounted) return;
      setState(() => _index = i);
      _fadeCtrl.forward();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Phase 2 visibility gate: attendance-focused shell. Every hidden
    // feature stays implemented and referenced (imports stay used);
    // flipping FeatureFlags.fullWorkspace restores the full workspace.
    final tabs = [
      if (FeatureFlags.fullWorkspace) FeedTab(user: widget.user),
      if (FeatureFlags.fullWorkspace) TasksTab(user: widget.user),
      AttendanceTab(user: widget.user, attendanceCubit: widget.attendanceCubit),
      if (FeatureFlags.fullWorkspace) ProfileTab(user: widget.user),
    ];
    // Phase 2: single Attendance entry when the workspace is gated.
    final items = FeatureFlags.fullWorkspace ? _navItems : [_navItems[2]];
    final titles = [
      if (FeatureFlags.fullWorkspace) ...['Home', 'Tasks'],
      'Attendance',
      if (FeatureFlags.fullWorkspace) 'Profile',
    ];

    Widget shell(BuildContext ctx) {
      final scheme = Theme.of(context).colorScheme;
      final breakpoint = AppBreakpoints.of(context);
      return PopScope(
        canPop: false,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness:
                Theme.of(context).brightness == Brightness.dark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: Scaffold(
            backgroundColor: scheme.surface,
            appBar: AppBar(title: Text(titles[_index])),
            drawer: buildDrawer(
              ctx,
              widget.user,
              offlineMode: _restricted,
            ),
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_restricted) const OfflineModeBanner(),
                  Expanded(
                    child: breakpoint.isExpanded
                        ? Row(
                            children: [
                              _AdaptiveRail(
                                items: items,
                                index: _index,
                                onTap: _onTabTap,
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 0.8,
                                color: scheme.outline,
                              ),
                              Expanded(
                                child: FadeTransition(
                                  opacity: _fadeAnim,
                                  child: tabs[_index],
                                ),
                              ),
                            ],
                          )
                        : FadeTransition(
                            opacity: _fadeAnim,
                            child: tabs[_index],
                          ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: breakpoint.isExpanded
                ? null
                : _AdaptiveBar(items: items, index: _index, onTap: _onTabTap),
          ),
        ),
      );
    }

    // The chat listener only serves the hidden chat section; skip the
    // provider (and its realtime subscription) with the gated shell.
    // Phase 2.1 single-session guard wraps every shell variant: the
    // moment the user's own profile document shows the binding moved
    // away from this device (admin unbind / rebind elsewhere), the
    // watcher signs the device out locally and returns to login. It is
    // passive while its inputs are unavailable (tests, no identity),
    // so existing behavior is unchanged until a real mismatch arrives.
    Widget guarded(BuildContext ctx) => BindingInvalidationWatcher(
      user: widget.user,
      child: shell(ctx),
    );

    if (!FeatureFlags.fullWorkspace) return guarded(context);
    return BlocProvider(
      create: (_) =>
          GroupsCubit(service: ChatService(), userId: widget.user.uid),
      child: Builder(builder: (ctx) => guarded(ctx)),
    );
  }
}

/// Bottom bar (compact/medium) — hairline top rule, no floating shadow.
class _AdaptiveBar extends StatelessWidget {
  final List<_NavItem> items;
  final int index;
  final void Function(int) onTap;

  const _AdaptiveBar({
    required this.items,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outline, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: List.generate(items.length, (i) {
              return Expanded(
                child: _NavBarItem(
                  item: items[i],
                  isSelected: index == i,
                  onTap: () => onTap(i),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Side rail (expanded) — same destinations, persistent contextual chrome.
class _AdaptiveRail extends StatelessWidget {
  final List<_NavItem> items;
  final int index;
  final void Function(int) onTap;

  const _AdaptiveRail({
    required this.items,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return NavigationRail(
      backgroundColor: scheme.surface,
      selectedIndex: index,
      onDestinationSelected: onTap,
      labelType: NavigationRailLabelType.all,
      groupAlignment: 0,
      destinations: [
        for (final item in items)
          NavigationRailDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.activeIcon),
            label: Text(item.label),
          ),
      ],
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const _NavItem(this.icon, this.activeIcon, this.label);
}

class _NavBarItem extends StatefulWidget {
  final _NavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavBarItem({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_NavBarItem> createState() => _NavBarItemState();
}

class _NavBarItemState extends State<_NavBarItem>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: AppMotion.micro);
    _scale = Tween(
      begin: 1.0,
      end: 0.88,
    ).animate(
      // CurveTween: no disposable CurvedAnimation wrapper (see login_view).
      CurveTween(curve: Curves.easeOut).animate(_ctrl),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.primary;
    final muted = scheme.onSurfaceVariant;

    return Semantics(
      selected: widget.isSelected,
      button: true,
      label: widget.item.label,
      child: GestureDetector(
        onTapDown: (_) => _ctrl.forward(),
        onTapUp: (_) {
          _ctrl.reverse();
          widget.onTap();
        },
        onTapCancel: () => _ctrl.reverse(),
        behavior: HitTestBehavior.opaque,
        child: ScaleTransition(
          scale: _scale,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: AppMotion.micro,
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: widget.isSelected
                      ? color.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(
                  widget.isSelected ? widget.item.activeIcon : widget.item.icon,
                  color: widget.isSelected ? color : muted,
                  size: 24,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              AnimatedDefaultTextStyle(
                duration: AppMotion.micro,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: widget.isSelected
                      ? FontWeight.w700
                      : FontWeight.w400,
                  color: widget.isSelected ? color : muted,
                ),
                child: Text(widget.item.label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
