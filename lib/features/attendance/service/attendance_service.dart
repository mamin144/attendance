import 'package:attendance/features/face/core/face_check_result.dart';
import 'dart:typed_data';
import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/client_build.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/service/mock_azure_face_api.dart';
import 'package:attendance/features/attendance/service/mock_geolocator.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:ntp/ntp.dart';

/// Service handling all attendance operations.
///
/// Phase 2: real GPS positions flow in from the caller (the cubit obtains
/// them via the platform geolocator). Site validation always resolves the
/// nearest ACTIVE site; the fixed single-office constants are no longer
/// used for validation.
///
/// WP-02: face verification is retired. The preserved camera/face code is a
/// presence-only detection demo (it counts faces, never proves identity), and
/// it is bypassed while [requirePhoto] is false. No active path may write
/// `checkInVerified`/`checkOutVerified` as `true`; those flags mean face
/// verification and stay `false`.
class AttendanceService {
  // Nullable overrides + lazy defaults keep the existing constructor
  // convention while allowing test fakes to subclass without touching
  // Firebase instances (same seam as SiteService).
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseStorage? _storageOverride;
  final SiteService _siteService;

  /// 🧪 Testing mode - uses mocks instead of real APIs.
  /// Defaults to production (false). Tests enable it explicitly; nothing
  /// enables it implicitly from production code paths.
  static bool _useTestingMode = false;

  /// 🧪 Mock-only mode - completely skip Firestore for testing UI
  static bool _useMockOnly = false;

  /// 📷 Photo-capture gate. False = GPS-only attendance (current policy).
  /// True restores the preserved camera flow, whose face step is a
  /// presence-only detector: it can reject a photo with no face, but it must
  /// never be treated as identity verification or produce a `true`
  /// verification flag. Face code (mock + real stub) is preserved, never
  /// deleted; verification itself is retired.
  static bool _requirePhoto = false;

  static bool get requirePhoto => _requirePhoto;

  AttendanceService({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    SiteService? siteService,
  }) : _firestoreOverride = firestore,
       _storageOverride = storage,
       _siteService = siteService ?? SiteService();

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  /// Enable/disable testing mode
  static void setTestingMode(bool enabled) {
    _useTestingMode = enabled;
    MockAzureFaceApi.setDebugMode(enabled);
    MockGeolocator.setDebugMode(enabled);

    if (enabled) {
      print('🧪 ========== TESTING MODE ENABLED ==========');
      print('🧪 Using mock Azure Face API');
      print('🧪 Using mock Geolocator');
      print('🧪 Ready to test without real credentials');
      print('🧪 ==========================================');
    } else {
      print('✅ Production mode - using real APIs');
    }
  }

  /// Enable/disable photo requirement (GPS-only test when false).
  static void setRequirePhoto(bool required) {
    _requirePhoto = required;
  }

  /// Enable mock-only mode (skip Firestore entirely for UI testing)
  static void setMockOnlyMode(bool enabled) {
    _useMockOnly = enabled;
    if (enabled) {
      print('⚡ ===== MOCK-ONLY MODE ENABLED =====');
      print('⚡ Firestore is SKIPPED');
      print('⚡ Perfect for UI testing without backend');
      print('⚡ ====================================');
    }
  }

  /// Preview resolution for display: nearest active site regardless of
  /// radius (never throws for out-of-range). Throws only when no active
  /// site exists ([NoActiveSitesException]).
  ///
  /// [accuracy] is the GPS accuracy of the fix (meters); it is folded into
  /// the [SiteMatch] so the UI can render the same verdict the guard uses.
  Future<SiteMatch> previewNearestSite(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) async {
    final all = await _siteService.getSites(activeOnly: true);
    final sites = allowedSiteIds.isEmpty
        ? all
        : all.where((s) => allowedSiteIds.contains(s.id)).toList();
    return SiteService.resolveNearest(
      latitude: location.latitude,
      longitude: location.longitude,
      sites: sites,
      accuracyMeters: accuracy,
    );
  }

  /// Resolve a GPS position to the nearest active site.
  ///
  /// Always fresh (authoritative for the action being performed).
  /// Throws when no active site exists, or when the accuracy-aware
  /// verdict is not [SiteRangeVerdict.inside]:
  /// - [SiteBoundaryException] — the accuracy circle straddles the radius
  /// - [OutsideSiteRangeException] — confidently outside
  /// Inactive sites are never valid.
  Future<SiteMatch> resolveNearestSite(
    GeoPoint location, {
    double? accuracy,
    List<String> allowedSiteIds = const [],
  }) async {
    final match = await previewNearestSite(
      location,
      accuracy: accuracy,
      allowedSiteIds: allowedSiteIds,
    );
    final isPolygonZone = match.site.isPolygonZone;
    switch (match.rangeVerdict) {
      case SiteRangeVerdict.boundary:
        // Polygon zones quote the zone boundary; circles quote the
        // radius. The assertable phrases are identical in both variants.
        if (isPolygonZone) {
          throw SiteBoundaryException.polygon(
            siteName: match.site.name,
            distanceMeters: match.distanceMeters,
            accuracyMeters: match.accuracyMeters,
          );
        }
        throw SiteBoundaryException(
          siteName: match.site.name,
          distanceMeters: match.distanceMeters,
          radiusMeters: match.site.radiusMeters,
          accuracyMeters: match.accuracyMeters,
        );
      case SiteRangeVerdict.outside:
        if (isPolygonZone) {
          throw OutsideSiteRangeException.polygon(
            siteName: match.site.name,
            distanceMeters: match.distanceMeters,
            accuracyMeters: match.accuracyMeters,
          );
        }
        throw OutsideSiteRangeException(
          siteName: match.site.name,
          distanceMeters: match.distanceMeters,
          radiusMeters: match.site.radiusMeters,
          accuracyMeters: match.accuracyMeters,
        );
      case SiteRangeVerdict.inside:
        return match;
    }
  }

  /// Pure guard: fails when the user already checked in today.
  static void ensureNoDuplicateCheckIn(AttendanceRecord? existing) {
    if (existing != null && existing.checkInTime != null) {
      throw AppException(
        message:
            'Already checked in today at ${_formatTimeStatic(existing.checkInTime!)}',
      );
    }
  }

  /// Pure guard: fails when there is no check-in to check out from,
  /// or when already checked out.
  static void ensureCanCheckOut(AttendanceRecord? record) {
    if (record == null || record.checkInTime == null) {
      throw AppException(message: 'No check-in record found for today.');
    }
    if (record.checkOutTime != null) {
      throw AppException(
        message:
            'Already checked out today at ${_formatTimeStatic(record.checkOutTime!)}',
      );
    }
  }

  /// Pure invariant: a verification claim is only meaningful when the punch
  /// it describes exists.
  ///
  /// `checkInVerified`/`checkOutVerified` mean face verification, so neither
  /// can be `true` (and no local state can be [AttendanceVerificationState
  /// .verified]) when the matching time is `null`. Active paths always pass
  /// `false`; this guard turns a reintroduced `true` into an immediate,
  /// testable failure instead of an unverifiable stored claim.
  static void ensureVerificationEvidenceSane(AttendanceRecord record) {
    final checkInClaimed =
        record.checkInVerified ||
        record.checkInVerification.state ==
            AttendanceVerificationState.verified;
    if (checkInClaimed && record.checkInTime == null) {
      throw AppException(
        message: 'Verification cannot be recorded without a check-in time.',
      );
    }

    final checkOutClaimed =
        record.checkOutVerified ||
        record.checkOutVerification.state ==
            AttendanceVerificationState.verified;
    if (checkOutClaimed && record.checkOutTime == null) {
      throw AppException(
        message: 'Verification cannot be recorded without a check-out time.',
      );
    }
  }

  /// The only fields a check-out is allowed to write.
  ///
  /// Mirrors the allowlist in `firestore.rules` (`attendanceUpdateOk`).
  /// Changing one requires changing the other: anything outside this set is
  /// rejected by the rules, and that is exactly what freezes `checkInTime`,
  /// `date` and `createdAt` after the fact.
  static const List<String> checkOutWriteKeys = [
    'checkOutTime',
    'checkOutLocation',
    'checkOutPhotoUrl',
    'checkOutSiteId',
    'checkOutSiteName',
    'checkOutVerified',
    // Build stamp for the rules' mandatory-update floor (clientBuildOk).
    'checkOutClientBuild',
    // On-device face result (faceFieldsOk in the rules).
    'checkOutFaceMethod',
    'checkOutFaceScore',
  ];

  /// Payload for creating an attendance record.
  ///
  /// `checkInTime`/`createdAt` are always [FieldValue.serverTimestamp]: the
  /// device clock is user-writable (Settings > Date & time), so the only
  /// trustworthy time is Firestore's own `request.time`, which is what the
  /// security rules compare against. `date` stays the device-chosen local day
  /// bucket — the rules pin it to the day `request.time` falls in.
  static Map<String, dynamic> checkInWriteMap(
    AttendanceRecord record, {
    FaceCheckResult face = FaceCheckResult.none,
  }) => {
    ...record.toFirestore(),
    // True only for a real on-device face match (rules: faceFieldsOk).
    'checkInVerified': face.verified,
    'checkInFaceMethod': face.method,
    'checkInFaceScore': face.score,
    'checkInTime': FieldValue.serverTimestamp(),
    'createdAt': FieldValue.serverTimestamp(),
    // Installed build, checked by the rules against
    // system/app_version.minimumBuild (clientBuildOk).
    'checkInClientBuild': ClientBuild.value,
  };

  /// Payload for checking out.
  ///
  /// Deliberately only the check-out keys (see [checkOutWriteKeys]) so the
  /// rules' `diff().affectedKeys().hasOnly(...)` passes and a merge write can
  /// never rewrite the check-in side.
  static Map<String, dynamic> checkOutWriteMap({
    required GeoPoint location,
    required String? photoUrl,
    required String siteId,
    required String siteName,
    FaceCheckResult face = FaceCheckResult.none,
  }) => {
    'checkOutTime': FieldValue.serverTimestamp(),
    'checkOutLocation': location,
    'checkOutPhotoUrl': photoUrl,
    'checkOutSiteId': siteId,
    'checkOutSiteName': siteName,
    // True only for a real on-device face match (rules: faceFieldsOk).
    'checkOutVerified': face.verified,
    // Installed build, checked by the rules (clientBuildOk).
    'checkOutClientBuild': ClientBuild.value,
    'checkOutFaceMethod': face.method,
    'checkOutFaceScore': face.score,
  };

  /// True when Firestore refused the write because the security rules
  /// rejected it — for attendance, in practice: device clock != server clock.
  static bool isRulesRejection(Object error) =>
      error.toString().toLowerCase().contains('permission-denied');

  /// Shown when the rules reject a write. The stored times are server-stamped
  /// and always correct; only the claimed day can be wrong, and only when the
  /// OS date/time is out of sync.
  static const String clockMismatchMessage =
      'Your device date/time does not match the server clock, so this '
      'attendance was not recorded. Turn on automatic date & time '
      '(Settings > Date & time) and try again.';

  /// Largest gap tolerated between the OS clock and real (NTP) time.
  ///
  /// Times are server-stamped anyway; this guard rejects a tampered day
  /// bucket *before* writing so the user gets [clockMismatchMessage]
  /// immediately on-device. Genuine drift is seconds; anything above the
  /// threshold means the Settings clock was hand-edited.
  static const Duration maxClockSkew = Duration(minutes: 10);

  /// Test seam for the NTP probe: the device-minus-true offset in
  /// milliseconds (same sign convention as `NTP.getNtpOffset`). Production
  /// asks an NTP server; tests inject fixed offsets or failures.
  static Future<int> Function() clockProbe = () =>
      NTP.getNtpOffset(timeout: const Duration(seconds: 5));

  /// Fails with [clockMismatchMessage] when the OS clock disagrees with real
  /// time by more than [maxClockSkew].
  ///
  /// Fails OPEN when the probe itself is unreachable (offline, captive
  /// portal, blocked UDP): the security rules stay the enforcing backstop,
  /// so an unreachable probe can delay a punch but never forge one.
  static Future<void> ensureClockSane() async {
    late final int offsetMs;
    try {
      offsetMs = await clockProbe().timeout(const Duration(seconds: 8));
    } catch (e) {
      print('⚠️ Clock probe unreachable, continuing: $e');
      return;
    }
    if (offsetMs.abs() > maxClockSkew.inMilliseconds) {
      throw AppException(message: clockMismatchMessage);
    }
  }

  /// Injectable profile read for the binding guard (tests override).
  Future<DocumentSnapshot<Map<String, dynamic>>> Function(String uid)?
  bindingProbe;

  /// Injectable device identity for the binding guard (tests override);
  /// production keeps the const provider below. Same seam pattern as
  /// [bindingProbe] — never changes runtime behavior, default identical.
  DeviceIdentityProvider? bindingIdentityOverride;

  static const DeviceIdentityProvider _bindingDeviceIds =
      DeviceIdentityProvider();

  /// Fresh device-binding guard before protected online writes (Phase
  /// 2.1 single-session work).
  ///
  /// Re-reads the user's profile and compares `boundDeviceId` with THIS
  /// device's identity. A cleared or moved binding fails CLOSED with
  /// [SessionMessages.sessionInvalidated]: the account was rebound
  /// elsewhere (or unbound by an admin) and this device's session is
  /// stale.
  ///
  /// Fails OPEN when the check itself is unavailable (profile unreadable,
  /// identity unreadable, mock mode): identical to the pre-Phase-2.1
  /// behavior, with detection still owned end-to-end by the shell
  /// watcher and the sync engine's fresh-binding gate. The Firestore
  /// rules remain the enforcing backstop either way.
  Future<void> ensureSessionStillBound(String uid) async {
    if (_useMockOnly) return;
    try {
      final identity = await (bindingIdentityOverride ?? _bindingDeviceIds)
          .current();
      final doc = bindingProbe != null
          ? await bindingProbe!(uid)
          : await _firestore
                .collection(AppConstants.usersCollection)
                .doc(uid)
                .get();
      final bound = doc.data()?['boundDeviceId'] as String?;
      if (bound == null || bound.isEmpty || bound != identity.id) {
        throw AppException(message: SessionMessages.sessionInvalidated);
      }
    } on AppException {
      rethrow;
    } catch (e) {
      print('⚠️ Binding re-check unavailable, continuing: $e');
    }
  }

  /// Check-in with GPS site validation.
  ///
  /// When [requirePhoto] is true, [photo] is mandatory and the preserved
  /// face-presence detection flow runs. Detection only proves a face is in
  /// frame; it is not identity verification and never sets a verified flag.
  /// Otherwise the photo is skipped entirely.
  ///
  /// [allowedSiteIds] overrides the assignment snapshot carried by [user].
  /// Callers that keep a live view of the profile (see
  /// [AttendanceCubit]) pass the refreshed list so an admin re-assignment
  /// takes effect without a re-login. Empty means "no restriction".
  Future<AttendanceRecord> checkIn({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    try {
      print('✅ Check-in started');
      // On-device clock guard: reject a hand-edited OS date/time before any
      // site/photo work. Throws AppException, rethrown as-is below.
      await ensureClockSane();
      // Fresh binding guard (Phase 2.1): a device whose binding was
      // unbound or moved elsewhere must not capture new punches.
      await ensureSessionStillBound(user.uid);
      // Authoritative site resolution (fresh, not the UI preview). The
      // caller's live assignment snapshot wins over the login-time one.
      final match = await resolveNearestSite(
        location,
        accuracy: accuracy,
        allowedSiteIds: allowedSiteIds ?? user.assignedSiteIds,
      );
      print(
        '✅ Site resolved: ${match.site.name} '
        '(${match.distanceMeters.toStringAsFixed(0)}m)',
      );

      String? photoUrl;
      if (_requirePhoto) {
        if (photo == null) {
          throw AppException(message: 'A photo is required for check-in.');
        }
        // Get photo bytes and upload
        final photoBytes = await photo.readAsBytes();
        print('✅ Photo bytes read: ${photoBytes.length} bytes');
        photoUrl = _useTestingMode
            ? 'https://via.placeholder.com/200x200?text=CheckIn'
            : await _uploadPhoto(user.uid, photoBytes, 'checkin');
        print('✅ Photo URL obtained: $photoUrl');

        // Detect faces (use mock if testing mode)
        final faceIds = _useTestingMode
            ? await MockAzureFaceApi().detectFaces(photoBytes)
            : await _detectFacesReal(photoBytes);
        print('✅ Face detection result: $faceIds');

        if (faceIds.isEmpty) {
          throw AppException(message: 'No face detected. Please try again.');
        }
      }

      // Get today's record
      final today = _normalizeDate(DateTime.now());
      final existingRecord = await _getTodayRecord(user.uid);
      print('✅ Today\'s record fetched');

      ensureNoDuplicateCheckIn(existingRecord);

      // Create attendance record with the check-in site snapshot.
      // checkInSiteName is a historical snapshot, never a live lookup.
      final record = AttendanceRecord(
        id: '${user.uid}_${today.millisecondsSinceEpoch}',
        userId: user.uid,
        userName: user.name,
        department: user.department,
        date: today,
        checkInTime: DateTime.now(),
        checkInLocation: location,
        checkInPhotoUrl: photoUrl,
        checkInSiteId: match.site.id,
        checkInSiteName: match.site.name,
        distanceFromOffice: match.distanceMeters,
        // True only for a real on-device face match (D-01).
        checkInVerified: face.verified,
        checkInVerification: AttendanceVerification.fromFace(face),
        status: 'present',
        createdAt: DateTime.now(),
      );
      print('✅ Attendance record created: ${record.id}');

      // Defence in depth: a verification claim without its punch is invalid.
      ensureVerificationEvidenceSane(record);

      // Save to Firestore
      print(
        '✅ Saving to Firestore collection: ${AppConstants.attendanceCollection}',
      );
      if (!_useMockOnly) {
        final ref = _firestore
            .companyCollection(AppConstants.attendanceCollection)
            .doc(record.id);
        await ref.set(
          checkInWriteMap(record, face: face),
          SetOptions(merge: true),
        );
        print('✅ Saved to Firestore successfully');
        // checkInTime/createdAt were server-stamped, so [record] still holds
        // device-clock values. Return what the server actually stored.
        final saved = await ref.get();
        if (saved.data() != null) {
          // Carry the in-memory verification state: the persisted flag cannot
          // distinguish this session's "not attempted" from legacy rows.
          return AttendanceRecord.fromFirestore(
            saved,
          ).copyWith(checkInVerification: record.checkInVerification);
        }
      } else {
        print('⚡ MOCK MODE: Skipping Firestore save');
      }

      return record;
    } catch (e) {
      print('❌ Check-in error: $e');
      if (e is AppException) rethrow;
      if (isRulesRejection(e)) {
        // A refusal can also mean this build is below the server floor
        // (clientBuildOk). Ask the update gate to re-read the policy: it
        // blocks only if the policy really says so, so a clock-related
        // denial never locks the employee out.
        AppUpdateSignal.requestRecheck();
        throw AppException(
          message: clockMismatchMessage,
          originalException: e as Exception?,
        );
      }
      throw AppException(
        message: 'Check-in failed. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Check-out with GPS site validation.
  ///
  /// The check-out site is resolved and stored independently: cross-site
  /// checkout (in at A, out at B) is allowed and never overwrites the
  /// check-in snapshot. [allowedSiteIds] has the same meaning as in
  /// [checkIn].
  Future<AttendanceRecord> checkOut({
    required UserModel user,
    XFile? photo,
    required GeoPoint location,
    double? accuracy,
    List<String>? allowedSiteIds,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    try {
      print('✅ Check-out started');
      // Same on-device clock guard as check-in: a forged day must not even
      // reach the rules.
      await ensureClockSane();
      // Fresh binding guard (Phase 2.1), same as check-in.
      await ensureSessionStillBound(user.uid);
      // Authoritative site resolution (fresh, independent of check-in site).
      // The caller's live assignment snapshot wins over the login-time one.
      final match = await resolveNearestSite(
        location,
        accuracy: accuracy,
        allowedSiteIds: allowedSiteIds ?? user.assignedSiteIds,
      );
      print(
        '✅ Site resolved: ${match.site.name} '
        '(${match.distanceMeters.toStringAsFixed(0)}m)',
      );

      String? photoUrl;
      if (_requirePhoto) {
        if (photo == null) {
          throw AppException(message: 'A photo is required for check-out.');
        }
        // Get photo and upload
        final photoBytes = await photo.readAsBytes();
        print('✅ Photo bytes read: ${photoBytes.length} bytes');
        photoUrl = _useTestingMode
            ? 'https://via.placeholder.com/200x200?text=CheckOut'
            : await _uploadPhoto(user.uid, photoBytes, 'checkout');
        print('✅ Photo URL obtained: $photoUrl');
      }

      // Get today's record
      final record = await _getTodayRecord(user.uid);
      print('✅ Today\'s record fetched');
      ensureCanCheckOut(record);
      final current = record!;

      // Update record with checkout (site snapshot independent of check-in).
      final updatedRecord = current.copyWith(
        checkOutTime: DateTime.now(),
        checkOutLocation: location,
        checkOutPhotoUrl: photoUrl,
        checkOutSiteId: match.site.id,
        checkOutSiteName: match.site.name,
        // True only for a real on-device face match (D-01).
        checkOutVerified: face.verified,
        checkOutVerification: AttendanceVerification.fromFace(face),
      );
      print('✅ Attendance record updated: ${current.id}');

      // Defence in depth: a verification claim without its punch is invalid.
      ensureVerificationEvidenceSane(updatedRecord);

      // Save to Firestore
      print(
        '✅ Saving to Firestore collection: ${AppConstants.attendanceCollection}',
      );
      if (!_useMockOnly) {
        final ref = _firestore
            .companyCollection(AppConstants.attendanceCollection)
            .doc(current.id);
        // Minimal map: only the check-out fields (see [checkOutWriteKeys]).
        // Sending the whole record here would touch checkInTime/date and be
        // rejected — and would reopen the "rewrite the clock" hole.
        await ref.set(
          checkOutWriteMap(
            location: location,
            photoUrl: photoUrl,
            siteId: match.site.id,
            siteName: match.site.name,
            face: face,
          ),
          SetOptions(merge: true),
        );
        print('✅ Saved to Firestore successfully');
        // checkOutTime was server-stamped; return the server's answer.
        final saved = await ref.get();
        if (saved.data() != null) {
          // Carry the in-memory verification states so the just-finished
          // punch is not mislabeled as an unknown legacy row.
          return AttendanceRecord.fromFirestore(saved).copyWith(
            checkInVerification: current.checkInVerification,
            checkOutVerification: updatedRecord.checkOutVerification,
          );
        }
      } else {
        print('⚡ MOCK MODE: Skipping Firestore save');
      }

      return updatedRecord;
    } catch (e) {
      print('❌ Check-out error: $e');
      if (e is AppException) rethrow;
      if (isRulesRejection(e)) {
        // A refusal can also mean this build is below the server floor
        // (clientBuildOk). Ask the update gate to re-read the policy: it
        // blocks only if the policy really says so, so a clock-related
        // denial never locks the employee out.
        AppUpdateSignal.requestRecheck();
        throw AppException(
          message: clockMismatchMessage,
          originalException: e as Exception?,
        );
      }
      throw AppException(
        message: 'Check-out failed. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Watch today's attendance record as stream.
  ///
  /// Bounded with limit(50): a single-field where + limit needs no
  /// composite index, and per-user daily history stays tiny.
  Stream<AttendanceRecord?> watchTodayAttendance(String userId) {
    if (_useMockOnly) {
      print('⚡ MOCK MODE: Skipping Firestore stream');
      return Stream.value(null);
    }

    final today = _normalizeDate(DateTime.now());
    final todayString = today.toIso8601String().split('T')[0];

    return _firestore
        .companyCollection(AppConstants.attendanceCollection)
        .where('userId', isEqualTo: userId)
        .limit(50)
        .snapshots()
        .map((snap) {
          final matches = <AttendanceRecord>[];
          for (final doc in snap.docs) {
            final record = AttendanceRecord.fromFirestore(doc);
            final recordDateString = record.date.toIso8601String().split(
              'T',
            )[0];
            if (recordDateString == todayString) {
              matches.add(record);
            }
          }
          return pickTodayRecord(matches);
        })
        .handleError((e) {
          print('⚠️ Error loading attendance: $e');
          return Stream.value(null);
        });
  }

  /// Get today's attendance record (one-time fetch, bounded).
  ///
  /// `today` comes from the device clock on purpose: it is only a *lookup
  /// hint*, never a stored value. If the clock is off by a day this returns
  /// null, the user may attempt a check-in, and `firestore.rules` rejects it
  /// (see [clockMismatchMessage]) — so a wrong clock can lose a punch, but
  /// never forge one.
  Future<AttendanceRecord?> _getTodayRecord(String userId) async {
    if (_useMockOnly) {
      print('⚡ MOCK MODE: Skipping Firestore fetch');
      return null;
    }

    try {
      final today = _normalizeDate(DateTime.now());
      final todayString = today.toIso8601String().split('T')[0];

      final snap = await _firestore
          .companyCollection(AppConstants.attendanceCollection)
          .where('userId', isEqualTo: userId)
          .limit(50)
          .get();

      final matches = <AttendanceRecord>[];
      for (final doc in snap.docs) {
        final record = AttendanceRecord.fromFirestore(doc);
        final recordDateString = record.date.toIso8601String().split('T')[0];
        if (recordDateString == todayString) {
          matches.add(record);
        }
      }
      return pickTodayRecord(matches);
    } catch (e) {
      print('⚠️ Error fetching today\'s record: $e');
      return null;
    }
  }

  /// Upload photo to Firebase Storage
  Future<String> _uploadPhoto(
    String userId,
    Uint8List photoBytes,
    String type,
  ) async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final ref = _storage.ref().child(
        companyStoragePath(
          CompanyScope.requireId,
          'attendance/$userId/${_normalizeDate(DateTime.now()).toIso8601String()}/${type}_$timestamp.jpg',
        ),
      );

      await ref.putData(photoBytes);
      return await ref.getDownloadURL();
    } catch (e) {
      throw AppException(
        message: 'Failed to upload photo. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Detect faces using real Azure API
  Future<List<String>> _detectFacesReal(List<int> imageBytes) async {
    try {
      // TODO: Implement real Azure API call
      // For now, return empty list
      return [];
    } catch (e) {
      throw AppException(
        message: 'Face detection failed. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Deterministic same-day selection (P4.1): when several documents
  /// match one attendance day (normally impossible through the app —
  /// possible only via clock anomalies or crafted writes), returns the
  /// one with the latest check-in time, breaking ties by record id.
  /// Never prefers arbitrarily: the rule is total and documented, the
  /// duplicates themselves stay visible (see ReportBuilder quarantine).
  /// Zero or one match behaves exactly as before (null / the record).
  static AttendanceRecord? pickTodayRecord(List<AttendanceRecord> matches) {
    if (matches.isEmpty) return null;
    if (matches.length == 1) return matches.first;
    final sorted = List<AttendanceRecord>.of(matches)
      ..sort((a, b) {
        final aMs = a.checkInTime?.millisecondsSinceEpoch ?? -1;
        final bMs = b.checkInTime?.millisecondsSinceEpoch ?? -1;
        if (aMs != bMs) return bMs.compareTo(aMs);
        return a.id.compareTo(b.id);
      });
    return sorted.first;
  }

  /// Normalize date to midnight (local time)
  DateTime _normalizeDate(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  /// Static time formatter for the pure guard helpers.
  static String _formatTimeStatic(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }
}
