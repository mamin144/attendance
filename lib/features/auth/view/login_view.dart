import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/company/company_session.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_motion.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/textFormField.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/l10n/app_localizations.dart';
import '../cubit/login_cubit.dart';

/// Sign-in — typographic brand block, ledger-flat form, no hero gradient.
///
/// Logic preserved: validation, cubit call, loading/error/success routing.
/// P1 additions (behavior-preserving when offline-ineligible):
/// - Single-shot offline startup check: eligible returning users go
///   straight to the restricted offline shell; everyone else stays here.
/// - On online LoginSuccess the minimal session snapshot + a bounded
///   site-cache refresh are recorded fire-and-forget (failures never
///   break login; they only defer offline eligibility).
/// - Cold-start online session restore ("remember me"): app kill +
///   reopen lands back in the full shell instead of the login form.
///   Offline devices keep the existing restricted-entry path.
class LoginView extends StatefulWidget {
  /// Test seam: injected bootstrap keeps widget tests off real
  /// SQLite/Firebase/device channels. Production passes nothing.
  final OfflineBootstrapService? bootstrap;

  /// Test seam: injected auth for the cold-start restore. Production
  /// passes nothing and uses the real Firebase-backed service.
  final AuthService? authService;

  /// Test seam: connectivity for the offline-shortcut gate. Production
  /// passes nothing and reads the real platform channel.
  final Future<bool> Function()? isConnected;

  const LoginView({
    super.key,
    this.bootstrap,
    this.authService,
    this.isConnected,
  });

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  /// "Remember me" — when on, Firebase keeps the session across app
  /// restarts (personal work phone). When off, nothing about this account
  /// is cached and the password is required every launch (shared/kiosk
  /// phone). The password itself is never stored by this app: the choice
  /// only selects Firebase Auth's own persistence mode.
  bool _rememberMe = true;

  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;

  /// Single-shot offline startup gate (see [OfflineStartupRunner]):
  /// repeated initState calls must never navigate twice.
  late final OfflineStartupRunner _startupRunner;

  OfflineBootstrapService get _bootstrap =>
      widget.bootstrap ?? OfflineBootstrapService();

  AuthService get _authService => widget.authService ?? AuthService();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.slow)
      ..forward();
    // CurveTween instead of CurvedAnimation: identical curve behavior, but a
    // lightweight transform that needs no dispose() — CurvedAnimation objects
    // left behind by initState leak-tracked as notDisposed.
    _fade = CurveTween(curve: Curves.easeOut).animate(_controller);
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(CurveTween(curve: Curves.easeOutCubic).animate(_controller));
    _startupRunner = OfflineStartupRunner(
      bootstrap: _bootstrap,
      // Only take the restricted offline path when the device is really
      // offline; otherwise a stale cached session would trap an online
      // user in LIMITED ACCESS on every cold start.
      isConnected:
          widget.isConnected ??
          (() => ConnectivityPlusProbe().hasUsableInterface()),
    );
    // Post-frame so navigation (if eligible) runs with a valid context,
    // exactly once per view lifetime.
    WidgetsBinding.instance.addPostFrameCallback((_) => _coldStart());
  }

  /// Cold-start resolution order:
  /// 1. Device ONLINE + user chose "remember me" (mirrored in the local
  ///    session row) + Firebase session still valid + account/binding
  ///    still valid -> straight into the full shell (online restore).
  ///    This is the app-kill/reopen fix: Android always persists the
  ///    Firebase token, so the missing piece was an explicit restore
  ///    path instead of always landing on the login form.
  /// 2. Otherwise -> the guarded offline-startup runner (offline
  ///    eligible users enter restricted mode; online users stay on
  ///    login exactly as before this fix).
  ///
  /// Restore is intentionally skipped while OFFLINE so an offline
  /// remembered user keeps today's restricted-entry behavior instead of
  /// silently entering the full shell with no live validation.
  Future<void> _coldStart() async {
    final isConnected =
        widget.isConnected ??
        (() => ConnectivityPlusProbe().hasUsableInterface());
    final online = await isConnected();
    if (online) {
      final remembered = await _bootstrap.rememberMeEnabled();
      if (remembered) {
        final restored = await _authService.restoreSession();
        if (restored != null) {
          if (!mounted) return;
          // Same company decision as the login form: employees enter
          // their company, the owner picks one, unlinked accounts leave.
          final CompanyResolution company;
          try {
            company = await context.read<LoginCubit>().resolveCompany(restored);
          } catch (_) {
            await _authService.signOut();
            return _offlineStartup();
          }
          if (!mounted) return;
          switch (company) {
            case CompanyReady():
              unawaited(_bootstrap.refreshSiteCache());
              Navigator.pushReplacementNamed(
                context,
                RouteName.appShell,
                // offlineMode:false => full shell; restores only happen
                // online, so no restricted-entry confinement is needed.
                arguments: AppShellArgs(user: restored),
              );
            case CompanyNeedsPicker():
              Navigator.pushReplacementNamed(
                context,
                RouteName.companyPicker,
                arguments: restored,
              );
            case CompanyUnlinked():
              await _authService.signOut();
              if (!mounted) return;
              showAppSnack(
                context,
                CompanySessionResolver.unlinkedMessage,
                kind: AppSnackKind.error,
              );
          }
          return;
        }
      }
    }
    // Fail-closed default for every non-restoring case: offline
    // eligibility check (which itself no-ops when online).
    await _offlineStartup();
  }

  /// Guarded offline entry: eligible returning users skip login and land
  /// in the restricted offline shell. Ineligible users stay on login
  /// with zero visible change (fail closed, no error noise: being
  /// online-first is the normal path and login proceeds as usual).
  Future<void> _offlineStartup() async {
    // onEligible navigates without awaiting (pushReplacement completes
    // only on pop; awaiting would dangle). runOnce itself resolves.
    await _startupRunner.runOnce(
      onEligible: (user) {
        if (!mounted) return;
        Navigator.pushReplacementNamed(
          context,
          RouteName.appShell,
          arguments: AppShellArgs(user: user, offlineMode: true),
        );
      },
    );
    // No follow-up: navigation either happened, or the login form below
    // remains the correct screen (online-first is the normal path).
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _submit(bool isLoading) {
    if (isLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    context.read<LoginCubit>().login(
      email: emailController.text.trim(),
      password: passwordController.text,
      rememberMe: _rememberMe,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return BlocListener<LoginCubit, LoginState>(
      listener: (context, state) {
        if (state is LoginError) {
          showAppSnack(context, state.message, kind: AppSnackKind.error);
        }
        if (state is LoginNeedsCompany) {
          // Owner: cache the session row now; the picker adds the company.
          unawaited(_bootstrap.recordLoginSession(state.user));
          Navigator.pushReplacementNamed(
            context,
            RouteName.companyPicker,
            arguments: state.user,
          );
        }
        if (state is LoginSuccess) {
          // P1: record the minimal session snapshot + refresh the site
          // cache fire-and-forget. Both are failure-safe by design
          // (bool/outcome results, never throws), so login navigation
          // below runs identically whether caching worked or not.
          final bootstrap = _bootstrap;
          unawaited(
            bootstrap.recordLoginSession(state.user, rememberMe: _rememberMe),
          );
          unawaited(bootstrap.refreshSiteCache());
          Navigator.pushReplacementNamed(
            context,
            RouteName.appShell,
            arguments: AppShellArgs(user: state.user),
          );
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, viewportConstraints) {
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  AppSpacing.md,
                  AppSpacing.xl,
                  AppSpacing.xxl,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: viewportConstraints.maxHeight - AppSpacing.xxxl,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: FadeTransition(
                        opacity: _fade,
                        child: SlideTransition(
                          position: _slide,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: AppSpacing.xxl),
                              _BrandBlock(),
                              const SizedBox(height: AppSpacing.xxxl),
                              Text(
                                AppLocalizations.of(context)!.welcomeBack,
                                style: text.displaySmall,
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                AppLocalizations.of(context)!.signInSubtitle,
                                style: text.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xxl),
                              Container(
                                padding: const EdgeInsets.all(AppSpacing.xl),
                                decoration: BoxDecoration(
                                  color: scheme.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.lg,
                                  ),
                                  border: Border.all(color: scheme.outline),
                                ),
                                child: AutofillGroup(
                                  child: Form(
                                    key: _formKey,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        CustomTextFormField(
                                          hintText: AppLocalizations.of(
                                            context,
                                          )!.loginEmailLabel,
                                          controller: emailController,
                                          keyboardType:
                                              TextInputType.emailAddress,
                                          autofillHints: const [
                                            AutofillHints.email,
                                          ],
                                          textInputAction: TextInputAction.next,
                                          prefixIcon: const Icon(
                                            Icons.alternate_email_rounded,
                                          ),
                                          validator: (value) {
                                            final v = value?.trim() ?? '';
                                            if (v.isEmpty) {
                                              return AppLocalizations.of(
                                                context,
                                              )!.authEmailRequired;
                                            }
                                            if (!RegExp(
                                              r'\S+@\S+\.\S+',
                                            ).hasMatch(v)) {
                                              return AppLocalizations.of(
                                                context,
                                              )!.authEmailInvalid;
                                            }
                                            return null;
                                          },
                                        ),
                                        const SizedBox(height: AppSpacing.md),
                                        CustomTextFormField(
                                          controller: passwordController,
                                          hintText: AppLocalizations.of(
                                            context,
                                          )!.loginPasswordHint,
                                          isPassword: true,
                                          autofillHints: const [
                                            AutofillHints.password,
                                          ],
                                          textInputAction: TextInputAction.done,
                                          onSubmitted: (_) => _submit(
                                            context.read<LoginCubit>().state
                                                is LoginLoading,
                                          ),
                                          prefixIcon: const Icon(
                                            Icons.lock_outline_rounded,
                                          ),
                                          validator: (value) {
                                            if (value == null ||
                                                value.isEmpty) {
                                              return AppLocalizations.of(
                                                context,
                                              )!.authPasswordRequired;
                                            }
                                            return null;
                                          },
                                        ),
                                        const SizedBox(height: AppSpacing.sm),
                                        _RememberMeRow(
                                          value: _rememberMe,
                                          enabled: !context
                                              .read<LoginCubit>()
                                              .state
                                              .isLoginInProgress,
                                          onChanged: (value) => setState(
                                            () => _rememberMe = value,
                                          ),
                                        ),
                                        const SizedBox(height: AppSpacing.sm),
                                        Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: TextButton(
                                            onPressed: () {},
                                            child: Text(
                                              AppLocalizations.of(
                                                context,
                                              )!.loginForgotPassword,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: AppSpacing.sm),
                                        BlocBuilder<LoginCubit, LoginState>(
                                          builder: (context, state) {
                                            final isLoading =
                                                state is LoginLoading;
                                            return FilledButton(
                                              onPressed: () =>
                                                  _submit(isLoading),
                                              child: isLoading
                                                  ? SizedBox(
                                                      width: 22,
                                                      height: 22,
                                                      child:
                                                          CircularProgressIndicator(
                                                            strokeWidth: 2.4,
                                                            color: scheme
                                                                .onPrimary,
                                                          ),
                                                    )
                                                  : Text(
                                                      AppLocalizations.of(
                                                        context,
                                                      )!.loginButton,
                                                    ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xxxl),
                              Center(
                                child: Text(
                                  AppLocalizations.of(
                                    context,
                                  )!.loginAccountsNote,
                                  style: text.bodySmall,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Typographic brand presence — check mark + wordmark, no stock icon box.
///
/// Company identity: `Attendance` (branding update). The mark
/// mirrors the launcher icon (check inside the attendance ring) using the
/// same primary/onPrimary tokens.
class _BrandBlock extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: scheme.primary,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.check, color: scheme.onPrimary, size: 28),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Attendance',
                style: text.labelMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Remember me" row: a labelled switch with a one-line explanation of
/// what it actually changes. No icon-only control, so its meaning is
/// readable by screen readers and needs no tooltip.
class _RememberMeRow extends StatelessWidget {
  const _RememberMeRow({
    required this.value,
    required this.onChanged,
    required this.enabled,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.rememberMe,
                style: text.bodyLarge,
              ),
              const SizedBox(height: 2),
              Text(
                value
                    ? 'Stay signed in on this phone.'
                    : 'Ask for the password every time.',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Switch(value: value, onChanged: enabled ? onChanged : null),
      ],
    );
  }
}
