import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/site_cache_store.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite/sqflite.dart';

/// Reads the locally restored Firebase user id. Injectable so startup
/// checks stay unit-testable without Firebase.
typedef CurrentUidReader = String? Function();

String? _defaultUidReader() => FirebaseAuth.instance.currentUser?.uid;

/// Outcome of a site-cache refresh attempt. Refreshes never throw:
/// any failure preserves the previous valid cache (or the empty state).
class SiteRefreshOutcome {
  final bool refreshed;

  /// Sites now cached (empty is a valid "no active sites" state).
  final int count;

  /// Server rows dropped by validation (logged, never cached).
  final int dropped;

  /// Null on success; classifies the failure otherwise.
  final SiteRefreshError? error;

  const SiteRefreshOutcome({
    required this.refreshed,
    required this.count,
    required this.dropped,
    this.error,
  });
}

enum SiteRefreshError { network, permission, invalidData, database }

/// Offline startup verdict with the rebuilt user when eligible.
class OfflineStartupDecision {
  final bool eligible;
  final UserModel? user;
  final OfflineDenyReason? denyReason;
  final SiteCacheFreshness siteFreshness;
  final bool staleCacheAllowed;

  const OfflineStartupDecision._({
    required this.eligible,
    required this.user,
    required this.denyReason,
    required this.siteFreshness,
    required this.staleCacheAllowed,
  });

  factory OfflineStartupDecision.eligible(
    UserModel user, {
    required SiteCacheFreshness siteFreshness,
    required bool staleCacheAllowed,
  }) {
    return OfflineStartupDecision._(
      eligible: true,
      user: user,
      denyReason: null,
      siteFreshness: siteFreshness,
      staleCacheAllowed: staleCacheAllowed,
    );
  }

  factory OfflineStartupDecision.denied(
    OfflineDenyReason reason, {
    SiteCacheFreshness siteFreshness = SiteCacheFreshness.missing,
  }) {
    return OfflineStartupDecision._(
      eligible: false,
      user: null,
      denyReason: reason,
      siteFreshness: siteFreshness,
      staleCacheAllowed: false,
    );
  }
}

/// P1 offline bootstrap: session recording, site-cache refresh, and the
/// guarded startup check. Performs NO network I/O except [refreshSiteCache]
/// (explicit, bounded, online-only callers); [evaluateStartup] is strictly
/// local (SQLite + Firebase currentUser + device id) and never throws —
/// any integrity failure denies entry (fail closed).
class OfflineBootstrapService {
  final Future<Database> Function() openDatabase;
  final SiteService siteService;
  final DeviceIdentityProvider deviceIds;
  final CurrentUidReader currentUid;
  final int Function() clockMs;

  OfflineBootstrapService({
    Future<Database> Function()? openDatabase,
    SiteService? siteService,
    this.deviceIds = const DeviceIdentityProvider(),
    CurrentUidReader? currentUid,
    int Function()? clockMs,
  }) : openDatabase = openDatabase ?? OfflineDatabase.open,
       siteService = siteService ?? SiteService(),
       currentUid = currentUid ?? _defaultUidReader,
       clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Persists the minimal session snapshot AFTER a successful online
  /// login (caller invokes only on LoginSuccess, i.e. post profile +
  /// active + binding validation). Returns false instead of throwing
  /// so a cache failure can never break login; eligibility simply
  /// stays unavailable until the next successful login.
  ///
  /// [rememberMe] mirrors the login checkbox so cold-start session
  /// restore (online) can honor the user's explicit opt-out; on Android
  /// Firebase always persists tokens locally, so without this mirror
  /// the choice would be silently overridden.
  Future<bool> recordLoginSession(
    UserModel user, {
    bool rememberMe = true,
  }) async {
    try {
      final db = await openDatabase();
      try {
        await OfflineSessionStore(db).saveSession(
          OfflineSession(
            uid: user.uid,
            name: user.name,
            department: user.department,
            role: user.role,
            status: user.status,
            boundDeviceId: user.boundDeviceId,
            cachedAtMs: clockMs(),
            rememberMe: rememberMe,
            companyId:
                CompanyScope.currentId ??
                (user.companyIds.length == 1 ? user.companyIds.single : null),
            companyName: CompanyScope.currentName,
          ),
        );
        return true;
      } finally {
        await db.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Whether cold-start session restore is allowed for the last cached
  /// session. No row (fresh install, or explicit sign-out wiped it)
  /// defaults to true — matching the login UI's remember-me default —
  /// because a login ALWAYS writes this row, so "missing" means the
  /// user signed out rather than opted out. Fail-open on DB failure:
  /// restoreSession's own errors still fall back to the login form.
  Future<bool> rememberMeEnabled() async {
    try {
      final db = await openDatabase();
      try {
        final session = await OfflineSessionStore(db).getSession();
        return session?.rememberMe ?? true;
      } finally {
        await db.close();
      }
    } catch (_) {
      return true;
    }
  }

  /// Best-effort session clear for logout / account switching. Never
  /// throws: sign-out must never be blocked by a cache failure.
  Future<void> clearSession() async {
    try {
      final db = await openDatabase();
      try {
        await OfflineSessionStore(db).clearSession();
      } finally {
        await db.close();
      }
    } catch (_) {
      // Sign-out proceeds regardless; a stale row only ever denies
      // future offline entry via uid/binding mismatch checks.
    }
  }

  /// Bounded refresh of ACTIVE sites only, then atomic replace-all.
  /// Validation drops malformed rows; a server list whose every row is
  /// invalid keeps the previous cache ([SiteRefreshError.invalidData]).
  /// An empty server list is valid ("no active sites") and IS cached
  /// with a fresh timestamp so refreshes stay bounded.
  Future<SiteRefreshOutcome> refreshSiteCache() async {
    late final List<SiteModel> fetched;
    try {
      fetched = await siteService.getSites(activeOnly: true);
    } catch (e) {
      final error = isPermissionDenied(e)
          ? SiteRefreshError.permission
          : isNetworkFailure(e)
          ? SiteRefreshError.network
          : SiteRefreshError.invalidData;
      return SiteRefreshOutcome(
        refreshed: false,
        count: 0,
        dropped: 0,
        error: error,
      );
    }

    final now = clockMs();
    var dropped = 0;
    final valid = <CachedSite>[];
    for (final site in fetched) {
      if (_validSite(site)) {
        valid.add(
          CachedSite(
            siteId: site.id,
            name: site.name,
            latitude: site.latitude,
            longitude: site.longitude,
            radiusMeters: site.radiusMeters,
            isActive: site.isActive,
            cachedAtMs: now,
            polygon: site.isPolygonZone
                ? jsonEncode(site.polygon
                    .map((p) => {'lat': p.latitude, 'lng': p.longitude})
                    .toList())
                : null,
          ),
        );
      } else {
        dropped++;
      }
    }
    if (fetched.isNotEmpty && valid.isEmpty) {
      return SiteRefreshOutcome(
        refreshed: false,
        count: 0,
        dropped: dropped,
        error: SiteRefreshError.invalidData,
      );
    }

    try {
      final db = await openDatabase();
      try {
        await SiteCacheStore(db).replaceAll(valid, refreshedAtMs: now);
      } finally {
        await db.close();
      }
    } catch (_) {
      return SiteRefreshOutcome(
        refreshed: false,
        count: 0,
        dropped: dropped,
        error: SiteRefreshError.database,
      );
    }
    return SiteRefreshOutcome(
      refreshed: true,
      count: valid.length,
      dropped: dropped,
    );
  }

  static bool _validSite(SiteModel site) {
    return site.id.trim().isNotEmpty &&
        site.name.trim().isNotEmpty &&
        site.latitude >= -90 &&
        site.latitude <= 90 &&
        site.longitude >= -180 &&
        site.longitude <= 180 &&
        site.radiusMeters > 0;
  }

  /// Guarded startup check. Strictly local, never throws: any SQLite,
  /// session, site-cache, or device integrity failure denies entry.
  Future<OfflineStartupDecision> evaluateStartup() async {
    String? firebaseUid;
    try {
      firebaseUid = currentUid();
    } catch (_) {
      // Firebase Auth not initialized/restorable here: no grant.
      return OfflineStartupDecision.denied(OfflineDenyReason.noFirebaseUser);
    }
    if (firebaseUid == null || firebaseUid.isEmpty) {
      return OfflineStartupDecision.denied(OfflineDenyReason.noFirebaseUser);
    }

    late final Database db;
    try {
      db = await openDatabase();
    } catch (error, stack) {
      // Never swallowed silently: a local-storage failure is the single
      // hardest offline bug to diagnose from the UI alone, and this is
      // the only place that knows why entry was denied.
      debugPrint('[offline] database open failed: $error\n$stack');
      return OfflineStartupDecision.denied(OfflineDenyReason.databaseError);
    }
    try {
      late final OfflineSession? session;
      late final List<CachedSite> sites;
      late final int? cachedAt;
      try {
        session = await OfflineSessionStore(db).getSession();
        final store = SiteCacheStore(db);
        sites = await store.activeSites();
        cachedAt = await store.lastRefreshMs();
      } catch (error, stack) {
        // Corrupted/unreadable rows fail closed (never treated as usable).
        debugPrint('[offline] local reads failed: $error\n$stack');
        return OfflineStartupDecision.denied(OfflineDenyReason.databaseError);
      }

      String? deviceId;
      var deviceReadable = true;
      try {
        deviceId = (await deviceIds.current()).id;
      } catch (_) {
        deviceReadable = false;
      }

      final verdict = evaluateOfflineEligibility(
        firebaseUid: firebaseUid,
        session: session,
        deviceId: deviceId,
        deviceReadable: deviceReadable,
        cachedSites: sites,
        sitesCachedAtMs: cachedAt,
        nowMs: clockMs(),
      );
      if (!verdict.eligible || session == null) {
        return OfflineStartupDecision.denied(
          verdict.denyReason ?? OfflineDenyReason.databaseError,
          siteFreshness: verdict.siteFreshness,
        );
      }
      // Offline work always belongs to a company: no cached company, no
      // offline entry (fail closed; the next online login records it).
      final companyId = session.companyId;
      if (companyId == null || companyId.isEmpty) {
        return OfflineStartupDecision.denied(
          OfflineDenyReason.noSession,
          siteFreshness: verdict.siteFreshness,
        );
      }
      CompanyScope.set(id: companyId, name: session.companyName ?? companyId);
      return OfflineStartupDecision.eligible(
        _rebuildUser(session),
        siteFreshness: verdict.siteFreshness,
        staleCacheAllowed: verdict.staleCacheAllowed,
      );
    } finally {
      await db.close();
    }
  }

  /// Rebuilds the cached user for shell display/navigation. Timestamps
  /// the profile "as of cache time": `createdAt` falls back to the
  /// cache instant because the server value is not stored (minimized).
  UserModel _rebuildUser(OfflineSession session) {
    return UserModel(
      uid: session.uid,
      name: session.name,
      email: '',
      phoneNumber: '',
      title: '',
      department: session.department,
      role: session.role,
      status: session.status,
      createdAt: Timestamp.fromMillisecondsSinceEpoch(session.cachedAtMs),
      boundDeviceId: session.boundDeviceId,
      companyIds: session.role == 'owner' ? const [] : [?session.companyId],
    );
  }

  /// Owner: remembers the company just picked, so the next sign-in on
  /// this device can skip the picker. Never throws.
  Future<void> rememberCompany({
    required String uid,
    required String id,
    required String name,
  }) async {
    try {
      final db = await openDatabase();
      try {
        await db.update(
          'offline_session',
          {'companyId': id, 'companyName': name},
          where: 'uid = ?',
          whereArgs: [uid],
        );
      } finally {
        await db.close();
      }
    } catch (_) {}
  }

  /// The company cached for [uid] on this device, or null.
  Future<String?> rememberedCompanyFor(String uid) async {
    try {
      final db = await openDatabase();
      try {
        final s = await OfflineSessionStore(db).getSession();
        return s != null && s.uid == uid ? s.companyId : null;
      } finally {
        await db.close();
      }
    } catch (_) {
      return null;
    }
  }
}

/// Runs the offline startup check at most once per app/login view
/// lifetime, preventing duplicate navigation from repeated callbacks
/// or widget rebuilds.
///
/// The shortcut is for OFFLINE entry only. Eligibility alone is not
/// enough: a cached session stays valid for months, so without a real
/// connectivity check a returning user was dropped into the restricted
/// shell on every cold start — even with a perfect connection, and even
/// after killing the app.
class OfflineStartupRunner {
  final OfflineBootstrapService bootstrap;

  /// Reports whether the device currently has a usable network. Defaults
  /// to "assume connected": skipping the shortcut is always the safe
  /// outcome, while taking it wrongly locks the user out of the app.
  final Future<bool> Function() isConnected;

  bool _done = false;

  OfflineStartupRunner({
    required this.bootstrap,
    Future<bool> Function()? isConnected,
  }) : isConnected = isConnected ?? _assumeConnected;

  static Future<bool> _assumeConnected() async => true;

  /// Returns true when navigation to the offline shell happened.
  ///
  /// [onEligible] must NOT await the navigation future itself:
  /// `pushReplacementNamed` only completes when the new route is popped,
  /// so awaiting it would dangle forever (same reason the existing
  /// LoginSuccess listener calls it bare).
  Future<bool> runOnce({
    required void Function(UserModel user) onEligible,
  }) async {
    if (_done) return false;
    _done = true;

    // Network first: online users always take the normal login path.
    bool online;
    try {
      online = await isConnected();
    } catch (_) {
      // Unknown connectivity: fall through to the conservative choice.
      online = false;
    }
    if (online) return false;

    final decision = await bootstrap.evaluateStartup();
    if (decision.eligible && decision.user != null) {
      onEligible(decision.user!);
      return true;
    }
    return false;
  }
}
