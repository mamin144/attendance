import 'dart:async';
// Used by the offline verbatim for `SocketException` classification of
// transient network failures (type tests below); no other file API use.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/site_cache_store.dart';

/// P1 offline eligibility policy: pure decisions, no I/O.
///
/// Durations below are the approved proposed defaults (owner decisions
/// if changed): a site cache up to 24h old is fresh; older than 24h but
/// within 7 days is stale-but-usable (future events must carry the
/// stale flag and land in NEEDS_REVIEW at sync); older than 7 days
/// denies offline eligibility outright.
abstract class OfflinePolicy {
  /// A site cache this old or newer counts as fresh.
  static const Duration freshSiteCacheMaxAge = Duration(hours: 24);

  /// Absolute offline window: cache and events older than this deny
  /// offline eligibility.
  static const Duration maxOfflineEventAge = Duration(days: 7);
}

/// Freshness of the locally cached site configuration.
enum SiteCacheFreshness {
  /// Nothing ever cached.
  missing,

  /// Within [OfflinePolicy.freshSiteCacheMaxAge].
  fresh,

  /// Older than fresh, within [OfflinePolicy.maxOfflineEventAge].
  /// Usable, but future events must be flagged for review at sync.
  stale,

  /// Older than [OfflinePolicy.maxOfflineEventAge]: unusable.
  expired,
}

/// Classifies a site cache by age. A `null` timestamp means nothing was
/// ever cached. A future-dated timestamp (device clock moved) is treated
/// as fresh: clock weirdness must not brick offline entry, and the
/// cached-at value still travels with future events for review.
SiteCacheFreshness classifySiteCache({
  required int? cachedAtMs,
  required int nowMs,
}) {
  if (cachedAtMs == null) return SiteCacheFreshness.missing;
  final ageMs = nowMs - cachedAtMs;
  if (ageMs < 0) return SiteCacheFreshness.fresh;
  if (ageMs <= OfflinePolicy.freshSiteCacheMaxAge.inMilliseconds) {
    return SiteCacheFreshness.fresh;
  }
  if (ageMs <= OfflinePolicy.maxOfflineEventAge.inMilliseconds) {
    return SiteCacheFreshness.stale;
  }
  return SiteCacheFreshness.expired;
}

/// Why offline entry was denied. Never granted merely because a cache
/// file exists: every condition below must pass for eligibility.
enum OfflineDenyReason {
  databaseError,
  noFirebaseUser,
  noSession,
  uidMismatch,
  inactiveAccount,
  deviceUnreadable,
  bindingMismatch,
  sitesMissing,
  sitesEmpty,
  sitesExpired,
}

/// Offline entry verdict (pure value; see [evaluateOfflineEligibility]).
class OfflineEligibility {
  final bool eligible;

  /// Set when [eligible] is false.
  final OfflineDenyReason? denyReason;

  /// Site-cache freshness behind the verdict (missing when session-level
  /// checks already denied entry).
  final SiteCacheFreshness siteFreshness;

  /// True when entry is allowed on a stale cache: future events must
  /// carry the stale flag and become NEEDS_REVIEW at sync (P2/P3).
  final bool staleCacheAllowed;

  const OfflineEligibility._({
    required this.eligible,
    required this.denyReason,
    required this.siteFreshness,
    required this.staleCacheAllowed,
  });

  factory OfflineEligibility.allowed({
    required SiteCacheFreshness siteFreshness,
  }) {
    return OfflineEligibility._(
      eligible: true,
      denyReason: null,
      siteFreshness: siteFreshness,
      staleCacheAllowed: siteFreshness == SiteCacheFreshness.stale,
    );
  }

  factory OfflineEligibility.denied(
    OfflineDenyReason reason, {
    SiteCacheFreshness siteFreshness = SiteCacheFreshness.missing,
  }) {
    return OfflineEligibility._(
      eligible: false,
      denyReason: reason,
      siteFreshness: siteFreshness,
      staleCacheAllowed: false,
    );
  }
}

/// Pure offline-entry decision over already-loaded values.
///
/// [deviceId] is the locally readable device identifier, or null when
/// it could not be read ([deviceReadable] false). [cachedSites] are the
/// locally cached sites (possibly empty = "server said none active").
/// Database failures never reach here: callers deny with
/// [OfflineDenyReason.databaseError] when a read throws.
OfflineEligibility evaluateOfflineEligibility({
  required String? firebaseUid,
  required OfflineSession? session,
  required String? deviceId,
  required bool deviceReadable,
  required List<CachedSite> cachedSites,
  required int? sitesCachedAtMs,
  required int nowMs,
}) {
  if (firebaseUid == null || firebaseUid.isEmpty) {
    return OfflineEligibility.denied(OfflineDenyReason.noFirebaseUser);
  }
  if (session == null) {
    return OfflineEligibility.denied(OfflineDenyReason.noSession);
  }
  if (session.uid != firebaseUid) {
    return OfflineEligibility.denied(OfflineDenyReason.uidMismatch);
  }
  if (session.status != 'active') {
    return OfflineEligibility.denied(OfflineDenyReason.inactiveAccount);
  }
  if (!deviceReadable || deviceId == null || deviceId.isEmpty) {
    return OfflineEligibility.denied(OfflineDenyReason.deviceUnreadable);
  }
  // A completed login always binds a device; a null cached binding is
  // anomalous and therefore ineligible (fail closed).
  if (session.boundDeviceId == null || session.boundDeviceId != deviceId) {
    return OfflineEligibility.denied(OfflineDenyReason.bindingMismatch);
  }
  final freshness = classifySiteCache(
    cachedAtMs: sitesCachedAtMs,
    nowMs: nowMs,
  );
  switch (freshness) {
    case SiteCacheFreshness.missing:
      return OfflineEligibility.denied(OfflineDenyReason.sitesMissing);
    case SiteCacheFreshness.expired:
      return OfflineEligibility.denied(
        OfflineDenyReason.sitesExpired,
        siteFreshness: freshness,
      );
    case SiteCacheFreshness.fresh:
    case SiteCacheFreshness.stale:
      if (cachedSites.where((s) => s.isActive).isEmpty) {
        return OfflineEligibility.denied(
          OfflineDenyReason.sitesEmpty,
          siteFreshness: freshness,
        );
      }
      return OfflineEligibility.allowed(siteFreshness: freshness);
  }
}

/// True for transport-level failures (no internet, timeouts). These may
/// keep a previous valid cache; they never prove anything about rights.
bool isNetworkFailure(Object error) {
  if (error is SocketException) return true;
  if (error is TimeoutException) return true;
  if (error is FirebaseException) {
    return const {
      'unavailable',
      'network-request-failed',
      'cancelled',
      'deadline-exceeded',
    }.contains(error.code);
  }
  return false;
}

/// True ONLY for explicit authorization refusal. Offline fallback must
/// never bypass this: permission-denied is not evidence of no internet.
bool isPermissionDenied(Object error) {
  return error is FirebaseException && error.code == 'permission-denied';
}
