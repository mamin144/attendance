import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:attendance/core/theme/app_colors.dart';
import 'package:attendance/core/update/app_update_detector.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/app_update_policy.dart';
import 'package:attendance/core/update/app_update_service.dart';
import 'package:attendance/core/update/shorebird_patch.dart';
import 'package:attendance/l10n/app_localizations.dart';

/// Route name of the blocking screen, used by tests and by the gate itself.
const String kAppUpdateRouteName = '/app-update-required';

typedef AppUpdatePolicyLoader = Future<AppUpdatePolicy?> Function();
typedef AppVersionLoader = Future<AppVersion> Function();
typedef AppUpdateLauncher = Future<bool> Function(Uri uri);
typedef AppPatchDownloader = Future<PatchDownloadResult> Function();

/// Sits above the [Navigator] (via `MaterialApp.builder`) and enforces
/// "this build must be replaced".
///
/// Two independent triggers (plus a re-check request — see
/// [AppUpdateSignal.requestRecheck] — raised when the server refuses a
/// write, which only re-reads the policy document and never blocks by
/// itself):
///
/// 1. **Error signature** — a rejected request bubbles up through
///    `friendlyErrorMessage()`, which pushes an [AppUpdateSignal]. This path
///    always blocks: the authority already said no.
/// 2. **Policy document** — `system/app_version` is read at startup and on
///    app resume. It blocks only when it carries a comparable version floor
///    that the installed build fails *and* `forceUpdate` is not explicitly
///    false.
///
/// The block is a pushed route, not a replacement of [child]. Everything
/// underneath — cubits, the offline database, pending attendance records —
/// stays alive and untouched, and the employee is never logged out.
class AppUpdateGate extends StatefulWidget {
  const AppUpdateGate({
    super.key,
    required this.child,
    this.navigatorKey,
    this.loadPolicy,
    this.loadVersion,
    this.refresh,
    this.launchUpdate,
    this.downloadPatch,
  });

  /// The app's navigator, i.e. `MaterialApp.builder`'s child.
  final Widget child;

  /// Key of the app navigator. Needed because this widget sits *above* it and
  /// therefore cannot reach it through `Navigator.of(context)`.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Injectable readers (tests replace these; production uses Firestore and
  /// `PackageInfo`).
  final AppUpdatePolicyLoader? loadPolicy;
  final AppVersionLoader? loadVersion;

  /// Emits whenever the app becomes visible again (resume, sign-in) so the
  /// policy is re-read without any polling and without an infinite retry loop.
  final Stream<void>? refresh;

  /// Injectable URL opener (tests must not hit the url_launcher channel).
  final AppUpdateLauncher? launchUpdate;

  /// Injectable Shorebird patch downloader (tests must not hit the updater).
  final AppPatchDownloader? downloadPatch;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> {
  final AppUpdateManager _manager = AppUpdateManager();
  final AppUpdateService _service = AppUpdateService();

  /// Latest policy payload to present while blocked. Kept in sync with
  /// successful blocking reports so the already-presented route can rebuild
  /// without being replaced.
  final ValueNotifier<AppUpdatePolicy?> _presentedPolicy =
      ValueNotifier<AppUpdatePolicy?>(null);

  StreamSubscription<void>? _refreshSub;
  PageRoute<void>? _route;
  AppVersion? _version;
  bool _checking = false;

  /// A refresh/resume event arrived while a policy check was already running.
  /// Coalesced into a single follow-up check after the active check completes.
  bool _refreshPending = false;

  /// True when the block came from a rejected request rather than from the
  /// policy document. Such a block is never cleared by a policy re-check:
  /// the server already refused this build.
  bool _blockedBySignature = false;

  @override
  void initState() {
    super.initState();
    AppUpdateSignal.attach(_onSignal);
    AppUpdateSignal.attachRecheck(_onRefreshRequested);
    _manager.addListener(_onManagerChanged);

    final refresh = widget.refresh;
    if (refresh != null) {
      _refreshSub = refresh.listen(
        (_) => _onRefreshRequested(),
        onError: (Object _) {
          // A broken refresh stream must not break the gate.
        },
      );
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkPolicy();
    });
  }

  @override
  void dispose() {
    _refreshPending = false;
    AppUpdateSignal.detach(_onSignal);
    AppUpdateSignal.detachRecheck(_onRefreshRequested);
    _manager.removeListener(_onManagerChanged);
    _manager.dispose();
    _presentedPolicy.dispose();
    _refreshSub?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- triggers

  void _onSignal(AppUpdatePolicy? policy) {
    if (!mounted) return;
    _blockedBySignature = true;
    if (policy != null) {
      _presentedPolicy.value = _presentedPolicy.value?.mergedWith(policy) ?? policy;
    }
    _manager.report(policy);
  }

  void _onRefreshRequested() {
    if (!mounted) return;
    if (_checking) {
      _refreshPending = true;
      return;
    }
    unawaited(_checkPolicy());
  }

  Future<void> _checkPolicy() async {
    if (_checking) return;
    _checking = true;
    try {
      final version = await _loadVersion();
      final policy = await (widget.loadPolicy ?? _service.loadPolicy)();
      if (!mounted || version == null) return;
      if (AppUpdateDetector.policyBlocks(policy, version)) {
        _presentedPolicy.value = policy;
        _manager.report(policy);
        return;
      }
      // A successfully loaded, non-blocking policy may release a policy-driven
      // block. A null/absent policy or a failed read must not clear an active
      // block (thrown reads are caught below).
      if (policy != null && _manager.isBlocked && !_blockedBySignature) {
        _presentedPolicy.value = null;
        _manager.clear();
      }
    } catch (_) {
      // A policy read must never block a working build.
    } finally {
      _checking = false;
      if (mounted && _refreshPending) {
        _refreshPending = false;
        unawaited(_checkPolicy());
      }
    }
  }

  Future<AppVersion?> _loadVersion() async {
    final cached = _version;
    if (cached != null) return cached;
    try {
      final version = await (widget.loadVersion ?? _service.currentVersion)();
      _version = version;
      return version;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------- route

  void _onManagerChanged() {
    if (!mounted) return;
    if (_manager.isBlocked) {
      _scheduleShow();
    } else {
      _removeRoute();
    }
  }

  void _scheduleShow({int attempt = 0}) {
    if (!mounted || !_manager.isBlocked || _route != null) return;

    final navigator = _resolveNavigator();
    final version = _version;
    if (navigator != null && version != null) {
      _pushRoute(navigator, version);
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_manager.isBlocked || _route != null) return;
      final resolvedNavigator = _resolveNavigator();
      if (resolvedNavigator == null) {
        // The navigator may not exist yet on the very first frame. Retry a
        // bounded number of frames, never forever.
        if (attempt < 10) _scheduleShow(attempt: attempt + 1);
        return;
      }
      final resolvedVersion = await _loadVersion();
      if (!mounted || !_manager.isBlocked || _route != null) return;
      _pushRoute(resolvedNavigator, resolvedVersion);
    });
  }

  void _pushRoute(NavigatorState navigator, AppVersion? version) {
    final launcher = widget.launchUpdate ?? _openExternal;
    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: kAppUpdateRouteName),
      opaque: true,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => AppUpdateRequiredView(
        policy: _manager.policy,
        manager: _manager,
        policyListenable: _presentedPolicy,
        currentVersion: version,
        onCheckAgain: _checkPolicy,
        launchUpdate: launcher,
        downloadPatch: widget.downloadPatch ?? ShorebirdPatch.download,
      ),
    );
    _route = route;
    try {
      navigator.push<void>(route).whenComplete(() {
        if (identical(_route, route)) _route = null;
        // Something other than the gate removed the screen while the block is
        // still active: put it back.
        if (mounted && _manager.isBlocked) _scheduleShow();
      });
    } catch (_) {
      _route = null;
    }
  }

  void _removeRoute() {
    final route = _route;
    if (route == null) return;
    _route = null;
    _presentedPolicy.value = null;
    try {
      _resolveNavigator()?.removeRoute(route);
    } catch (_) {
      // Already gone: nothing to release.
    }
  }

  NavigatorState? _resolveNavigator() {
    final keyed = widget.navigatorKey?.currentState;
    if (keyed != null) return keyed;
    return Navigator.maybeOf(context);
  }

  Future<bool> _openExternal(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The blocking screen itself.
///
/// Every label is localised when localisations are available and falls back to
/// English when they are not (`AppLocalizations.of(context)` really can be null
/// on early frames — that already caused a white screen once). Server-supplied
/// text, when present, wins over the built-in copy.
///
/// When [manager] is provided the view observes it so policy-dependent content
/// (title, message, release notes, required version/build, update URL) stays in
/// sync with the latest blocking policy without replacing the route.
///
/// Nothing raw is ever shown: no HTTP status, no JSON body, no exception text,
/// no endpoint name.
class AppUpdateRequiredView extends StatefulWidget {
  const AppUpdateRequiredView({
    super.key,
    this.policy,
    this.manager,
    this.policyListenable,
    this.currentVersion,
    this.onCheckAgain,
    this.launchUpdate,
    this.downloadPatch,
  });

  final AppUpdatePolicy? policy;

  /// Source of truth for the latest policy while blocked. When set, the view
  /// rebuilds on policy changes so the already-presented overlay stays current.
  final AppUpdateManager? manager;

  /// Latest presented blocking policy for the active route. Preferred over
  /// [manager] policy to reflect successful refresh payloads without replacing
  /// the route.
  final ValueListenable<AppUpdatePolicy?>? policyListenable;
  final AppVersion? currentVersion;
  final Future<void> Function()? onCheckAgain;
  final AppUpdateLauncher? launchUpdate;

  /// Used instead of [launchUpdate] when only a Shorebird patch is missing.
  final AppPatchDownloader? downloadPatch;

  @override
  State<AppUpdateRequiredView> createState() => _AppUpdateRequiredViewState();
}

class _AppUpdateRequiredViewState extends State<AppUpdateRequiredView> {
  bool _rechecking = false;

  /// Patch mode only: download in flight / finished.
  bool _downloadingPatch = false;
  PatchDownloadResult? _patchResult;

  /// The build is right; only a newer Shorebird patch is missing, so the
  /// fix is "close and reopen", not "install a new APK".
  bool get _patchMode {
    final policy = _effectivePolicy;
    final version = widget.currentVersion;
    return policy != null &&
        version != null &&
        widget.downloadPatch != null &&
        policy.requiresPatchOnly(version);
  }

  AppUpdatePolicy? get _effectivePolicy =>
      widget.policyListenable?.value ?? widget.manager?.policy ?? widget.policy;

  @override
  void initState() {
    super.initState();
    widget.manager?.addListener(_onPolicyChanged);
    widget.policyListenable?.addListener(_onPolicyChanged);
    // Start the download right away so most employees only need to reopen.
    if (_patchMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _downloadPatch();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppUpdateRequiredView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manager != widget.manager) {
      oldWidget.manager?.removeListener(_onPolicyChanged);
      widget.manager?.addListener(_onPolicyChanged);
    }
    if (oldWidget.policyListenable != widget.policyListenable) {
      oldWidget.policyListenable?.removeListener(_onPolicyChanged);
      widget.policyListenable?.addListener(_onPolicyChanged);
    }
  }

  @override
  void dispose() {
    widget.manager?.removeListener(_onPolicyChanged);
    widget.policyListenable?.removeListener(_onPolicyChanged);
    super.dispose();
  }

  void _onPolicyChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _checkAgain() async {
    final recheck = widget.onCheckAgain;
    if (recheck == null || _rechecking) return;
    setState(() => _rechecking = true);
    try {
      await recheck();
    } catch (_) {
      // Keep the screen; a failed re-check changes nothing.
    }
    if (!mounted) return;
    setState(() => _rechecking = false);
  }

  Future<void> _downloadPatch() async {
    final download = widget.downloadPatch;
    if (download == null || _downloadingPatch) return;
    setState(() {
      _downloadingPatch = true;
      _patchResult = null;
    });
    PatchDownloadResult result;
    try {
      result = await download();
    } catch (_) {
      result = PatchDownloadResult.failed;
    }
    if (!mounted) return;
    setState(() {
      _downloadingPatch = false;
      _patchResult = result;
    });
  }

  /// Opens the download link directly (external browser) and shows a
  /// localised notice when the OS refuses to handle the URL.
  ///
  /// `resolveUpdateUri` refuses non-https hosts and falls back to the stable
  /// App Distribution portal, so a bad policy payload can never launch
  /// anything arbitrary.
  Future<void> _updateNow() async {
    final launch = widget.launchUpdate;
    if (launch == null || _rechecking) return;
    final uri = resolveUpdateUri(_effectivePolicy?.updateUrl);
    final opened = await launch(uri);
    if (!mounted) return;
    if (!opened) {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            l10n?.updateOpenFailed ??
                'Could not open the update link. Try again, or ask your '
                    'administrator for the latest build.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = AppLocalizations.of(context);
    final policy = _effectivePolicy;

    final patchMode = _patchMode;
    final patchReady = _patchResult == PatchDownloadResult.restartRequired;
    final patchFailed = _patchResult != null && !patchReady;
    final title = patchMode
        ? (l10n?.updatePatchTitle ?? 'Update ready')
        : (policy?.title ?? l10n?.updateRequiredTitle ?? 'Update required');
    final body = patchMode
        ? (patchReady
            ? (l10n?.updatePatchReadyBody ??
                'The update is downloaded. Close the app completely, then '
                    'open it again to continue.')
            : patchFailed
                ? (l10n?.updatePatchFailedBody ??
                    'The update could not be downloaded. Check your '
                        'internet connection and try again.')
                : (l10n?.updatePatchDownloadingBody ??
                    'Downloading a required update. This only takes a '
                        'moment.'))
        : (policy?.message ??
            l10n?.updateRequiredBody ??
            'This version of the app is no longer supported. '
                'Install the latest version to continue.');
    final checkLabel = l10n?.updateCheckAgain ?? 'Check again';

    final secondary = isDark
        ? AppColors.darkTextSecondary
        : AppColors.textSecondary;
    final border = isDark ? AppColors.darkBorder : AppColors.border;
    final surfaceMuted =
        isDark ? AppColors.darkSurfaceMuted : AppColors.surfaceMuted;

    final currentVersion = widget.currentVersion;
    final requiredLabel = _requiredLabel(l10n, policy);
    final currentLabel = currentVersion == null
        ? null
        : (l10n?.updateCurrentVersion(currentVersion.name) ??
            'Current version: ${currentVersion.name}');

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor:
            isDark ? AppColors.darkScaffoldBackground : AppColors.scaffoldBackground,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.darkPrimarySoft
                              : AppColors.primarySoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.system_update_alt_rounded,
                          size: 36,
                          color: isDark
                              ? AppColors.darkPrimary
                              : AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      body,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: secondary,
                        height: 1.6,
                      ),
                    ),
                    if (policy?.releaseNotes != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: surfaceMuted,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Text(
                          policy!.releaseNotes!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: secondary,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                    if (currentLabel != null || requiredLabel != null) ...[
                      const SizedBox(height: 20),
                      if (currentLabel != null)
                        Text(
                          currentLabel,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: isDark
                                ? AppColors.darkTextMuted
                                : AppColors.textMuted,
                          ),
                        ),
                      if (requiredLabel != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            requiredLabel,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: isDark
                                  ? AppColors.darkTextMuted
                                  : AppColors.textMuted,
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 28),
                    if (patchMode)
                      FilledButton.icon(
                        onPressed: _downloadingPatch || patchReady
                            ? null
                            : _downloadPatch,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        icon: _downloadingPatch
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(patchReady
                                ? Icons.restart_alt_rounded
                                : Icons.download_rounded),
                        label: Text(patchReady
                            ? (l10n?.updatePatchReopen ??
                                'Close and reopen the app')
                            : (l10n?.updateNow ?? 'Update now')),
                      )
                    else
                      FilledButton.icon(
                        onPressed: _rechecking ? null : _updateNow,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        icon: const Icon(Icons.download_rounded),
                        label: Text(l10n?.updateNow ?? 'Update now'),
                      ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _rechecking ? null : _checkAgain,
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: _rechecking
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(checkLabel),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? _requiredLabel(AppLocalizations? l10n, AppUpdatePolicy? policy) {
    if (policy == null) return null;
    final version = policy.displayRequiredVersion;
    final build = policy.displayRequiredBuild;
    final text = version ?? (build == null ? null : '($build)');
    if (text == null) return null;
    return l10n?.updateRequiredVersion(text) ?? 'Required version: $text';
  }
}
