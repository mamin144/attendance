import 'dart:async';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/offline/offline_bootstrap.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/attendance/offline/offline_photo_gateway.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/offline/site_cache_store.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:path/path.dart' as p;
import 'package:latlong2/latlong.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Overall verdict of one GPS reading against the cached sites.
enum OfflineGpsVerdict {
  /// Some active site is unambiguously inside (`d + a <= R`).
  inside,

  /// Every valid site is unambiguously outside (`d - a > R`).
  outside,

  /// No site is inside, but at least one overlaps the boundary.
  ambiguous,

  /// Coordinates or accuracy unusable (NaN, out of range, negative).
  invalid,
}

/// Pure accuracy-aware site selection over cached active sites.
///
/// Returns the nearest clearly-inside site (`d + a <= R`) or null.
/// Nearest-wins mirrors the existing online resolver; ambiguous sites
/// are never chosen even when nearest. [Geolocator.distanceBetween] is
/// synchronous math: directly unit-testable, no channels.
({SiteModel site, double distance})? selectEligibleSite({
  required double latitude,
  required double longitude,
  required double? accuracy,
  required List<SiteModel> sites,
}) {
  if (!_validCoords(latitude, longitude) || !_validAccuracy(accuracy)) {
    return null;
  }
  SiteModel? best;
  var bestDistance = double.infinity;
  for (final site in sites) {
    if (!site.isActive) continue;
    if (!_validCoords(site.latitude, site.longitude)) continue;
    final isPolygon = site.isPolygonZone;
    if (!isPolygon && !(site.radiusMeters > 0)) continue;
    if (isPolygon && !PolygonGeometry.isValidPolygon(site.polygon)) continue;
    final d = isPolygon
        ? PolygonGeometry.distanceToPolygonMeters(
            LatLng(latitude, longitude),
            site.polygon,
          )
        : Geolocator.distanceBetween(
            site.latitude,
            site.longitude,
            latitude,
            longitude,
          );
    final inside = isPolygon
        ? d <= PolygonGeometry.boundaryToleranceMeters
        : d + accuracy! <= site.radiusMeters;
    if (inside && d < bestDistance) {
      bestDistance = d;
      best = site;
    }
  }
  if (best == null) return null;
  return (site: best, distance: bestDistance);
}

/// Largest spread between sampled positions that still counts as "settled".
///
/// GPS fixes taken back-to-back normally land within a few metres of each
/// other. When the engine has not locked on, consecutive samples can be
/// hundreds of metres or kilometres apart. Anything beyond this means the
/// position is not yet trustworthy, whatever accuracy it reports.
const double maxReadingsSpreadMeters = 75.0;

/// True when all sampled positions agree with the first within
/// [maxReadingsSpreadMeters].
///
/// Fewer than two samples is inconclusive but accepted: a single reading
/// is the best available, and the per-reading accuracy gate already
/// covered coarse samples.
///
/// Pure and synchronous ([Geolocator.distanceBetween] is math), so this is
/// directly unit-testable — and it is the defence that catches a cold-GPS
/// outlier, which accuracy cannot: a wrong fix may still report a small
/// accuracy figure.
bool readingsConverged(
  List<({double latitude, double longitude})> samples,
) {
  if (samples.length < 2) return true;
  final first = samples.first;
  for (final sample in samples.skip(1)) {
    final spread = Geolocator.distanceBetween(
      first.latitude,
      first.longitude,
      sample.latitude,
      sample.longitude,
    );
    if (spread > maxReadingsSpreadMeters) return false;
  }
  return true;
}

/// Worst accuracy that may still justify an irreversible "outside"
/// rejection.
///
/// Platform accuracy is a statistical estimate, and a cold or
/// unconverged fix can report a small accuracy figure while sitting
/// kilometres away from the truth — this is exactly what a freshly
/// launched app sees before A-GPS locks on. Rejecting on such a reading
/// locks a standing employee out of their own site and tells them they
/// are "outside", which is both wrong and unactionable.
///
/// Only a reasonably precise fix may close the question negatively.
/// Anything coarser is downgraded to [OfflineGpsVerdict.ambiguous], which
/// re-reads the GPS instead of refusing.
const double maxAccuracyForOutsideRejectMeters = 50.0;

/// Overall verdict of one reading: inside when any site qualifies,
/// else ambiguous when any site overlaps the boundary OR the fix is too
/// coarse to conclude anything, else outside.
/// Invalid coordinates/accuracy (or zero usable sites) yield invalid.
OfflineGpsVerdict readingVerdict({
  required double latitude,
  required double longitude,
  required double? accuracy,
  required List<SiteModel> sites,
}) {
  if (!_validCoords(latitude, longitude) || !_validAccuracy(accuracy)) {
    return OfflineGpsVerdict.invalid;
  }
  final tooCoarseToReject = accuracy! > maxAccuracyForOutsideRejectMeters;
  var sawAmbiguous = false;
  var sawSite = false;
  for (final site in sites) {
    if (!site.isActive) continue;
    if (!_validCoords(site.latitude, site.longitude)) continue;
    final isPolygon = site.isPolygonZone;
    if (!isPolygon && !(site.radiusMeters > 0)) continue;
    if (isPolygon && !PolygonGeometry.isValidPolygon(site.polygon)) continue;
    sawSite = true;
    final d = isPolygon
        ? PolygonGeometry.distanceToPolygonMeters(
            LatLng(latitude, longitude),
            site.polygon,
          )
        : Geolocator.distanceBetween(
            site.latitude,
            site.longitude,
            latitude,
            longitude,
          );
    if (isPolygon
        ? d <= PolygonGeometry.boundaryToleranceMeters
        : d + accuracy <= site.radiusMeters) {
      return OfflineGpsVerdict.inside;
    }
    // A coarse fix gets the benefit of the doubt: ask for another
    // reading instead of rejecting the employee outright.
    if (!tooCoarseToReject &&
        (isPolygon ? d - accuracy > 0 : d - accuracy > site.radiusMeters)) {
      continue; // confidently outside this site
    }
    sawAmbiguous = true;
  }
  if (!sawSite) return OfflineGpsVerdict.invalid;
  return sawAmbiguous
      ? OfflineGpsVerdict.ambiguous
      : OfflineGpsVerdict.outside;
}

bool _validCoords(double latitude, double longitude) {
  return latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}

/// Platform accuracy is a statistical estimate (typically ~68%
/// confidence), NOT a strict error bound: the true position can lie
/// outside `d + a`, and fixes can be stale, coarse, or spoofed. The
/// policy uses it only as a conservative filter (inside requires the
/// whole uncertainty circle within the radius; ambiguous never
/// qualifies), never as proof of location.
bool _validAccuracy(double? accuracy) {
  return accuracy != null &&
      accuracy.isFinite &&
      accuracy >= 0 &&
      accuracy < 100000;
}

/// Result of one accepted local capture.
class OfflineCaptureResult {
  final OfflineEvent event;
  final int pendingCount;

  const OfflineCaptureResult({required this.event, required this.pendingCount});
}

/// Read-only local summary for UI state (pending badge, button enable).
class OfflineLocalSummary extends Equatable {
  final int pendingCount;
  final bool hasLocalCheckInToday;

  /// Rows awaiting admin review and the newest review reason, if any.
  /// The row list below carries each row's own verdict, so the counts
  /// and the badges always describe the same rows.
  final int reviewCount;
  final String? reviewReason;

  /// Verdict picture for the same `needs_review` rows, read straight
  /// from the v4 columns:
  /// - [reviewApprovedCount] / [reviewRejectedCount]: an admin verdict
  ///   has been pulled down and persisted (one-way, never reverted).
  /// - [reviewSubmittedCount]: the row has been published to
  ///   `attendance_review_requests`; a stamp means "sent", never
  ///   "decided".
  /// - [reviewUndecidedCount]: still waiting on a human.
  final int reviewApprovedCount;
  final int reviewRejectedCount;
  final int reviewSubmittedCount;

  /// Bounded row lists for the on-device queue browser (oldest pending
  /// first, newest review first; capped so the UI never walks the
  /// whole table).
  final List<OfflineEvent> pendingEvents;
  final List<OfflineEvent> reviewEvents;

  /// Rows the sync engine is uploading right now (transient; recovered
  /// to `pending` after a crash). Shown as a count only.
  final int syncingCount;

  /// Synced local rows (server-confirmed; shown as a count only).
  final int syncedCount;

  const OfflineLocalSummary({
    required this.pendingCount,
    required this.hasLocalCheckInToday,
    this.reviewCount = 0,
    this.reviewReason,
    this.reviewApprovedCount = 0,
    this.reviewRejectedCount = 0,
    this.reviewSubmittedCount = 0,
    this.pendingEvents = const [],
    this.reviewEvents = const [],
    this.syncingCount = 0,
    this.syncedCount = 0,
  });

  /// Review rows still waiting on a human (total minus both verdicts).
  /// Always within `[0, reviewCount]`: it is derived, never asserted.
  int get reviewUndecidedCount => (reviewCount - reviewApprovedCount -
          reviewRejectedCount)
      .clamp(0, reviewCount);

  @override
  List<Object?> get props => [
    pendingCount,
    hasLocalCheckInToday,
    reviewCount,
    reviewReason,
    reviewApprovedCount,
    reviewRejectedCount,
    reviewSubmittedCount,
    pendingEvents,
    reviewEvents,
    syncingCount,
    syncedCount,
  ];
}

/// Local attendance capture (P2). Storage + GPS only: no network I/O,
/// no Firestore, no upload. Every method fails closed with [AppException]
/// carrying a user-facing message; nothing is ever marked `synced` here.
class OfflineCaptureService {
  final Future<Database> Function() openDatabase;
  final OfflineBootstrapService bootstrap;
  final Future<String> Function() photoDirectory;

  /// Storage seam for photo evidence. Production resolves through the
  /// shared conditional-import gateway (photo file beside the database
  /// on native targets, inline blob row in the offline SQLite database
  /// on Web — browsers have no private file directory). Capture tests
  /// keep exercising the native file layout unchanged.
  final OfflinePhotoStore photoStore;
  final int Function() clockMs;

  /// Maximum GPS readings per attendance attempt (approved policy).
  static const int maxReadingsPerAttempt = 3;

  OfflineCaptureService({
    Future<Database> Function()? openDatabase,
    OfflineBootstrapService? bootstrap,
    Future<String> Function()? photoDirectory,
    OfflinePhotoStore? photoStore,
    int Function()? clockMs,
  }) : openDatabase = openDatabase ?? OfflineDatabase.open,
       bootstrap = bootstrap ?? OfflineBootstrapService(),
       photoDirectory = photoDirectory ?? _defaultPhotoDirectory,
       photoStore = photoStore ?? OfflinePhotoStore(),
       clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  static Future<String> _defaultPhotoDirectory() async {
    final dbPath = await OfflineDatabase.dbFilePath();
    return p.join(p.dirname(dbPath), 'offline_photos');
  }

  Future<OfflineCaptureResult> captureCheckIn({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) {
    return _capture(
      user: user,
      kind: OfflineEventKind.checkIn,
      face: face,
      readPosition: readPosition,
      photo: photo,
      photoRequired: photoRequired,
      todayRecordEvidence: null,
      allowedSiteIds: allowedSiteIds,
    );
  }

  Future<OfflineCaptureResult> captureCheckOut({
    required UserModel user,
    required Future<Position> Function() readPosition,
    XFile? photo,
    required bool photoRequired,
    required AttendanceRecord? todayRecordEvidence,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) {
    return _capture(
      user: user,
      kind: OfflineEventKind.checkOut,
      face: face,
      readPosition: readPosition,
      photo: photo,
      photoRequired: photoRequired,
      todayRecordEvidence: todayRecordEvidence,
      allowedSiteIds: allowedSiteIds,
    );
  }

  /// Explicit, user-confirmed local discard (P4.1). Removes one queued
  /// row from THIS device only; never touches Firestore or any server
  /// record. Enforces owner isolation: another account's rows throw
  /// instead of deleting. Already-discarded rows succeed idempotently.
  /// Throws [AppException] (never silent) when the row is missing,
  /// foreign, or the database fails.
  Future<void> discardEvent({
    required String eventId,
    required String ownerUid,
  }) async {
    final db = await openDatabase();
    try {
      final queue = OfflineQueue(db);
      final row = await queue.getById(eventId);
      if (row == null) {
        throw AppException(message: 'Offline event not found on this device.');
      }
      if (row.ownerUid != ownerUid) {
        throw AppException(
          message: 'This queued event belongs to another account.',
        );
      }
      if (row.status == OfflineEventStatus.discarded) return;
      // A verdict is one-way: evidence an admin has already ruled on is
      // never discardable from the device. Fails closed with a real
      // message instead of silently destroying what the ruling covered.
      if (row.adminDecision != null) {
        throw AppException(
          message:
              'This event was already reviewed by an admin and cannot '
              'be discarded from this device.',
        );
      }
      await queue.markDiscarded(
        eventId,
        reason: 'Discarded on this device by the account owner.',
      );
    } finally {
      await db.close();
    }
  }

  /// Read-only summary for UI state. Never throws the caller off: DB
  /// failures yield zeros (fail closed downstream by construction —
  /// capture re-validates everything before writing).
  Future<OfflineLocalSummary> localSummary({required String ownerUid}) async {
    try {
      final db = await openDatabase();
      try {
        final queue = OfflineQueue(db);
        final pending = await queue.pendingForOwner(ownerUid);
        final bucket = _dayBucketFor(
          DateTime.fromMillisecondsSinceEpoch(clockMs()),
        );
        final hasCheckIn = pending.any(
          (e) => e.kind == OfflineEventKind.checkIn && e.dayBucket == bucket,
        );
        final reviewRows = await queue.reviewForOwner(ownerUid);
        // Decision picture straight off the same rows the UI lists, so
        // the badges can never disagree with the row they describe.
        var approved = 0;
        var rejected = 0;
        var submitted = 0;
        for (final row in reviewRows) {
          switch (row.adminDecision) {
            case OfflineAdminDecision.approved:
              approved++;
            case OfflineAdminDecision.rejected:
              rejected++;
            case null:
              break;
          }
          if (row.reviewRequestSubmittedAtMs != null) submitted++;
        }
        final counts = await queue.countByStatus(ownerUid);
        const rowCap = 50;
        return OfflineLocalSummary(
          pendingCount: pending.length,
          hasLocalCheckInToday: hasCheckIn,
          reviewCount: reviewRows.length,
          reviewReason: reviewRows.isEmpty
              ? null
              : reviewRows.first.reviewReason,
          reviewApprovedCount: approved,
          reviewRejectedCount: rejected,
          reviewSubmittedCount: submitted,
          pendingEvents: pending.take(rowCap).toList(),
          reviewEvents: reviewRows.take(rowCap).toList(),
          syncingCount: counts['uploading'] ?? 0,
          syncedCount: counts['synced'] ?? 0,
        );
      } finally {
        await db.close();
      }
    } catch (error, stack) {
      debugPrint('[offline] summary read failed: $error\n$stack');
      return const OfflineLocalSummary(
        pendingCount: 0,
        hasLocalCheckInToday: false,
      );
    }
  }

  Future<OfflineCaptureResult> _capture({
    required UserModel user,
    required OfflineEventKind kind,
    required Future<Position> Function() readPosition,
    required XFile? photo,
    required bool photoRequired,
    required AttendanceRecord? todayRecordEvidence,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    // 1. Local eligibility first (session, binding, sites, freshness).
    // Strictly offline inputs; any failure denies capture.
    final decision = await bootstrap.evaluateStartup();
    if (!decision.eligible) {
      throw AppException(
        message: _eligibilityMessage(decision.denyReason),
      );
    }
    if (decision.user == null || decision.user!.uid != user.uid) {
      throw AppException(
        message:
            'This device is prepared for a different account. '
            'Please sign in online to continue.',
      );
    }
    final boundDeviceId = user.boundDeviceId ?? decision.user!.boundDeviceId;
    if (boundDeviceId == null || boundDeviceId.isEmpty) {
      // A CLEARED binding (admin unbind) means nobody holds the slot: the
      // account is NOT linked to another device, and an explicit sign-in
      // re-claims it. Saying "linked to another device / contact your
      // administrator" here would send the employee to wait for an admin
      // action that is not needed; the bindingReset family message is the
      // accurate instruction. Denial behavior itself is unchanged.
      throw AppException(message: SessionMessages.bindingReset);
    }

    // 2. Photo requirement is never bypassed offline.
    if (photoRequired && photo == null) {
      throw AppException(
        message: 'A photo is required. Please capture one and try again.',
      );
    }

    // 3. GPS readings (at most [maxReadingsPerAttempt]) against the
    // cached active sites; the event time is frozen at acceptance.
    final eventTime = DateTime.fromMillisecondsSinceEpoch(clockMs());
    final pick = await _resolveEligibleSite(
      readPosition: readPosition,
      allowedSiteIds: allowedSiteIds ?? user.assignedSiteIds,
    );
    final site = pick.site;

    // 4. Open the queue, enforce ordering/duplication, insert atomically.
    final db = await openDatabase();
    try {
      final queue = OfflineQueue(db);
      final rows = await queue.listByOwner(user.uid);
      final live = rows
          .where((e) => e.status != OfflineEventStatus.discarded)
          .toList();
      _guardOrdering(
        kind: kind,
        eventTime: eventTime,
        liveRows: live,
        todayRecordEvidence: todayRecordEvidence,
      );

      // 5. Persist photo evidence beside the database (private dir) only
      // when a photo was actually captured; never fabricated. The file
      // name is the immutable event id (generated first so the stored
      // path is a stable reference).
      final eventId = const Uuid().v4();
      String? photoPath;
      if (photo != null) {
        photoPath = await _persistPhoto(
          photo: photo,
          ownerUid: user.uid,
          eventId: eventId,
        );
      }
      final event = kind == OfflineEventKind.checkIn
          ? OfflineEvent.createCheckIn(
              ownerUid: user.uid,
              eventTime: eventTime,
              latitude: pick.latitude,
              longitude: pick.longitude,
              accuracy: pick.accuracy,
              siteId: site.id,
              siteName: site.name,
              siteLatitude: site.latitude,
              siteLongitude: site.longitude,
              siteRadiusMeters: site.radiusMeters,
              siteCachedAtMs: pick.siteCachedAtMs,
              sitePolygon: site.isPolygonZone
                  ? jsonEncode(site.polygon
                      .map((p) => {'lat': p.latitude, 'lng': p.longitude})
                      .toList())
                  : null,
              deviceId: boundDeviceId,
              userName: user.name,
              department: user.department,
              photoLocalPath: photoPath,
              eventId: eventId,
              siteCacheStale: decision.staleCacheAllowed,
              face: face,
            )
          : OfflineEvent.createCheckOut(
              ownerUid: user.uid,
              eventTime: eventTime,
              latitude: pick.latitude,
              longitude: pick.longitude,
              accuracy: pick.accuracy,
              siteId: site.id,
              siteName: site.name,
              siteLatitude: site.latitude,
              siteLongitude: site.longitude,
              siteRadiusMeters: site.radiusMeters,
              siteCachedAtMs: pick.siteCachedAtMs,
              sitePolygon: site.isPolygonZone
                  ? jsonEncode(site.polygon
                      .map((p) => {'lat': p.latitude, 'lng': p.longitude})
                      .toList())
                  : null,
              deviceId: boundDeviceId,
              userName: user.name,
              department: user.department,
              photoLocalPath: photoPath,
              eventId: eventId,
              siteCacheStale: decision.staleCacheAllowed,
              face: face,
            );
      await queue.insertEvent(event);
      final pending = await queue.pendingForOwner(user.uid);
      return OfflineCaptureResult(event: event, pendingCount: pending.length);
    } finally {
      await db.close();
    }
  }

  /// GPS resolution loop. Returns the accepted pick (position + site +
  /// snapshot metadata). Throws user-facing [AppException] on outside
  /// (immediate reject), exhausted ambiguous readings, invalid fixes,
  /// or missing usable cached configuration.
  Future<_SitePick> _resolveEligibleSite({
    required Future<Position> Function() readPosition,
    List<String> allowedSiteIds = const [],
  }) async {
    // Cached sites are read inside the capture DB session by the caller;
    // here we re-read them so GPS uses the same frozen snapshot.
    final db = await openDatabase();
    final List<CachedSite> cached;
    try {
      cached = await SiteCacheStore(db).activeSites();
    } finally {
      await db.close();
    }
    final sites = cached
        .map(
          (c) => SiteModel.cached(
            id: c.siteId,
            name: c.name,
            latitude: c.latitude,
            longitude: c.longitude,
            radiusMeters: c.radiusMeters,
            isActive: c.isActive,
            cachedAtMs: c.cachedAtMs,
            polygon: c.polygonVertices ?? const [],
            zoneType: c.isPolygonZone
                ? SiteModel.zoneTypePolygon
                : SiteModel.zoneTypeCircle,
          ),
        )
        .where((s) =>
            allowedSiteIds.isEmpty || allowedSiteIds.contains(s.id))
        .toList();
    if (sites.isEmpty) {
      throw AppException(
        message:
            'No usable site configuration on this device. '
            'Reconnect to refresh, then try again.',
      );
    }

    var sawAmbiguous = false;
    var invalidReadings = 0;
    ({SiteModel site, double distance})? nearestOutside;
    var nearestOutsideDistance = double.infinity;
    // Every position sampled this attempt, used to detect that the GPS
    // has not settled yet.
    final samples = <({double latitude, double longitude})>[];

    for (var i = 0; i < maxReadingsPerAttempt; i++) {
      Position position;
      try {
        position = await readPosition().timeout(
          const Duration(seconds: 20),
        );
      } on MockLocationDetectedException {
        // WP-01: a positively mocked fix aborts the whole attempt. It is
        // not a recoverable "bad reading" — retrying would just sample
        // the simulator again.
        rethrow;
      } catch (_) {
        invalidReadings++;
        continue;
      }
      // WP-01: per-reading trust gate. Mocked -> hard reject; invalid ->
      // discard; unsupported signal stays accepted (existing behavior).
      final trust = const LocationTrustEvaluator().evaluate(position);
      if (trust.isPositivelyMocked) {
        throw MockLocationDetectedException();
      }
      if (trust.isInvalid) {
        invalidReadings++;
        continue;
      }
      final verdict = readingVerdict(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        sites: sites,
      );
      switch (verdict) {
        case OfflineGpsVerdict.inside:
          final pick = selectEligibleSite(
            latitude: position.latitude,
            longitude: position.longitude,
            accuracy: position.accuracy,
            sites: sites,
          )!;
          final cachedAt = _cachedAtFor(sites, pick.site.id);
          return _SitePick(
            site: pick.site,
            latitude: position.latitude,
            longitude: position.longitude,
            accuracy: position.accuracy,
            siteCachedAtMs: cachedAt,
          );
        case OfflineGpsVerdict.ambiguous:
          sawAmbiguous = true;
          samples.add((
            latitude: position.latitude,
            longitude: position.longitude,
          ));
          continue;
        case OfflineGpsVerdict.invalid:
          invalidReadings++;
          continue;
        case OfflineGpsVerdict.outside:
          samples.add((
            latitude: position.latitude,
            longitude: position.longitude,
          ));
          // Track the nearest site for an informative reject message.
          for (final site in sites) {
            final d = Geolocator.distanceBetween(
              site.latitude,
              site.longitude,
              position.latitude,
              position.longitude,
            );
            if (d < nearestOutsideDistance) {
              nearestOutsideDistance = d;
              nearestOutside = (site: site, distance: d);
            }
          }
          // Deliberately does NOT break: a single "outside" sample is
          // not evidence when the GPS may not have converged (see
          // [readingsConverged]). Rejection now requires agreement.
      }
    }

    // Convergence gate, applied to every outcome. A cold or unconverged
    // fix can be kilometres off while reporting a small accuracy, so
    // accuracy alone cannot detect it — but successive fixes that
    // disagree with each other can. Disagreement means "not settled
    // yet", which is ambiguous, never outside.
    final converged = readingsConverged(samples);
    if (!converged) {
      throw AppException(
        message:
            'Could not get a clear location fix. '
            'Move closer to the site or wait for better GPS, then retry.',
      );
    }

    if (sawAmbiguous || invalidReadings >= maxReadingsPerAttempt) {
      throw AppException(
        message:
            'Could not get a clear location fix. '
            'Move closer to the site or wait for better GPS, then retry.',
      );
    }
    final outside = nearestOutside;
    if (outside != null) {
      throw AppException(
        message:
            'You are outside the allowed range. '
            'Nearest site: ${outside.site.name} '
            '(${outside.distance.toStringAsFixed(0)}m away, '
            'allowed: ${outside.site.radiusMeters.toStringAsFixed(0)}m).',
      );
    }
    throw AppException(
      message: 'Could not verify your location. Please try again.',
    );
  }

  int _cachedAtFor(List<SiteModel> sites, String siteId) {
    for (final site in sites) {
      if (site.id == siteId) {
        return site.createdAt.millisecondsSinceEpoch;
      }
    }
    return clockMs();
  }

  void _guardOrdering({
    required OfflineEventKind kind,
    required DateTime eventTime,
    required List<OfflineEvent> liveRows,
    required AttendanceRecord? todayRecordEvidence,
  }) {
    final bucket = _dayBucketFor(eventTime);
    final sameDay = liveRows.where((e) => e.dayBucket == bucket).toList();
    if (kind == OfflineEventKind.checkIn) {
      final existing = sameDay.where(
        (e) => e.kind == OfflineEventKind.checkIn,
      );
      if (existing.isNotEmpty) {
        throw AppException(
          message:
              'Check-in is already saved on this device for today. '
              'It will sync when you are back online.',
        );
      }
      return;
    }
    // Check-out: an existing local check-out blocks a second one.
    if (sameDay.any((e) => e.kind == OfflineEventKind.checkOut)) {
      throw AppException(
        message:
            'Check-out is already saved on this device for today. '
            'It will sync when you are back online.',
      );
    }
    // Evidence of the earlier check-in: a live local check-in row, or
    // the locally known (cached server) today record. Server-side rules
    // stay the final backstop at sync; manufacturing a check-in here is
    // forbidden.
    int? checkInMs;
    final localIn = sameDay.where((e) => e.kind == OfflineEventKind.checkIn);
    if (localIn.isNotEmpty) {
      checkInMs = localIn.first.deviceEventTimeMs;
    } else if (todayRecordEvidence?.checkInTime != null &&
        todayRecordEvidence?.checkOutTime == null) {
      checkInMs = todayRecordEvidence!.checkInTime!.millisecondsSinceEpoch;
    }
    if (checkInMs == null) {
      throw AppException(
        message:
            'No check-in found for today on this device. '
            'Check-out needs a prior check-in: reconnect so today\u2019s '
            'record can load, then try again.',
      );
    }
    if (eventTime.millisecondsSinceEpoch < checkInMs) {
      throw AppException(
        message: 'Check-out cannot be earlier than check-in.',
      );
    }
  }

  /// Persists captured photo evidence for a bound event. Native
  /// targets store a .jpg file beside the offline database (see
  /// [photoStore] default); Web stores the bytes inline in the
  /// IndexedDB-backed SQLite database. Returns the stored reference
  /// (`photoLocalPath`), which both variants read back transparently
  /// at sync time through the same gateway.
  Future<String> _persistPhoto({
    required XFile photo,
    required String ownerUid,
    required String eventId,
  }) async {
    try {
      return await photoStore.persist(
        photo: photo,
        ownerUid: ownerUid,
        eventId: eventId,
        directory: await photoDirectory(),
      );
    } catch (e) {
      throw AppException(
        message: 'Could not store the photo on this device. ${friendlyErrorMessage(e)}',
        originalException: e is Exception ? e : null,
      );
    }
  }

  String _eligibilityMessage(OfflineDenyReason? reason) {
    switch (reason) {
      case OfflineDenyReason.noFirebaseUser:
        return 'Please sign in first. First-time login needs internet.';
      case OfflineDenyReason.noSession:
        return 'No offline session on this device. Sign in online once first.';
      case OfflineDenyReason.uidMismatch:
        return 'This device is prepared for a different account. Please sign in online to continue.';
      case OfflineDenyReason.inactiveAccount:
        return 'This account is deactivated. Please contact your admin.';
      case OfflineDenyReason.deviceUnreadable:
        return 'Could not read this device. Please contact your administrator.';
      case OfflineDenyReason.bindingMismatch:
        return 'This account is linked to another device. Please contact your administrator to reset it.';
      case OfflineDenyReason.sitesMissing:
        return 'No site configuration on this device. Reconnect to refresh, then try again.';
      case OfflineDenyReason.sitesEmpty:
        return 'No active attendance sites. Contact your admin.';
      case OfflineDenyReason.sitesExpired:
        return 'The site configuration is too old. Reconnect to refresh, then try again.';
      case OfflineDenyReason.databaseError:
      case null:
        return 'Local data is unavailable. Please try again.';
    }
  }

  static String _dayBucketFor(DateTime time) {
    final local = time.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

/// Accepted GPS pick: the qualifying fix plus snapshot metadata.
class _SitePick {
  final SiteModel site;
  final double latitude;
  final double longitude;
  final double accuracy;
  final int siteCachedAtMs;

  const _SitePick({
    required this.site,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.siteCachedAtMs,
  });
}
