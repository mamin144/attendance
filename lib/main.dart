import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:attendance/core/database/database_factory.dart';
import 'package:attendance/core/firebase/firebase_emulator_config.dart';
import 'package:attendance/core/routes/app_router.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/update/app_update_gate.dart';
import 'package:attendance/core/update/client_build.dart';
import 'package:attendance/features/dev_tools/location_probe/probe_gate.dart';
import 'package:attendance/l10n/app_localizations.dart';

import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Platform database factory: Web installs the SQLite/WASM-over-IndexedDB
  // factory so offline attendance SQL runs unchanged in the browser. It
  // must complete before the first OfflineDatabase.open(). Native targets
  // keep the default (native SQLite) factory.
  try {
    await initDatabaseFactory();
  } catch (e) {
    // Non-fatal by design: eligibility/persistence failures surface later
    // through the existing offline deny reasons, never as a hard crash.
    debugPrint("Database factory init error: $e");
  }

  // Installed build number, stamped on attendance writes so the rules can
  // enforce system/app_version.minimumBuild (see ClientBuild). Never throws;
  // falls back to AppConstants.appBuildNumber.
  await ClientBuild.init();

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    // Opt-in only: `--dart-define=USE_FIREBASE_EMULATOR=true` routes default
    // Auth/Firestore to local emulators for isolated manual testing. When the
    // define is absent/false, production behavior remains unchanged.
    await configureDefaultFirebaseEmulatorsIfEnabled();
  } catch (e) {
    print("Firebase error: $e");
  }

  if (!kUseFirebaseEmulator) {
    // App Check attestation: release builds prove a genuine app instance via
    // Play Integrity (Android) / DeviceCheck (Apple); debug builds use the
    // debug provider (register its console token to test with enforcement).
    // Activation failure must never block startup: with enforcement OFF in
    // the Firebase console (current state) every request works regardless,
    // so this is strictly additive until enforcement is deliberately enabled.
    try {
      await FirebaseAppCheck.instance.activate(
        androidProvider: kReleaseMode
            ? AndroidProvider.playIntegrity
            : AndroidProvider.debug,
        appleProvider: kReleaseMode
            ? AppleProvider.deviceCheck
            : AppleProvider.debug,
      );
    } catch (e) {
      print("App Check activation failed (non-fatal): $e");
    }
  }
  // Explicit emulator mode (`--dart-define=USE_FIREBASE_EMULATOR=true`):
  // skip App Check activation entirely for isolated manual testing.
  // No debug token is requested and Firebase Console/App Check enforcement
  // are not modified. Production behavior above remains unchanged.

  runApp(
    ScreenUtilInit(
      // Single central design size (375x812 logical); structural layout
      // uses AppBreakpoints, never scaled pixels.
      designSize: const Size(375, 812),
      // Scale text with the smaller axis but keep honoring the system
      // text scaler for accessibility.
      minTextAdapt: true,
      // Correct metrics in split-screen / foldables.
      splitScreenMode: true,
      useInheritedMediaQuery: true,
      builder: (_, _) => const MyApp(),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  /// Change the app locale from anywhere in the widget tree.
  /// Example: `MyApp.setLocale(context, const Locale('en'))`
  static void setLocale(BuildContext context, Locale locale) {
    final state = context.findAncestorStateOfType<_MyAppState>();
    state?.setLocale(locale);
  }

  /// Read the current app locale.
  static Locale? of(BuildContext context) =>
      context.findAncestorStateOfType<_MyAppState>()?._locale;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  Locale _locale = const Locale('ar');

  /// Re-checks the mandatory-update policy whenever the session changes.
  ///
  /// The policy document is readable only by a signed-in user (the live
  /// ruleset allows `system/{docId}` reads for `isSignedIn()`), so a cold-start
  /// read before login legitimately fails. This stream is the second, cheap
  /// chance: it fires once on sign-in and once on sign-out, never in a loop.
  Stream<void>? _authRefresh;

  @override
  void initState() {
    super.initState();
    try {
      _authRefresh = FirebaseAuth.instance.authStateChanges().map<void>((_) {});
    } catch (_) {
      // Firebase not initialised: the startup policy read still runs.
      _authRefresh = null;
    }
  }

  void setLocale(Locale locale) {
    setState(() => _locale = locale);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: AppRouter.navigatorKey,
      // Mandatory-update enforcement. The gate sits above the navigator so it
      // can push exactly one blocking screen over whatever the employee was
      // doing, without tearing down cubits, the offline database or pending
      // attendance records — and without logging anyone out.
      builder: (context, child) => AppUpdateGate(
        navigatorKey: AppRouter.navigatorKey,
        refresh: _authRefresh,
        child: child ?? const SizedBox.shrink(),
      ),
      // App title — left hardcoded so it works before localizations
      // initialize on a cold start (AppLocalizations.of(context) is null
      // on the first build; using '!' here caused a white screen).
      title: 'Attendance',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: _locale,
      onGenerateRoute: AppRouter.OnGenerateRoute,
      // Session restoration first: every cold start (including a web
      // refresh) passes the AuthGate, which waits for Firebase Auth to
      // finish restoring and re-validates profile + device binding
      // before any shell entry. A stale or revoked session can no
      // longer be dumped silently onto the login form.
      //
      // Debug builds only: `--dart-define=ATT_PROBE_BOOT=true` boots straight
      // into the debug Location Probe so it can be measured without an
      // employee account. The switch is constant-false in release.
      initialRoute: LocationProbeGate.bootDirectly
          ? RouteName.devLocationProbe
          : RouteName.authGate,
      showPerformanceOverlay: false,
    );
  }
}
