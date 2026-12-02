import 'package:flutter/material.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';

/// Startup gate (initial route): waits for Firebase Auth to finish
/// restoring a persisted session, then re-validates profile + device
/// binding before ANY shell entry.
///
/// - No restored session            -> login form (normal path).
/// - Restored but offline           -> login form (its existing offline
///   startup check owns restricted entry, unchanged).
/// - Restored and fully valid       -> app shell directly (the web
///   refresh / Android cold start no longer dumps the user on login).
/// - Invalidated (admin unbind / rebound elsewhere / deactivated)
///                                  -> signed out + actionable message
///   + login form. A revoked binding is never silently re-claimed.
/// - Validation failure             -> login form with an explicit
///   message; the session is never trusted without full validation.
class AuthGateView extends StatefulWidget {
  /// Test seam: inject a fake [SessionRestorer] so widget tests never
  /// touch Firebase. Production passes nothing.
  final SessionRestorer? restorer;

  const AuthGateView({super.key, this.restorer});

  @override
  State<AuthGateView> createState() => _AuthGateViewState();
}

class _AuthGateViewState extends State<AuthGateView> {
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restore());
  }

  Future<void> _restore() async {
    final result =
        await (widget.restorer ??
                SessionRestorer(
                  // The owner's last pick on this device skips the picker.
                  resolveCompany: CompanySessionResolver(
                    rememberedOwnerCompany:
                        OfflineBootstrapService().rememberedCompanyFor,
                  ).resolve,
                ))
            .restore();
    if (!mounted || _navigated) return;
    _navigated = true;
    switch (result.verdict) {
      case SessionRestoreVerdict.restored:
        Navigator.pushReplacementNamed(
          context,
          RouteName.appShell,
          arguments: AppShellArgs(user: result.user!),
        );
      case SessionRestoreVerdict.needsCompany:
        Navigator.pushReplacementNamed(
          context,
          RouteName.companyPicker,
          arguments: result.user!,
        );
      case SessionRestoreVerdict.signedOut:
      case SessionRestoreVerdict.restoredOffline:
        _goLogin();
      case SessionRestoreVerdict.invalidated:
      case SessionRestoreVerdict.failed:
        showAppSnack(context, result.message!, kind: AppSnackKind.error);
        _goLogin();
    }
  }

  void _goLogin() {
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, RouteName.login);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.badge_outlined, size: 48, color: scheme.primary),
            const SizedBox(height: 16),
            Text('Attendance', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          ],
        ),
      ),
    );
  }
}
