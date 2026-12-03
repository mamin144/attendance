import 'dart:async';
import 'dart:convert';

import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:ntp/ntp.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/features/attendance/offline/attendance_sync_suppression.dart';
import 'package:attendance/features/attendance/offline/attendance_tx_store.dart';
import 'package:attendance/features/attendance/offline/offline_database.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_queue.dart';
import 'package:attendance/features/attendance/offline/offline_photo_gateway.dart';
import 'package:attendance/features/attendance/offline/offline_session_store.dart';
import 'package:attendance/features/attendance/offline/offline_tx.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:sqflite/sqflite.dart';

/// Result of one bounded synchronization batch. Data only; the caller
/// (cubit/UI) maps fields to user-facing messages.
class SyncBatchResult {
  /// False when the engine did nothing (busy, no session, DB down).
  final bool ran;

  /// True when another sync was already running (this call skipped).
  final bool busy;

  final int synced;
  final int reviewed;
  final int pendingLeft;

  /// Stopped for transient trouble with work remaining; safe to retry
  /// on the next trigger.
  final bool deferredTransient;

  /// Account/profile gate failed (missing/inactive profile).
  final bool authBlocked;

  /// Circuit breaker tripped after consecutive transient failures.
  final bool stoppedEarly;

  /// Server truth says this device no longer holds the binding (admin
  /// unbind or rebind to another device). The batch stopped without
  /// touching the queue: events stay pending and no attempts were
  /// burned. The caller (cubit) surfaces the invalidation; the shell
  /// watcher signs the device out.
  final bool sessionInvalidated;

  /// Unexpected engine failure (never thrown; reported, not crashed).
  final String? engineError;

  const SyncBatchResult({
    required this.ran,
    this.busy = false,
    this.synced = 0,
    this.reviewed = 0,
    this.pendingLeft = 0,
    this.deferredTransient = false,
    this.authBlocked = false,
    this.stoppedEarly = false,
    this.sessionInvalidated = false,
    this.engineError,
  });
}

/// Profile-gate outcome for one batch (one bounded read per batch).
///
/// `bindingMoved` is the FRESH server-side verdict: the profile's
/// `boundDeviceId` no longer points at this device. It is deliberately
/// distinct from `transient` (retryable trouble) — a moved binding never
/// heals by retrying, only by the explicit re-login flow.
enum _ProfileGate { ok, missingOrInactive, transient, bindingMoved }

/// Foreground-only offline synchronization engine (P3).
///
/// Never throws: every failure mode folds into [SyncBatchResult].
/// Never uploads another account's rows (owner filter + per-event
/// check). Never rewrites accepted data (transaction decider). Never
/// marks `synced` without verified server acceptance.
class OfflineSyncService {
  final Future<Database> Function() openDatabase;
  final String? Function() currentUid;
  final Future<UserModel?> Function(String uid) readProfile;
  final DeviceIdentityProvider deviceIds;
  final Future<List<SiteModel>> Function() readSites;
  final AttendanceTxStore? _txStoreOverride;
  AttendanceTxStore? _txStore;
  final int Function() clockMs;
  final Future<String?> Function({
    required String ownerUid,
    required OfflineEvent event,
  })
  uploadPhoto;

  /// Device-minus-true clock offset in ms (NTP sign convention), or
  /// null when unreachable. One bounded probe per batch; null means
  /// "unknown" — never treated as agreement.
  final Future<int?> Function() ntpProbe;

  /// Agreed bounds: at most 20 events per batch, 10 attempts per event,
  /// exponential backoff 1s..15s, circuit breaker after 3 consecutive
  /// transient failures.
  static const int maxBatchEvents = OfflineTimePolicy.maxBatchEvents;
  static const int maxAttemptsPerEvent = OfflineTimePolicy.maxAttemptsPerEvent;
  static const int maxConsecutiveTransient = 3;
  static const int backoffBaseMs = 1000;
  static const int backoffCapMs = 15000;

  /// Process-level guard: two workers never upload concurrently
  /// (in addition to per-event transactional queue states).
  static bool _running = false;

  OfflineSyncService({
    Future<Database> Function()? openDatabase,
    String? Function()? currentUid,
    Future<UserModel?> Function(String uid)? readProfile,
    this.deviceIds = const DeviceIdentityProvider(),
    Future<List<SiteModel>> Function()? readSites,
    AttendanceTxStore? txStore,
    int Function()? clockMs,
    Future<String?> Function({
      required String ownerUid,
      required OfflineEvent event,
    })?
    uploadPhoto,
    Future<int?> Function()? ntpProbe,
  }) : openDatabase = openDatabase ?? OfflineDatabase.open,
       currentUid = currentUid ?? _defaultUid,
       readProfile = readProfile ?? _defaultReadProfile,
       readSites = readSites ?? _defaultReadSites,
       _txStoreOverride = txStore,
       clockMs = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       uploadPhoto = uploadPhoto ?? _defaultUploadPhoto,
       ntpProbe = ntpProbe ?? _defaultNtpProbe;

  /// Transaction store, resolved lazily so constructing the service
  /// never touches Firebase (important for tests and for pre-login
  /// startup paths; production resolves it on first sync, when
  /// Firebase is initialized).
  AttendanceTxStore get txStore =>
      _txStore ??= _txStoreOverride ?? FirestoreAttendanceTxStore();

  static String? _defaultUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static Future<UserModel?> _defaultReadProfile(String uid) async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    if (!doc.exists) return null;
    return UserModel.fromFirestore(doc);
  }

  static Future<List<SiteModel>> _defaultReadSites() {
    return SiteService().getSites(activeOnly: true);
  }

  static Future<String?> _defaultUploadPhoto({
    required String ownerUid,
    required OfflineEvent event,
  }) async {
    final photoRef = event.photoLocalPath;
    if (photoRef == null) return null;
    final ref = FirebaseStorage.instance.ref(
      companyStoragePath(
        event.companyId ?? CompanyScope.requireId,
        'attendance/$ownerUid/offline/${event.eventId}.jpg',
      ),
    );
    // Byte-level upload through the shared photo gateway: on native
    // targets the reference is a file beside the offline database, on
    // Web it is an inline blob row in the IndexedDB-backed SQLite —
    // either way the platform channel reads its bytes without dart:io
    // in browser code.
    await ref.putData(await OfflinePhotoStore().read(photoRef));
    return ref.getDownloadURL();
  }

  static Future<int?> _defaultNtpProbe() async {
    try {
      return await NTP.getNtpOffset(timeout: const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  Future<SyncBatchResult> synchronize({int maxEvents = maxBatchEvents}) {
    // Export-test kill switch (see attendance_sync_suppression.dart):
    // the flag build must be able to open Reports and export Excel with
    // ZERO attendance uploads. Returns the same silent "skipped" result
    // busy-triggered callers already handle. Queue untouched.
    if (attendanceSyncSuppressedForExportTest) {
      logSuppressedAttendanceSync('OfflineSyncService.synchronize');
      return Future.value(const SyncBatchResult(ran: false, busy: true));
    }
    return _synchronize(maxEvents: maxEvents);
  }

  Future<SyncBatchResult> _synchronize({required int maxEvents}) async {
    if (_running) {
      return const SyncBatchResult(ran: false, busy: true);
    }
    _running = true;
    try {
      return await _runBatch(maxEvents: maxEvents);
    } catch (e) {
      return SyncBatchResult(ran: false, engineError: e.toString());
    } finally {
      _running = false;
    }
  }

  Future<SyncBatchResult> _runBatch({required int maxEvents}) async {
    String? uid;
    try {
      uid = currentUid();
    } catch (_) {
      uid = null;
    }
    if (uid == null || uid.isEmpty) {
      return const SyncBatchResult(ran: false);
    }

    late final Database db;
    try {
      db = await openDatabase();
    } catch (_) {
      return const SyncBatchResult(ran: false);
    }
    try {
      final queue = OfflineQueue(db);
      // Only events of the ACTIVE company are judged now: sites, profile
      // and rules all belong to it. Events recorded in another company
      // wait, untouched, until that company is active again (only the
      // owner can switch). Pre-v5 rows (no company) belong to the active
      // one.
      final active = CompanyScope.currentId;
      final all = (await queue.pendingForOwner(uid))
          .where((e) => e.companyId == null || e.companyId == active)
          .toList();
      if (all.isEmpty) {
        return const SyncBatchResult(ran: true);
      }
      final batch = _ordered(all).take(maxEvents).toList();
      final totalPending = all.length;

      // One device-identity read per batch (shared by the fresh-binding
      // gate below and the cached-binding check after it).
      String? deviceId;
      try {
        deviceId = (await deviceIds.current()).id;
      } catch (_) {
        deviceId = null;
      }

      // One bounded profile read per batch.
      final gate = await _profileGate(uid, deviceId);
      if (gate == _ProfileGate.bindingMoved) {
        // Server truth: this device no longer holds the binding (admin
        // unbind or rebind elsewhere). Stop WITHOUT burning attempts or
        // writing anything — events stay pending on disk; the caller
        // surfaces the invalidation and the shell watcher signs out.
        return SyncBatchResult(
          ran: true,
          sessionInvalidated: true,
          pendingLeft: totalPending,
        );
      }
      if (gate == _ProfileGate.transient) {
        return SyncBatchResult(
          ran: true,
          deferredTransient: true,
          pendingLeft: totalPending,
        );
      }
      if (gate == _ProfileGate.missingOrInactive) {
        var reviewed = 0;
        for (final event in batch) {
          await queue.markNeedsReview(
            event.eventId,
            reason: 'Account is no longer active. Contact your admin.',
          );
          reviewed++;
        }
        return SyncBatchResult(
          ran: true,
          reviewed: reviewed,
          pendingLeft: totalPending - reviewed,
          authBlocked: true,
        );
      }

      // Cached-binding recheck (defense in depth on the local session
      // store). A mismatch defers (rebind-at-login may fix it) without
      // burning attempts or writing anything.
      if (!await _bindingOk(db, uid, deviceId)) {
        return SyncBatchResult(
          ran: true,
          deferredTransient: true,
          pendingLeft: totalPending,
        );
      }

      // One bounded site refresh per batch.
      List<SiteModel>? sites;
      try {
        sites = await readSites();
      } catch (_) {
        sites = null;
      }
      if (sites == null) {
        return SyncBatchResult(
          ran: true,
          deferredTransient: true,
          pendingLeft: totalPending,
        );
      }
      final siteById = {for (final s in sites) s.id: s};

      // One bounded clock probe per batch. A known offset lets window
      // checks and denial classification use true time; null keeps the
      // device clock with explicitly weaker conclusions.
      int? clockOffsetMs;
      try {
        clockOffsetMs = await ntpProbe();
      } catch (_) {
        clockOffsetMs = null;
      }
      final effectiveNow = clockMs() - (clockOffsetMs ?? 0);

      var synced = 0;
      var reviewed = 0;
      var consecutiveTransient = 0;
      var stoppedEarly = false;

      for (final event in batch) {
        // Owner isolation, checked again per event (defense in depth).
        if (event.ownerUid != uid) continue;
        if (event.attempts >= maxAttemptsPerEvent) {
          await queue.markNeedsReview(
            event.eventId,
            reason: 'Upload retry limit reached. Contact your admin.',
          );
          reviewed++;
          continue;
        }
        if (event.siteCacheStale) {
          await queue.markNeedsReview(
            event.eventId,
            reason:
                'Site configuration was stale when recorded. '
                'Needs admin review.',
          );
          reviewed++;
          continue;
        }
        final site = siteById[event.siteId];
        if (site == null || !site.isActive || !_siteMatches(site, event)) {
          await queue.markNeedsReview(
            event.eventId,
            reason:
                'Site configuration changed or is unavailable. '
                'Needs admin review.',
          );
          reviewed++;
          continue;
        }
        if (!_withinWindow(event, nowMs: effectiveNow)) {
          await queue.markNeedsReview(
            event.eventId,
            reason:
                'Event time is outside the allowed upload window. '
                'Needs admin review.',
          );
          reviewed++;
          continue;
        }

        // One attempt is burned per upload cycle, however it ends.
        await queue.setUploading(event.eventId);
        await queue.recordAttempt(event.eventId);
        final outcome = await _attemptUpload(
          queue,
          uid,
          event,
          clockOffsetMs: clockOffsetMs,
        );
        switch (outcome) {
          case _CycleOutcome.synced:
            await queue.markSynced(event.eventId, syncedAtMs: clockMs());
            await _deleteLocalPhoto(event);
            synced++;
            consecutiveTransient = 0;
          case _CycleOutcome.review:
            // Reason already persisted by the specific check above or
            // below; just count it here.
            reviewed++;
            consecutiveTransient = 0;
          case _CycleOutcome.transient:
            await queue.requeue(event.eventId);
            consecutiveTransient++;
            if (consecutiveTransient >= maxConsecutiveTransient) {
              stoppedEarly = true;
              break;
            }
            await _backoff(consecutiveTransient);
        }
      }

      return SyncBatchResult(
        ran: true,
        synced: synced,
        reviewed: reviewed,
        pendingLeft: totalPending - synced - reviewed,
        deferredTransient: stoppedEarly,
        stoppedEarly: stoppedEarly,
      );
    } finally {
      await db.close();
    }
  }

  /// One upload cycle for a single event. Permanent outcomes persist
  /// their own review reasons; transient trouble returns transient.
  ///
  /// Denial classification is evidence-based, never assumed: only a
  /// fresh small clock offset proves the denial is NOT clock skew (and
  /// therefore a confirmed authorization failure → immediate review).
  /// An unknown or large offset keeps the event pending under the
  /// attempt cap with an honest "possible clock difference" note.
  Future<_CycleOutcome> _attemptUpload(
    OfflineQueue queue,
    String uid,
    OfflineEvent event, {
    required int? clockOffsetMs,
  }) async {
    // The event syncs into the company it was recorded in. Rows from
    // before multi-company fall back to the active company; with neither
    // the event stays queued (never written to an unknown company).
    final companyId = event.companyId ?? CompanyScope.currentId;
    if (companyId == null) {
      await queue.noteError(
        event.eventId,
        'No company for this record — will retry after sign-in.',
      );
      return _CycleOutcome.transient;
    }
    String? photoUrl;
    if (event.photoLocalPath != null) {
      try {
        photoUrl = await uploadPhoto(ownerUid: uid, event: event);
      } catch (_) {
        await queue.noteError(
          event.eventId,
          'Photo upload failed — will retry automatically.',
        );
        return _CycleOutcome.transient;
      }
    }
    TxUploadOutcome outcome;
    try {
      outcome = event.kind == OfflineEventKind.checkIn
          ? await txStore.runCheckIn(
              docId: event.serverDocId,
              companyId: companyId,
              event: _checkInOf(event, photoUrl),
            )
          : await txStore.runCheckOut(
              docId: event.serverDocId,
              companyId: companyId,
              event: _checkOutOf(event, photoUrl),
            );
    } on TxStoreException catch (e) {
      // A refusal may be the server's build floor (clientBuildOk): let the
      // update gate re-read the policy. It blocks only if the policy says so.
      if (e.kind == TxStoreFailure.denied) AppUpdateSignal.requestRecheck();
      if (e.kind == TxStoreFailure.denied &&
          clockOffsetMs != null &&
          clockOffsetMs.abs() <= OfflineTimePolicy.clockSkewToleranceMs) {
        await queue.markNeedsReview(
          event.eventId,
          reason: 'The server refused this event. Kept for admin review.',
        );
        return _CycleOutcome.review;
      }
      await queue.noteError(
        event.eventId,
        e.kind == TxStoreFailure.denied
            ? 'Server refused the write — possible device clock '
                  'difference. Will retry automatically.'
            : 'Upload failed — will retry automatically.',
      );
      return _CycleOutcome.transient;
    } catch (_) {
      await queue.noteError(
        event.eventId,
        'Upload failed — will retry automatically.',
      );
      return _CycleOutcome.transient;
    }
    switch (outcome) {
      case TxUploadOutcome.written:
      case TxUploadOutcome.alreadyAccepted:
        return _CycleOutcome.synced;
      case TxUploadOutcome.conflict:
        await queue.markNeedsReview(
          event.eventId,
          reason:
              'Conflicts with an already accepted record. '
              'Needs admin review.',
        );
        return _CycleOutcome.review;
      case TxUploadOutcome.noCheckIn:
        await queue.markNeedsReview(
          event.eventId,
          reason:
              'No accepted check-in found for this check-out. '
              'Needs admin review.',
        );
        return _CycleOutcome.review;
    }
  }

  /// Deterministic order: day bucket, check-in before check-out,
  /// original event time to break ties.
  List<OfflineEvent> _ordered(List<OfflineEvent> events) {
    final sorted = List<OfflineEvent>.of(events);
    sorted.sort((a, b) {
      final day = a.dayBucket.compareTo(b.dayBucket);
      if (day != 0) return day;
      final kind = a.kind.index.compareTo(b.kind.index);
      if (kind != 0) return kind;
      return a.deviceEventTimeMs.compareTo(b.deviceEventTimeMs);
    });
    return sorted;
  }

  Future<_ProfileGate> _profileGate(String uid, String? deviceId) async {
    UserModel? profile;
    try {
      profile = await readProfile(uid);
    } catch (_) {
      return _ProfileGate.transient;
    }
    if (profile == null || !profile.isActive) {
      return _ProfileGate.missingOrInactive;
    }
    // FRESH server-side binding check. The cached-session check
    // (_bindingOk) alone passes a stale device after an admin unbind,
    // because nothing rewrites that device's local cache; only the
    // profile read reflects the revoked binding.
    if (deviceId == null) {
      // Local identity unreadable: the comparison is impossible, so the
      // batch defers (same disposition as the cached check failing) —
      // it never invalidates on local trouble.
      return _ProfileGate.transient;
    }
    final bound = profile.boundDeviceId;
    if (bound == null || bound.isEmpty || bound != deviceId) {
      return _ProfileGate.bindingMoved;
    }
    return _ProfileGate.ok;
  }

  Future<bool> _bindingOk(Database db, String uid, String? deviceId) async {
    try {
      final session = await OfflineSessionStore(db).getSession();
      final cachedBinding = session?.boundDeviceId;
      if (cachedBinding == null || cachedBinding.isEmpty) return false;
      if (session != null && session.uid != uid) return false;
      if (deviceId == null) return false;
      return cachedBinding == deviceId;
    } catch (_) {
      return false;
    }
  }

  bool _siteMatches(SiteModel site, OfflineEvent event) {
    // Circle sites: identical legacy comparison (lat/lng/radius).
    // Polygon sites: the drawn ring must also agree, otherwise the
    // cached configuration changed since the event was recorded.
    if (site.isPolygonZone) {
      final serialized = jsonEncode(site.polygon
          .map((p) => {'lat': p.latitude, 'lng': p.longitude})
          .toList());
      return site.latitude == event.siteLatitude &&
          site.longitude == event.siteLongitude &&
          serialized == event.sitePolygon;
    }
    return site.latitude == event.siteLatitude &&
        site.longitude == event.siteLongitude &&
        site.radiusMeters == event.siteRadiusMeters;
  }

  bool _withinWindow(OfflineEvent event, {required int nowMs}) {
    final t = event.deviceEventTimeMs;
    return t >= nowMs - OfflineTimePolicy.maxAgeMs &&
        t <= nowMs + OfflineTimePolicy.futureToleranceMs;
  }

  Future<void> _backoff(int consecutiveTransient) async {
    var delay = backoffBaseMs;
    for (var i = 1; i < consecutiveTransient; i++) {
      delay *= 2;
    }
    if (delay > backoffCapMs) delay = backoffCapMs;
    await Future.delayed(Duration(milliseconds: delay));
  }

  PendingCheckIn _checkInOf(OfflineEvent event, String? photoUrl) {
    return PendingCheckIn(
      eventId: event.eventId,
      ownerUid: event.ownerUid,
      userName: event.userName,
      department: event.department,
      dayBucketMs: _bucketMs(event),
      eventTimeMs: event.deviceEventTimeMs,
      latitude: event.latitude,
      longitude: event.longitude,
      photoUrl: photoUrl,
      siteId: event.siteId,
      siteName: event.siteName,
      face: event.face,
    );
  }

  PendingCheckOut _checkOutOf(OfflineEvent event, String? photoUrl) {
    return PendingCheckOut(
      eventId: event.eventId,
      ownerUid: event.ownerUid,
      eventTimeMs: event.deviceEventTimeMs,
      latitude: event.latitude,
      longitude: event.longitude,
      photoUrl: photoUrl,
      siteId: event.siteId,
      siteName: event.siteName,
      face: event.face,
    );
  }

  /// Reconstructs the frozen daily identity. The epoch suffix of the
  /// deterministic document id (`<uid>_<localMidnightMs>`) is the
  /// source of truth: unlike re-parsing the day string with the
  /// *current* device timezone, it cannot shift under a later timezone
  /// change or delayed retry. Falls back to string math only for
  /// malformed ids (never observed; defensive).
  int _bucketMs(OfflineEvent event) {
    final parts = event.serverDocId.split('_');
    if (parts.length == 2) {
      final epoch = int.tryParse(parts[1]);
      if (epoch != null) return epoch;
    }
    final d = event.dayBucket.split('-');
    return DateTime(
      int.parse(d[0]),
      int.parse(d[1]),
      int.parse(d[2]),
    ).millisecondsSinceEpoch;
  }

  Future<void> _deleteLocalPhoto(OfflineEvent event) async {
    final photoRef = event.photoLocalPath;
    if (photoRef == null) return;
    // Shared gateway: native deletes the evidence file; Web drops the
    // inline blob row. Best-effort in both cases.
    try {
      await OfflinePhotoStore().delete(photoRef);
    } catch (_) {
      // Best-effort hygiene only.
    }
  }
}

enum _CycleOutcome { synced, review, transient }
