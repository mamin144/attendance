import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/routes/route_name.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';

/// Pure invalidation decision over already-read values: does the fresh
/// binding value still authorize THIS device? Null (admin cleared the
/// binding) and any other value (rebound to another device) both
/// invalidate. A matching value keeps the session.
BindingFreshness evaluateBindingFreshness({
  required String? boundDeviceId,
  required String currentDeviceId,
}) {
  if (boundDeviceId == null || boundDeviceId.isEmpty) {
    return BindingFreshness.invalidated;
  }
  return boundDeviceId == currentDeviceId
      ? BindingFreshness.stillBound
      : BindingFreshness.invalidated;
}

enum BindingFreshness { stillBound, invalidated }

/// Live single-session guard mounted in the app shell.
///
/// Watches the signed-in user's own profile document and, the moment the
/// server-side binding moves away from this device (admin unbind or
/// rebind to another device), signs the device out locally: clears the
/// cached offline session, signs out of Firebase Auth, shows an
/// actionable message, and returns to the login form. Queued offline
/// events stay pending on disk — nothing is dropped; the sync engine's
/// own fresh-binding gate refuses to upload them from this device.
///
/// SECURITY BOUNDARY (must never be claimed otherwise): this is
/// CLIENT-SIDE detection and lockout for the unmodified app. It makes
/// the stale device stop WORKING immediately, but it is not a
/// server-enforced session revocation — a tampered client could ignore
/// it. Server-enforced per-device revocation requires a trusted backend
/// (custom claims / Cloud Functions), which is out of scope on the
/// current plan and documented as such.
class BindingInvalidationWatcher extends StatefulWidget {
  final UserModel user;
  final Widget child;

  /// Injectable DATA stream (tests inject [BindingDocumentEvent]s;
  /// production reads the user's own profile document live and maps each
  /// snapshot to data + its `metadata.isFromCache` flag). The seam carries
  /// already-extracted values, keeping Firestore snapshot types (which are
  /// sealed) out of the testable surface.
  final Stream<BindingDocumentEvent>? bindingDataStream;

  /// Injectable device identity (tests inject a fixed id).
  final DeviceIdentityProvider? deviceIds;

  /// Injectable cleanup of the cached offline session.
  final Future<void> Function()? clearSession;

  /// Injectable Firebase sign-out.
  final Future<void> Function()? signOut;

  /// Injectable FRESH binding read used by the lifecycle-resume recheck
  /// (tests inject a fake; production reads the user's own profile
  /// document from the SERVER). Returns the fresh `boundDeviceId` —
  /// null means the field is gone or the profile document is missing.
  /// A network failure must be thrown, not returned as null: inability
  /// to verify never authorizes an invalidation.
  final Future<String?> Function()? readFreshBinding;

  const BindingInvalidationWatcher({
    super.key,
    required this.user,
    required this.child,
    this.bindingDataStream,
    this.deviceIds,
    this.clearSession,
    this.signOut,
    this.readFreshBinding,
  });

  @override
  State<BindingInvalidationWatcher> createState() =>
      _BindingInvalidationWatcherState();
}

/// One document snapshot normalized for the binding decision.
///
/// [fromCache] distinguishes local truth (IndexedDB cache, pending
/// latency-compensated writes) from server-confirmed writes. Only
/// server-confirmed snapshots authorize an invalidation, because a cached
/// view can lag behind a just-committed claim: right after an admin unbind,
/// the previous watcher session streamed the cleared binding into the
/// local cache, so the FIRST event of a re-mounted listener can still say
/// `boundDeviceId: null` even though the fresh login claimed the slot
/// milliseconds earlier. Acting on that stale local view would sign the
/// freshly bound session out in a loop. Cached events are therefore
/// skipped passively; server confirmation follows promptly on web.
class BindingDocumentEvent {
  final Map<String, dynamic>? data;
  final bool fromCache;

  const BindingDocumentEvent({required this.data, required this.fromCache});
}

class _BindingInvalidationWatcherState extends State<BindingInvalidationWatcher>
    with WidgetsBindingObserver {
  StreamSubscription<BindingDocumentEvent>? _sub;
  String? _myDeviceId;
  bool _invalidating = false;

  @override
  void initState() {
    super.initState();
    // Lifecycle observer: the resume recheck below is what makes an
    // admin unbind effective WITHOUT killing or restarting the app
    // (iOS suspends a backgrounded PWA completely; an Android app in
    // the background may also miss snapshot deliveries while its
    // network/http stack is frozen — the resumed hook re-reads server
    // truth immediately when the user comes back to the foreground).
    WidgetsBinding.instance.addObserver(this);
    _resolveIdentityAndSubscribe();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_verifyOnResume());
  }

  Future<void> _resolveIdentityAndSubscribe() async {
    try {
      final identity =
          await (widget.deviceIds ?? const DeviceIdentityProvider()).current();
      if (!mounted) return;
      _myDeviceId = identity.id;
    } catch (_) {
      // Identity unreadable: binding comparisons are impossible, so the
      // watcher stays passive (fail-safe to the existing guards) instead
      // of inventing an invalidation.
      return;
    }
    try {
      _sub =
          (widget.bindingDataStream ??
                  FirebaseFirestore.instance
                      .collection(AppConstants.usersCollection)
                      .doc(widget.user.uid)
                      .snapshots()
                      .map(
                        (snap) => BindingDocumentEvent(
                          data: snap.data(),
                          // Cached / latency-pending views never authorize an
                          // invalidation; only server-confirmed state does.
                          fromCache: snap.metadata.isFromCache,
                        ),
                      ))
              .listen(
                _onSnapshot,
                onError: (_) {
                  // Stream trouble never signs anyone out by itself.
                },
              );
    } catch (_) {
      // Firestore unavailable (e.g. unit-test shells): passive watcher.
    }
  }

  void _onSnapshot(BindingDocumentEvent event) {
    if (!mounted || _myDeviceId == null || _invalidating) return;
    // Stale local view (cache or pending write): skip passively. The
    // server-confirmed event follows; evaluation must use server truth.
    if (event.fromCache) return;
    // A missing profile document (null data) is fail-closed too: an
    // account whose profile disappeared cannot keep a live session.
    final bound = event.data?['boundDeviceId'] as String?;
    final freshness = evaluateBindingFreshness(
      boundDeviceId: bound,
      currentDeviceId: _myDeviceId!,
    );
    if (freshness == BindingFreshness.stillBound) return;
    _invalidating = true;
    _runInvalidation();
  }

  /// Lifecycle-resume recheck: one authoritative server read evaluated
  /// with the same pure decision as the live stream. Covering the three
  /// detection gaps the live listener cannot close on its own —
  /// iOS PWA suspension (JS frozen in the background), Android freeze
  /// while backgrounded, and web tabs without focus — so "the Unbind
  /// only works after a refresh / kill" no longer applies.
  Future<void> _verifyOnResume() async {
    if (!mounted || _myDeviceId == null || _invalidating) return;
    final readFresh = widget.readFreshBinding ?? _defaultReadFreshBinding;
    String? bound;
    try {
      bound = await readFresh();
    } catch (_) {
      // Server truth is not confirmable (offline resume, network blip,
      // timeout): stay passive. Inability to verify must never sign
      // anyone out — the next snapshot or resume cycle re-tries.
      return;
    }
    if (!mounted || _myDeviceId == null || _invalidating) return;
    final freshness = evaluateBindingFreshness(
      boundDeviceId: bound,
      currentDeviceId: _myDeviceId!,
    );
    if (freshness == BindingFreshness.stillBound) return;
    _invalidating = true;
    // The fresh read can say WHICH reset happened: cleared (null) or
    // moved to another device.
    _runInvalidation(
      message: bound == null || bound.isEmpty
          ? SessionMessages.bindingReset
          : SessionMessages.bindingOtherDevice,
    );
  }

  /// Production fresh read: the user's own profile document, explicitly
  /// from the server (never from cache/network fallbacks). Unreachable
  /// servers throw (the resume recheck interprets that as "verify not
  /// possible", never as "invalidated").
  Future<String?> _defaultReadFreshBinding() async {
    final snap = await FirebaseFirestore.instance
        .collection(AppConstants.usersCollection)
        .doc(widget.user.uid)
        .get(const GetOptions(source: Source.server));
    return snap.data()?['boundDeviceId'] as String?;
  }

  Future<void> _runInvalidation({String? message}) async {
    try {
      await (widget.clearSession ?? OfflineBootstrapService().clearSession)();
    } catch (_) {
      // Best-effort; sign-out proceeds regardless.
    }
    try {
      await (widget.signOut ?? AuthService().signOut)();
    } catch (_) {
      // Sign-out failures never block the local lockout below.
    }
    if (!mounted) return;
    try {
      showAppSnack(
        context,
        message ?? SessionMessages.bindingReset,
        kind: AppSnackKind.error,
      );
    } catch (_) {
      // The lockout must never depend on the snack bar succeeding (e.g.
      // no active Scaffold registered at the moment of invalidation).
      // Sign-out and navigation below are the actual enforcement.
    }
    Navigator.pushReplacementNamed(context, RouteName.login);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
