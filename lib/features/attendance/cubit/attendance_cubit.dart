import 'dart:async';
import 'dart:convert';
import 'package:bloc/bloc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint, listEquals;
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/service/session_restoration.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/model/attendance_record.dart';
import 'package:attendance/features/attendance/model/check_in_attempt.dart';
import 'package:attendance/features/attendance/offline/attendance_sync_suppression.dart';
import 'package:attendance/features/face/core/face_check_result.dart';
import 'package:attendance/features/attendance/offline/connectivity_probe.dart';
import 'package:attendance/features/attendance/offline/offline_capture.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';
import 'package:attendance/features/attendance/offline/offline_policy.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';
import 'package:attendance/features/attendance/security/service/mock_alert_service.dart';
import 'package:attendance/features/attendance/offline/attendance_review_service.dart';
import 'package:attendance/features/attendance/offline/offline_sync.dart';
import 'package:attendance/features/attendance/service/attendance_service.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/polygon_geometry.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/attendance/tracking/model/location_request.dart';
import 'package:attendance/features/attendance/tracking/service/tracking_service.dart';
import 'package:latlong2/latlong.dart';

part 'attendance_state.dart';

/// Provides the current GPS position.
///
/// Production default uses the platform geolocator (one-shot, no
/// streaming). Tests inject a fake (e.g. MockGeolocator helpers).
/// No continuous location tracking exists anywhere in this feature.
typedef PositionProvider = Future<Position> Function();

/// Cubit for managing attendance state
///
/// Responsibilities:
/// - Stream today's attendance status
/// - Handle check-in/check-out operations (GPS + site validation)
/// - Resolve the nearest active site for display (one-shot, on demand)
/// - Handle permission / service-disabled states explicitly
/// - Handle errors gracefully
class AttendanceCubit extends Cubit<AttendanceState> {
  final AttendanceService attendanceService;
  final UserModel currentUser;
  List<String> _allowedSiteIds;

  /// Stream subscription over this user's own profile document so that
  /// admin-side changes to [UserModel.assignedSiteIds] are picked up
  /// immediately (no re-login required) and trigger a fresh
  /// [refreshLocation] pass.
  StreamSubscription<UserModel>? _profileSubscription;

  /// Optional seam for the self-profile stream above. Null resolves the
  /// production [AuthService.watchSelfUser] lazily; tests inject a
  /// controllable stream (same pattern as the connectivity-events
  /// parameter).
  final Stream<UserModel>? _selfProfileStream;

  final PositionProvider _positionProvider;

  /// Optional on-demand tracking responder (Phase 4). Null disables the
  /// feature entirely (e.g. older tests); [autoRespondEnabled] reflects
  /// the account-setup consent + in-app notice.
  final TrackingService? _trackingService;
  final bool autoRespondEnabled;

  /// P2 offline capture seams. Defaults run the production path
  /// (connectivity hint + local SQLite capture); tests inject fakes.
  final ConnectivityProbe _connectivity;
  final OfflineCaptureService _captureService;

  /// Centralized client-side trust decision for location fixes (WP-01).
  /// Injectable so tests can pin a platform's mock-signal capability.
  final LocationTrustEvaluator _locationTrust;

  /// In-flight guard: rapid repeated taps never create duplicate local
  /// events (the SQLite partial unique index is the durable backstop).
  bool _captureInProgress = false;

  /// In-flight guard for queue mutations (discard): rapid repeated taps
  /// share one attempt; the row-level checks inside are the backstop.
  bool _queueOpInProgress = false;

  /// Explicit user-confirmed local discard (P4.1). Removes one queued
  /// row from this device only — never Firestore, never another
  /// account's rows, never an accepted server record. Returns true on
  /// success; emits an error state and returns false otherwise (the
  /// row is preserved). Never throws.
  Future<bool> discardEvent(String eventId) async {
    if (_queueOpInProgress) return false;
    _queueOpInProgress = true;
    try {
      if (isClosed) return false;
      await _captureService.discardEvent(
        eventId: eventId,
        ownerUid: currentUser.uid,
      );
      if (isClosed) return false;
      await _loadLocalOfflineSummary();
      if (isClosed) return false;
      emit(
        state.copyWith(
          status: AttendanceStatus.success,
          successMessage: 'Removed from this device. ✓',
        ),
      );
      _clearMessagesAfterDelay(const Duration(seconds: 4));
      return true;
    } catch (e) {
      if (isClosed) return false;
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: friendlyErrorMessage(e),
        ),
      );
      return false;
    } finally {
      _queueOpInProgress = false;
    }
  }

  /// P3 sync seams. Defaults run the production engine; tests inject
  /// fakes. The connectivity-events subscription (foreground
  /// restoration trigger) is cancelled in [close].
  final OfflineSyncService _syncService;

  /// Admin review round trip (push `needs_review` rows / pull verdicts).
  /// Best-effort by design: it is appended to the existing sync flow and
  /// can never fail that flow.
  final AttendanceReviewService _reviewService;

  /// WP-03 mock-fraud alert logger. Best-effort: a failed alert write
  /// never changes the rejection the employee sees.
  final MockAlertService _mockAlertService;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  StreamSubscription<AttendanceRecord?>? _todaySubscription;
  StreamSubscription<LocationRequest?>? _requestSubscription;
  Timer? _messageTimer;

  /// Identity key of the last request this session responded to.
  /// Guards against duplicate callbacks; restarts re-check the server
  /// state, so a still-pending request is (correctly) answered once.
  String? _lastResponseKey;

  AttendanceCubit({
    required this.attendanceService,
    required this.currentUser,
    PositionProvider? positionProvider,
    TrackingService? trackingService,
    this.autoRespondEnabled = true,
    ConnectivityProbe? connectivity,
    OfflineCaptureService? captureService,
    OfflineSyncService? syncService,
    AttendanceReviewService? reviewService,
    Stream<List<ConnectivityResult>>? connectivityEvents,
    LocationTrustEvaluator? locationTrust,
    MockAlertService? mockAlertService,
    Stream<UserModel>? selfProfileStream,
  }) : _positionProvider = positionProvider ?? _defaultPositionProvider,
       _trackingService = trackingService,
       _connectivity = connectivity ?? ConnectivityPlusProbe(),
       _captureService = captureService ?? OfflineCaptureService(),
       _syncService = syncService ?? OfflineSyncService(),
       _reviewService = reviewService ?? AttendanceReviewService(),
       _locationTrust = locationTrust ?? const LocationTrustEvaluator(),
       _mockAlertService = mockAlertService ?? MockAlertService(),
       _selfProfileStream = selfProfileStream,
       _allowedSiteIds = currentUser.assignedSiteIds,
       super(const AttendanceState()) {
    // NOTE (Phase 2): testing/mock modes are NEVER enabled here.
    // Production runs real GPS + Firestore by default. Tests enable
    // mocks explicitly via AttendanceService.setTestingMode(true).
    _startWatchingToday();
    refreshLocation();
    _startAutoResponse();
    // Admin-side assignment changes must land without a re-login; this
    // watch is best-effort and never affects the punch flow.
    _startProfileWatch();
    // NOTE (P2): no fire-and-forget database work here. The local
    // summary loads awaited at the start of checkIn/checkOut instead,
    // so concurrent opens can never interleave across cubit lifetime.
    // P3: foreground connectivity-restoration trigger (one-shot sync
    // attempts, deduplicated by the engine guard). Stream errors are
    // ignored: triggers are hints, Firestore results decide.
    try {
      _connectivitySubscription =
          (connectivityEvents ?? Connectivity().onConnectivityChanged).listen((
            results,
          ) {
            // The badge must follow the network, not the clock state.
            _setConnected(_resultsIndicateConnection(results));
            syncIfDue();
          }, onError: (_) {});
    } catch (_) {
      // A trigger subscription must never break the cubit.
    }
    // Correct the optimistic default as soon as possible so the badge is
    // truthful on the very first frame the user looks at it.
    unawaited(_refreshConnectivity());
  }

  /// True when at least one non-`none` transport is present. `none` means
  /// the device is genuinely offline; everything else counts as usable,
  /// because connectivity_plus reports transports, not reachability.
  static bool _resultsIndicateConnection(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return !results.every((r) => r == ConnectivityResult.none);
  }

  Future<void> _refreshConnectivity() async {
    try {
      _setConnected(await _connectivity.hasUsableInterface());
    } catch (_) {
      // A failed probe leaves the previous value (fail-safe: the badge is
      // informational, and every real operation re-checks).
    }
  }

  void _setConnected(bool value) {
    if (isClosed) return;
    if (state.isConnected == value) return;
    emit(state.copyWith(isConnected: value));
  }

  /// Best-effort read of the local queue summary for UI state.
  /// Never throws; failures leave the zero defaults in place.
  Future<void> _loadLocalOfflineSummary() async {
    try {
      final summary = await _captureService.localSummary(
        ownerUid: currentUser.uid,
      );
      if (isClosed) return;
      emit(
        state.copyWith(
          pendingOfflineCount: summary.pendingCount,
          hasLocalCheckInToday: summary.hasLocalCheckInToday,
          reviewOfflineCount: summary.reviewCount,
          latestReviewReason: summary.reviewReason,
          pendingEvents: summary.pendingEvents,
          reviewEvents: summary.reviewEvents,
          syncingCount: summary.syncingCount,
          syncedCount: summary.syncedCount,
          reviewApprovedCount: summary.reviewApprovedCount,
          reviewRejectedCount: summary.reviewRejectedCount,
          reviewSubmittedCount: summary.reviewSubmittedCount,
        ),
      );
    } catch (_) {
      // Local-only nicety: online behavior must never depend on it.
    }
  }

  /// Public refresh of the on-device queue summary (pending/review
  /// rows and counts). Used by the queue browser on open so it never
  /// shows a stale snapshot. Best-effort and side-effect free beyond
  /// the state update. Never throws.
  Future<void> refreshQueueSummary() async {
    if (isClosed) return;
    await _loadLocalOfflineSummary();
  }

  /// One admin-review round: publish this device's undecided
  /// `needs_review` rows so an admin can finally see them, then pull back
  /// any verdict and persist it locally (once, one-way).
  ///
  /// Contract: NEVER throws and NEVER blocks the sync it is appended to.
  /// If the `attendance_review_requests` rules are not deployed yet, the
  /// endpoint denies the write, this round reports nothing, and the local
  /// queue keeps its `needs_review` state untouched — exactly the
  /// fail-closed behaviour we want for an undiscovered feature.
  Future<void> _syncAdminReviewRound() async {
    if (isClosed) return;
    // Export-test kill switch: in the flag build the review round (an
    // upload of needs_review rows to attendance_review_requests) never
    // runs at all.
    if (attendanceSyncSuppressedForExportTest) {
      logSuppressedAttendanceSync('AttendanceCubit._syncAdminReviewRound');
      return;
    }
    try {
      await _reviewService.syncFor(ownerUid: currentUser.uid);
    } catch (_) {
      return;
    }
  }

  /// Automatic (quiet) synchronization attempt for foreground triggers
  /// (tab open, resume, connectivity restoration). Reports only
  /// meaningful outcomes; transient trouble and empty queues stay
  /// silent apart from refreshed counts. Never throws.
  Future<void> syncIfDue() async {
    if (isClosed) return;
    // Export-test kill switch: automatic sync (tab entry, resume,
    // connectivity restoration) is fully inert in the flag build.
    if (attendanceSyncSuppressedForExportTest) {
      logSuppressedAttendanceSync('AttendanceCubit.syncIfDue');
      return;
    }
    SyncBatchResult result;
    try {
      result = await _syncService.synchronize();
    } catch (_) {
      return;
    }
    if (isClosed) return;
    await _syncAdminReviewRound();
    if (isClosed) return;
    await _loadLocalOfflineSummary();
    if (isClosed) return;
    if (!result.ran || result.busy) return;
    if (result.engineError != null) return;
    if (result.synced > 0 || result.reviewed > 0) {
      emit(
        state.copyWith(
          status: AttendanceStatus.success,
          successMessage: _syncSummaryMessage(result),
        ),
      );
      _clearMessagesAfterDelay(const Duration(seconds: 4));
    } else if (result.sessionInvalidated) {
      // Server truth: this device lost the binding. Queued events stay
      // pending (nothing was marked); the shell watcher performs the
      // actual sign-out. The message explains why nothing synced.
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: SessionMessages.sessionInvalidated,
        ),
      );
    } else if (result.authBlocked) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage:
              'Sync blocked: this account is no longer eligible. '
              'Contact your admin.',
        ),
      );
    }
    // Transient/deferred/nothing-to-do stays silent by design.
  }

  /// Manual Sync Now: always reports the bounded run's outcome.
  /// Never throws.
  Future<void> syncNow() async {
    if (isClosed) return;
    // Export-test kill switch: the manual "Sync Now" control is inert
    // in the flag build (no queue read, no upload, no status change).
    if (attendanceSyncSuppressedForExportTest) {
      logSuppressedAttendanceSync('AttendanceCubit.syncNow');
      return;
    }
    emit(
      state.copyWith(
        status: AttendanceStatus.syncing,
        errorMessage: null,
        successMessage: null,
      ),
    );
    SyncBatchResult result;
    try {
      result = await _syncService.synchronize();
    } catch (_) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: AttendanceStatus.error,
            errorMessage: 'Sync failed unexpectedly. Please try again.',
          ),
        );
      }
      return;
    }
    if (isClosed) return;
    await _syncAdminReviewRound();
    if (isClosed) return;
    await _loadLocalOfflineSummary();
    if (isClosed) return;
    if (!result.ran) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: result.busy
              ? 'Sync is already running. Please wait.'
              : 'Sync is unavailable right now. Please try again.',
        ),
      );
      return;
    }
    if (result.engineError != null) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: 'Sync failed unexpectedly. Please try again.',
        ),
      );
      return;
    }
    if (result.sessionInvalidated) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: SessionMessages.sessionInvalidated,
        ),
      );
      return;
    }
    if (result.authBlocked) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage:
              'Sync blocked: this account is no longer eligible. '
              'Contact your admin.',
        ),
      );
      return;
    }
    if (result.synced == 0 && result.reviewed == 0 && result.pendingLeft == 0) {
      emit(
        state.copyWith(
          status: AttendanceStatus.success,
          successMessage: 'Everything is already synced. ✓',
        ),
      );
      _clearMessagesAfterDelay(const Duration(seconds: 4));
      return;
    }
    if (result.synced == 0 && result.reviewed == 0) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage:
              'No connection right now — ${result.pendingLeft} '
              'event(s) still pending. Will retry automatically.',
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        status: AttendanceStatus.success,
        successMessage: _syncSummaryMessage(result),
      ),
    );
    _clearMessagesAfterDelay(const Duration(seconds: 4));
  }

  String _syncSummaryMessage(SyncBatchResult result) {
    final parts = <String>[];
    if (result.synced > 0) {
      parts.add(
        'Synced ${result.synced} event(s). ✓'
        '${result.pendingLeft > 0 ? ' ${result.pendingLeft} still pending.' : ''}',
      );
    }
    if (result.reviewed > 0) {
      parts.add(
        '${result.reviewed} event(s) need admin review '
        '(kept on this device).',
      );
    }
    return parts.join(' ');
  }

  /// Production position provider: samples several GPS fixes and returns
  /// the most accurate one.
  ///
  /// A single `getCurrentPosition` fix may land anywhere inside its own
  /// error circle — right at a site's radius that alone decides inside
  /// vs. outside, and a coarse first fix can lock a standing employee out
  /// of their own site. Taking the best of a handful of readings shrinks
  /// the error the range verdict has to absorb.
  ///
  /// Bounded by construction: at most 5 readings, ~700ms apart, inside a
  /// hard 10s window. It exits early once two readings agree
  /// ([readingsConverged], the same cold-GPS-outlier defence the offline
  /// capture uses) and the newest is accurate. `offline_capture` wraps
  /// this same provider in a 20s per-read timeout, so the window must
  /// stay well under that.
  ///
  /// Tests inject their own single-shot provider and keep their existing
  /// timing: this default is the only thing that changed.
  static Future<Position> _defaultPositionProvider() async {
    const maxReadings = 5;
    const spacing = Duration(milliseconds: 700);
    // A phone browser indoors rarely gets under 15 m, so it used to sit
    // the whole window every time: shorter there, and "good" is looser.
    const window = kIsWeb ? Duration(seconds: 6) : Duration(seconds: 10);
    const perReadTimeout = Duration(seconds: 6);
    const goodAccuracyMeters = kIsWeb ? 30.0 : 15.0;

    final readings = <Position>[];
    final startedAt = DateTime.now();
    var elapsed = Duration.zero;

    while (readings.length < maxReadings && elapsed < window) {
      final remaining = window - elapsed;
      final timeout = remaining < perReadTimeout ? remaining : perReadTimeout;

      Position? fix;
      try {
        fix = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
        ).timeout(timeout);
      } catch (_) {
        // Timeout or platform failure: keep whatever was already read.
        // A total failure surfaces as the timeout below.
      }
      if (fix != null) {
        readings.add(fix);
        if (readings.length >= 2 &&
            fix.accuracy <= goodAccuracyMeters &&
            readingsConverged([
              for (final r in readings)
                (latitude: r.latitude, longitude: r.longitude),
            ])) {
          break;
        }
      }

      elapsed = DateTime.now().difference(startedAt);
      final wait = spacing < window - elapsed ? spacing : window - elapsed;
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait);
        elapsed = DateTime.now().difference(startedAt);
      }
    }

    if (readings.isEmpty) {
      throw TimeoutException(
        'Could not get your location in time. Please try again.',
      );
    }
    // Client-side trust gate over the whole batch (WP-01): any positively
    // mocked reading rejects the attempt, invalid readings are discarded,
    // and a mocked fix can never win on accuracy.
    final selection = selectBestAcceptedFix(readings);
    if (selection == null) {
      throw AppException(
        message:
            'Could not get a reliable location fix. '
            'Move to an open area and try again.',
      );
    }
    return selection.fix;
  }

  /// Ensure location can be obtained: services on + permission granted.
  /// Emits [AttendanceStatus.serviceDisabled] / [permissionDenied] with
  /// user-facing messages and returns false when attendance cannot proceed.
  ///
  /// Web hardening (reported iOS issue): some browsers — notably iOS
  /// Safari, which never exposes the geolocation Permissions API used by
  /// the geolocator plugin for this secondary check — make
  /// checkPermission/requestPermission fail outright. Blocking on that
  /// check meant the browser's own prompt never got a chance to appear.
  /// On Web the permission check is therefore best-effort: any failure
  /// degrades to `unableToDetermine` and the flow proceeds, so the
  /// browser prompts for permission in direct response to this user
  /// gesture when the real position call runs.
  /// On the web the permission query says "denied" for "not asked yet"
  /// (prompt); only a real refusal ([LocationPermission.deniedForever])
  /// stops the punch.
  static LocationPermission webPermission(LocationPermission checked) =>
      checked == LocationPermission.denied
      ? LocationPermission.unableToDetermine
      : checked;

  Future<bool> ensureLocationReady() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        emit(
          state.copyWith(
            status: AttendanceStatus.serviceDisabled,
            errorMessage:
                'Location services are switched off. '
                'Please enable them to check in.',
          ),
        );
        return false;
      }

      var permission = LocationPermission.unableToDetermine;
      try {
        if (kIsWeb) {
          // Never the plugin's requestPermission on the web: it is a
          // position read with no time limit (minutes indoors on an
          // iPhone). The punch's own bounded read makes the browser ask.
          permission = webPermission(
            await Geolocator.checkPermission().timeout(
              const Duration(seconds: 3),
            ),
          );
        } else {
          permission = await Geolocator.checkPermission();
          if (permission == LocationPermission.denied) {
            permission = await Geolocator.requestPermission();
          }
        }
      } catch (e) {
        // Native keeps the strict behavior: an unexpected failure is a
        // real error. Web only: degrade and let the browser prompt.
        if (!kIsWeb) rethrow;
        debugPrint('Web permission check degraded: $e');
      }
      if (permission == LocationPermission.denied) {
        emit(
          state.copyWith(
            status: AttendanceStatus.permissionDenied,
            errorMessage:
                'Location permission was denied. '
                'Attendance needs your location to verify the site.',
          ),
        );
        return false;
      }
      if (permission == LocationPermission.deniedForever) {
        emit(
          state.copyWith(
            status: AttendanceStatus.permissionDenied,
            errorMessage:
                'Location permission is permanently denied. '
                'Please enable it in Settings.',
          ),
        );
        return false;
      }

      return true;
    } catch (e) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage:
              'Could not check location state. '
              '${friendlyErrorMessage(e)}',
        ),
      );
      return false;
    }
  }

  /// Open the OS location settings (used by the permission-denied UI).
  Future<void> openSettings() async {
    await Geolocator.openAppSettings();
  }

  /// Start watching today's attendance record.
  ///
  /// The stream only owns [AttendanceState.todayRecord]: terminal location
  /// states (permission/service/no-sites) set by explicit user flows are
  /// preserved, never clobbered by a late record delivery.
  void _startWatchingToday() {
    _todaySubscription?.cancel();
    _todaySubscription = attendanceService
        .watchTodayAttendance(currentUser.uid)
        .listen(
          (record) {
            if (isClosed) return;
            final keepStatus =
                state.status == AttendanceStatus.permissionDenied ||
                state.status == AttendanceStatus.serviceDisabled ||
                state.status == AttendanceStatus.noSites;
            emit(
              state.copyWith(
                status: keepStatus ? state.status : AttendanceStatus.initial,
                todayRecord: record,
                errorMessage: keepStatus ? state.errorMessage : null,
              ),
            );
          },
          onError: (e) {
            if (!isClosed) {
              emit(
                state.copyWith(
                  status: AttendanceStatus.error,
                  errorMessage: friendlyErrorMessage(e),
                ),
              );
            }
          },
        );
  }

  /// Start the on-demand auto-responder (Phase 4).
  ///
  /// Listens ONLY to this user's own request document. On a new valid
  /// pending request it obtains one GPS fix and answers exactly once via
  /// the identity-keyed transaction. Silent by design: GPS/permission
  /// failures write nothing (the request simply stays pending for staff
  /// to see); no permission dialogs are triggered from here.
  ///
  /// Event-driven only: one fix per request event, then STOP until the
  /// next request. No timers, no polling, no background behavior.
  /// Restart-safe: a recreated cubit re-checks server state, so an
  /// already-answered request is never answered twice.
  void _startAutoResponse() {
    final service = _trackingService;
    if (service == null || !autoRespondEnabled) return;
    _requestSubscription?.cancel();
    _requestSubscription = service.watchRequest(currentUser.uid).listen((
      request,
    ) async {
      if (isClosed) return;
      if (request == null || !request.isPending) return;
      final key = request.requestKey;
      if (key == null) return; // Unresolved server timestamp: not actionable.
      if (key.toString() == _lastResponseKey) return; // Same-session duplicate.
      if (!isClosed) {
        emit(state.copyWith(requestStatus: LocationRequest.pending));
      }
      GeoPoint position;
      try {
        final fix = await _positionProvider();
        position = GeoPoint(fix.latitude, fix.longitude);
      } catch (_) {
        return; // No GPS → no write; request stays pending.
      }
      try {
        final accepted = await service.respondToRequest(
          employeeId: currentUser.uid,
          requestedAtKey: request.requestedAt!,
          location: position,
        );
        if (!isClosed && accepted) {
          _lastResponseKey = key.toString();
          emit(
            state.copyWith(
              requestStatus: LocationRequest.responded,
              lastSharedAt: DateTime.now(),
            ),
          );
        }
      } catch (_) {
        // Network/Firestore failure: stay silent, request stays pending.
      }
    }, onError: (_) {});
  }

  /// Watches this user's own profile document so that an admin editing
  /// [UserModel.assignedSiteIds] is reflected immediately.
  ///
  /// The cubit is created once per tab lifetime, so [currentUser] is a
  /// login-time snapshot; without this watch the employee would keep
  /// punching against the old assignment until re-login. Best-effort by
  /// design: subscription failures never break the punch flow.
  void _startProfileWatch() {
    try {
      final stream = _selfProfileStream ?? AuthService().watchSelfUser();
      _profileSubscription = stream.listen(
        _onSelfProfile,
        onError: (_) {
          // Offline / permission: keep the cached assignment.
        },
      );
    } catch (_) {
      // Same policy as _refreshAllowedSiteIds: never fail the cubit.
    }
  }

  /// Applies a fresh profile snapshot. Only a real assignment change
  /// triggers work: re-running [refreshLocation] on every unrelated
  /// profile write (name, phone, …) would cost a GPS read for nothing.
  void _onSelfProfile(UserModel fresh) {
    if (isClosed) return;
    if (listEquals(fresh.assignedSiteIds, _allowedSiteIds)) return;
    _allowedSiteIds = fresh.assignedSiteIds;
    unawaited(refreshLocation());
  }

  /// One-shot location + nearest-site resolution for the status card.
  /// Called on start and on manual refresh only — never periodically.
  /// Out-of-range still shows the nearest site (preview never throws for
  /// radius); only a missing site list becomes [AttendanceStatus.noSites].
  /// Re-fetches the employee's assigned sites from Firestore so a fresh
  /// admin assignment takes effect without re-login. Best-effort: on
  /// failure the cached value is kept (offline-safe).
  Future<void> _refreshAllowedSiteIds() async {
    try {
      final fresh = await AuthService().getUser(currentUser.uid);
      if (!isClosed) {
        _allowedSiteIds = fresh.assignedSiteIds;
      }
    } catch (_) {
      // Keep cached value on failure (offline / permission).
    }
  }

  Future<void> refreshLocation() async {
    if (!await ensureLocationReady()) return;
    // Refresh the employee's assigned sites from the server so an admin
    // assignment (or un-assignment) takes effect on the next refresh
    // without a re-login. Best-effort: keep the cached value on failure.
    await _refreshAllowedSiteIds();
    // Hoisted so the mock catch can log the reported (fake) fix.
    Position? fix;
    try {
      emit(state.copyWith(status: AttendanceStatus.loadingLocation));
      fix = await _positionProvider();
      final trust = _locationTrust.evaluate(fix);
      if (trust.isPositivelyMocked) {
        throw MockLocationDetectedException();
      }
      if (!trust.isAccepted) {
        throw AppException(
          message:
              'Could not get a reliable location fix. '
              'Move to an open area and try again.',
        );
      }
      final match = await attendanceService.previewNearestSite(
        GeoPoint(fix.latitude, fix.longitude),
        accuracy: fix.accuracy,
        allowedSiteIds: _allowedSiteIds,
      );
      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.initial,
          matchedSite: match.site,
          distanceMeters: match.distanceMeters,
          positionAccuracy: fix.accuracy,
          rangeNotice: SiteRangeNotice.none,
          errorMessage: null,
        ),
      );
    } on MockLocationDetectedException catch (_) {
      _emitMockLocationRejection(
        isCheckIn: state.isCheckingIn,
        fix: fix == null ? null : GeoPoint(fix.latitude, fix.longitude),
        accuracy: fix?.accuracy,
      );
    } on NoActiveSitesException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: AttendanceStatus.noSites,
            errorMessage: e.message,
            rangeNotice: SiteRangeNotice.none,
          ),
        );
      }
    } on AppException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: AttendanceStatus.error,
            errorMessage: e.message,
            rangeNotice: SiteRangeNotice.none,
          ),
        );
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: AttendanceStatus.error,
            errorMessage:
                'Could not get your location. '
                '${friendlyErrorMessage(e)}',
            rangeNotice: SiteRangeNotice.none,
          ),
        );
      }
    }
  }

  /// Get current location (permissions already ensured by caller).
  ///
  /// Returns the fix together with its GPS accuracy so the range verdict
  /// downstream can treat distance as the uncertain quantity it is.
  ///
  /// WP-01: the centralized trust decision runs here as well, so an
  /// injected provider cannot bypass it. A positively mocked fix emits
  /// [AttendanceStatus.mockLocationRejected] and returns null — no write
  /// of any kind follows.
  Future<Position>? _prefetched;
  DateTime? _prefetchedAt;

  /// How old a prefetched fix may be when the punch uses it.
  static const prefetchMaxAge = Duration(minutes: 2);

  /// Starts reading the GPS now (when the punch button is tapped) so the
  /// fix is ready by the time the face check ends. The punch still runs
  /// every trust check on it.
  void prefetchLocation() {
    final f = _positionProvider();
    // Mark handled: a failure is dealt with when (if) the punch reads it.
    f.then((_) {}, onError: (Object _) {});
    _prefetched = f;
    _prefetchedAt = DateTime.now();
  }

  /// The prefetched fix when fresh and successful, else a new reading.
  Future<Position> _readPosition() async {
    final f = _prefetched, at = _prefetchedAt;
    _prefetched = null;
    _prefetchedAt = null;
    if (f != null &&
        at != null &&
        DateTime.now().difference(at) < prefetchMaxAge) {
      try {
        return await f;
      } catch (_) {
        // e.g. permission granted only after the prefetch: read again.
      }
    }
    return _positionProvider();
  }

  Future<({GeoPoint location, double accuracy})?> _getCurrentLocation({
    required bool isCheckIn,
  }) async {
    // Refresh assigned sites so an admin assignment takes effect on the
    // next punch without re-login. Best-effort (offline-safe).
    await _refreshAllowedSiteIds();
    // Hoisted so the mock catch can log the reported (fake) fix.
    Position? position;
    try {
      emit(state.copyWith(status: AttendanceStatus.loadingLocation));
      position = await _readPosition();
      final trust = _locationTrust.evaluate(position);
      if (trust.isPositivelyMocked) {
        throw MockLocationDetectedException();
      }
      if (trust.isInvalid) {
        throw AppException(
          message:
              'Could not get a reliable location fix. '
              'Move to an open area and try again.',
        );
      }
      return (
        location: GeoPoint(position.latitude, position.longitude),
        accuracy: position.accuracy,
      );
    } on MockLocationDetectedException catch (_) {
      _emitMockLocationRejection(
        isCheckIn: isCheckIn,
        fix: position == null
            ? null
            : GeoPoint(position.latitude, position.longitude),
        accuracy: position?.accuracy,
      );
      return null;
    } catch (e) {
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage:
              'Could not get your location. '
              '${friendlyErrorMessage(e)}',
          rangeNotice: SiteRangeNotice.none,
        ),
      );
      return null;
    }
  }

  /// Emits NOTHING visible to the employee (silent fraud handling, per
  /// item 3 clarification): no error, no notice, no snack. The punch is
  /// aborted by the caller (returns null) so no attendance is recorded.
  ///
  /// In the background one fire-and-forget fraud alert goes to the admin
  /// (`mockLocationAlerts`) with the employee identity, the fix the
  /// device reported, and its accuracy. The employee keeps seeing the
  /// "inside zone" card (built from the reported, fake fix) so they never
  /// learn they were caught — the admin acts later.
  ///
  /// The alert write itself is best-effort and never alters the state.
  void _emitMockLocationRejection({
    required bool isCheckIn,
    GeoPoint? fix,
    double? accuracy,
  }) {
    if (isClosed) return;
    emit(
      state.copyWith(
        status: AttendanceStatus.initial,
        successMessage: null,
        rangeNotice: SiteRangeNotice.none,
        isCheckingIn: false,
      ),
    );
    // Audit evidence, sent once, ignored on failure. Deliberately NOT
    // awaited: it must never delay or fail the silent flow.
    unawaited(
      _mockAlertService.submit(
        MockAlertModel(
          id: '',
          uid: currentUser.uid,
          name: currentUser.name,
          email: currentUser.email,
          department: currentUser.department,
          jobTitle: currentUser.title,
          latitude: fix?.latitude ?? 0,
          longitude: fix?.longitude ?? 0,
          accuracy: accuracy,
          isCheckIn: isCheckIn,
        ),
      ),
    );
  }

  /// Classified site probe (P2): the SAME bounded read the preview does,
  /// but network failures are reported instead of swallowed so the
  /// caller can route to local capture BEFORE any write begins.
  ///
  /// Returns the match (null when no active site or a non-network error
  /// occurred — the online call below then reproduces today's exact
  /// behavior) plus whether Firebase was unreachable.
  Future<({SiteMatch? match, bool networkUnreachable})> _probeSites(
    GeoPoint location, {
    double? accuracy,
  }) async {
    // Two tries before calling the network unreachable: a phone browser
    // that was in the background (or busy with the face check) often
    // drops its first request on a stale connection while the network
    // itself is fine, and that alone used to send an online punch to the
    // offline queue.
    for (var attempt = 1; ; attempt++) {
      try {
        final match = await attendanceService
            .previewNearestSite(
              location,
              accuracy: accuracy,
              allowedSiteIds: _allowedSiteIds,
            )
            .timeout(const Duration(seconds: 8));
        return (match: match, networkUnreachable: false);
      } catch (e) {
        if (e is TimeoutException || isNetworkFailure(e)) {
          if (attempt < 2) continue;
          return (match: null, networkUnreachable: true);
        }
        // Swallowed like the old preview: the online call below
        // reproduces today's exact behavior and messages.
        return (match: null, networkUnreachable: false);
      }
    }
  }

  /// Extra readings when the first fix straddles the site edge.
  static const boundaryRefineWindow = Duration(seconds: 10);
  static const boundaryRefineReads = 3;

  /// The first fix left the person "on the boundary" (its error circle
  /// crosses the site edge): read the GPS a few more times, up to
  /// [boundaryRefineWindow], and keep a more precise fix that settles
  /// it. Someone standing inside near the edge then checks in instead of
  /// being told to try again. Every reading passes the same trust checks
  /// ([abort] when one fails; the error is already shown).
  Future<({bool abort, GeoPoint? location, double? accuracy, SiteMatch? match})>
  _refineNearBoundary({required bool isCheckIn, double? accuracy}) async {
    final watch = Stopwatch()..start();
    var best = accuracy ?? double.infinity;
    ({bool abort, GeoPoint? location, double? accuracy, SiteMatch? match})
    result = (abort: false, location: null, accuracy: null, match: null);
    for (
      var i = 0;
      i < boundaryRefineReads && watch.elapsed < boundaryRefineWindow;
      i++
    ) {
      final fix = await _getCurrentLocation(isCheckIn: isCheckIn);
      if (fix == null) {
        return (abort: true, location: null, accuracy: null, match: null);
      }
      if (fix.accuracy >= best) continue;
      best = fix.accuracy;
      final probe = await _probeSites(fix.location, accuracy: fix.accuracy);
      final m = probe.match;
      if (m == null) continue;
      result = (
        abort: false,
        location: fix.location,
        accuracy: fix.accuracy,
        match: m,
      );
      if (m.rangeVerdict != SiteRangeVerdict.boundary) break;
    }
    return result;
  }

  /// Local capture branch (P2): records the event in SQLite after full
  /// eligibility + GPS checks. Never touches the network. Emits
  /// [AttendanceStatus.savingOffline], then `savedOffline` (message
  /// states explicitly that nothing is server-confirmed) or `error`.
  Future<void> _captureOffline({
    required bool isCheckIn,
    XFile? photo,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    // In-flight guard: rapid taps share one attempt; the SQLite partial
    // unique index is the durable backstop.
    if (_captureInProgress) return;
    _captureInProgress = true;
    try {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.savingOffline,
          isCheckingIn: isCheckIn,
          errorMessage: null,
          successMessage: null,
          rangeNotice: SiteRangeNotice.none,
        ),
      );

      // Mirror the online duplicate guards against the locally known
      // server record: an already checked-in/out day must not gain a
      // second local event (P3 reconciles any residual conflict without
      // ever overwriting accepted data).
      final known = state.todayRecord;
      if (isCheckIn && (known?.hasCheckedIn ?? false)) {
        throw AppException(message: 'Already checked in today.');
      }
      if (!isCheckIn && (known?.hasCheckedOut ?? false)) {
        throw AppException(message: 'Already checked out today.');
      }

      final result = isCheckIn
          ? await _captureService.captureCheckIn(
              user: currentUser,
              readPosition: _positionProvider,
              photo: photo,
              photoRequired: AttendanceService.requirePhoto,
              allowedSiteIds: _allowedSiteIds,
              face: face,
            )
          : await _captureService.captureCheckOut(
              user: currentUser,
              readPosition: _positionProvider,
              photo: photo,
              photoRequired: AttendanceService.requirePhoto,
              todayRecordEvidence: state.todayRecord,
              allowedSiteIds: _allowedSiteIds,
              face: face,
            );
      if (isClosed) return;

      final event = result.event;
      List<LatLng> polygonVertices = const [];
      final polygonJson = event.sitePolygon;
      if (polygonJson != null && polygonJson.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(polygonJson);
          if (decoded is List) {
            for (final entry in decoded) {
              if (entry is Map) {
                final lat = entry['lat'];
                final lng = entry['lng'];
                if (lat is num && lng is num) {
                  polygonVertices = [
                    ...polygonVertices,
                    LatLng(lat.toDouble(), lng.toDouble()),
                  ];
                }
              }
            }
          }
        } catch (_) {
          polygonVertices = const [];
        }
      }
      final isPolygonZone = polygonVertices.length >= 3;
      final site = SiteModel.cached(
        id: event.siteId,
        name: event.siteName,
        latitude: event.siteLatitude,
        longitude: event.siteLongitude,
        radiusMeters: event.siteRadiusMeters,
        isActive: true,
        cachedAtMs: event.siteCachedAtMs,
        polygon: polygonVertices,
        zoneType: isPolygonZone
            ? SiteModel.zoneTypePolygon
            : SiteModel.zoneTypeCircle,
      );
      final double distance;
      if (isPolygonZone) {
        distance = PolygonGeometry.distanceToPolygonMeters(
          LatLng(event.latitude, event.longitude),
          polygonVertices,
        );
      } else {
        distance = Geolocator.distanceBetween(
          site.latitude,
          site.longitude,
          event.latitude,
          event.longitude,
        );
      }
      final message = isCheckIn
          ? 'Saved on this device — awaiting sync '
                '(${result.pendingCount} pending)'
          : 'Check-out saved on this device — awaiting sync '
                '(${result.pendingCount} pending)';
      emit(
        state.copyWith(
          status: AttendanceStatus.savedOffline,
          successMessage: message,
          isCheckingIn: isCheckIn,
          matchedSite: site,
          distanceMeters: distance,
          pendingOfflineCount: result.pendingCount,
          hasLocalCheckInToday: isCheckIn ? true : state.hasLocalCheckInToday,
          lastAttempt: CheckInAttempt(
            isCheckIn: isCheckIn,
            latitude: event.latitude,
            longitude: event.longitude,
            site: site,
            distanceMeters: distance,
            isWithinRadius: true,
            succeeded: true,
            message: message,
            timestamp: DateTime.now(),
          ),
        ),
      );
      // Deliberately NOT auto-dismissed (unlike online success): the
      // pending notice stays visible until the next action.
    } on MockLocationDetectedException catch (_) {
      // WP-01: the local capture re-reads GPS through the same provider.
      // A positively mocked reading aborts before any queue row exists.
      // WP-03: the capture's own re-read is logged without a fix (the
      // first, already-logged rejection carried the coordinates).
      _emitMockLocationRejection(isCheckIn: isCheckIn);
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: friendlyErrorMessage(e),
          isCheckingIn: isCheckIn,
        ),
      );
    } finally {
      _captureInProgress = false;
    }
  }

  /// Builds the map payload for a finished check-in/out request.
  ///
  /// Returns `null` when either the fix or the site is unknown — there is
  /// nothing meaningful to draw (no marker, no radius) in that case.
  CheckInAttempt? _buildAttempt({
    required bool isCheckIn,
    required GeoPoint? location,
    required SiteMatch? match,
    required bool succeeded,
    required String message,
  }) {
    if (location == null || match == null) return null;
    return CheckInAttempt(
      isCheckIn: isCheckIn,
      latitude: location.latitude,
      longitude: location.longitude,
      site: match.site,
      distanceMeters: match.distanceMeters,
      isWithinRadius: match.isWithinRadius,
      succeeded: succeeded,
      message: message,
      timestamp: DateTime.now(),
    );
  }

  /// Check-in. [photo] is only used when the photo policy requires it
  /// (GPS-only test skips the camera entirely).
  Future<void> checkIn({
    XFile? photo,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    // Captured outside the try so a failure can still record where the
    // request was evaluated from (for the result map).
    GeoPoint? location;
    double? accuracy;
    SiteMatch? match;

    try {
      // Fresh local summary first (pending badge, local check-in
      // presence). Best-effort and awaited: never concurrent with the
      // capture below, so independent SQLite connections cannot
      // interleave write transactions.
      await _loadLocalOfflineSummary();
      if (isClosed) return;
      if (!await ensureLocationReady()) return;

      // Get current location (permissions already requested)
      final fix = await _getCurrentLocation(isCheckIn: true);
      if (fix == null) {
        return;
      }
      location = fix.location;
      accuracy = fix.accuracy;

      // P2 routing: no usable interface -> local capture branch
      // (eligibility verified inside; never touches the network).
      if (!await _connectivity.hasUsableInterface()) {
        await _captureOffline(isCheckIn: true, photo: photo, face: face);
        return;
      }

      // Reachability probe: the same bounded read the old swallowed
      // preview did. Unreachable Firebase BEFORE any write began routes
      // to local capture; any other failure falls through to the
      // existing online call so behavior is bit-for-bit.
      final probe = await _probeSites(location, accuracy: accuracy);
      if (isClosed) return;
      if (probe.networkUnreachable) {
        await _captureOffline(isCheckIn: true, photo: photo, face: face);
        return;
      }
      match = probe.match;
      if (isClosed) return;
      if (match?.rangeVerdict == SiteRangeVerdict.boundary) {
        final better = await _refineNearBoundary(
          isCheckIn: true,
          accuracy: accuracy,
        );
        if (isClosed || better.abort) return;
        if (better.match != null) {
          location = better.location!;
          accuracy = better.accuracy;
          match = better.match;
        }
      }

      emit(
        state.copyWith(
          status: AttendanceStatus.detecting,
          isCheckingIn: true,
          errorMessage: null,
          rangeNotice: SiteRangeNotice.none,
          matchedSite: match?.site,
          distanceMeters: match?.distanceMeters,
        ),
      );

      // Perform check-in with timeout (30 seconds)
      //
      // A timeout is AMBIGUOUS (the write may have committed
      // server-side): surface `unconfirmedWrite` and never auto-create
      // a local duplicate. P3 reconciles on the next online read.
      AttendanceRecord record;
      try {
        record = await attendanceService
            .checkIn(
              user: currentUser,
              photo: photo,
              location: location,
              accuracy: accuracy,
              allowedSiteIds: _allowedSiteIds,
              face: face,
            )
            .timeout(
              const Duration(seconds: 30),
              onTimeout: () {
                throw TimeoutException(
                  'Check-in timed out. Make sure you are connected.',
                );
              },
            );
      } on TimeoutException catch (_) {
        if (isClosed) return;
        emit(
          state.copyWith(
            status: AttendanceStatus.unconfirmedWrite,
            errorMessage:
                'Check-in may or may not have reached the server '
                '(connection timed out). Nothing was saved offline to '
                'avoid a duplicate — check your record when you are '
                'back online.',
            isCheckingIn: true,
            lastAttempt: _buildAttempt(
              isCheckIn: true,
              location: location,
              match: match,
              succeeded: false,
              message: 'Submission unconfirmed.',
            ),
          ),
        );
        return;
      }

      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.success,
          successMessage: 'Checked in successfully! ✓',
          isCheckingIn: true,
          todayRecord: record,
          lastAttempt: _buildAttempt(
            isCheckIn: true,
            location: location,
            match: match,
            succeeded: true,
            message: 'Checked in successfully! ✓',
          ),
        ),
      );

      // Auto-dismiss message after 2 seconds
      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } on SiteRangeException catch (e) {
      print('❌ CHECK-IN RANGE: $e');
      _emitRangeRejection(
        error: e,
        notice: e is SiteBoundaryException
            ? SiteRangeNotice.boundary
            : SiteRangeNotice.outside,
        isCheckIn: true,
        location: location,
        match: match,
      );
    } catch (e) {
      print('❌ CHECK-IN ERROR: $e');
      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: friendlyErrorMessage(e),
          rangeNotice: SiteRangeNotice.none,
          isCheckingIn: true,
          lastAttempt: _buildAttempt(
            isCheckIn: true,
            location: location,
            match: match,
            succeeded: false,
            message: friendlyErrorMessage(e),
          ),
        ),
      );
    }
  }

  /// Check-out. [photo] is only used when the photo policy requires it.
  Future<void> checkOut({
    XFile? photo,
    FaceCheckResult face = FaceCheckResult.none,
  }) async {
    // Captured outside the try so a failure can still record where the
    // request was evaluated from (for the result map).
    GeoPoint? location;
    double? accuracy;
    SiteMatch? match;

    try {
      // Fresh local summary first (pending badge, local check-in
      // presence). Best-effort and awaited: never concurrent with the
      // capture below, so independent SQLite connections cannot
      // interleave write transactions.
      await _loadLocalOfflineSummary();
      if (isClosed) return;
      if (!await ensureLocationReady()) return;

      // Get current location (permissions already requested)
      final fix = await _getCurrentLocation(isCheckIn: false);
      if (fix == null) {
        return;
      }
      location = fix.location;
      accuracy = fix.accuracy;

      // P2 routing: no usable interface -> local capture branch
      // (eligibility verified inside; never touches the network).
      if (!await _connectivity.hasUsableInterface()) {
        await _captureOffline(isCheckIn: false, photo: photo, face: face);
        return;
      }

      // Reachability probe (see checkIn): unreachable Firebase BEFORE
      // any write began routes to local capture; anything else falls
      // through to the existing online call unchanged.
      final probe = await _probeSites(location, accuracy: accuracy);
      if (isClosed) return;
      if (probe.networkUnreachable) {
        await _captureOffline(isCheckIn: false, photo: photo, face: face);
        return;
      }
      match = probe.match;
      if (isClosed) return;
      if (match?.rangeVerdict == SiteRangeVerdict.boundary) {
        final better = await _refineNearBoundary(
          isCheckIn: false,
          accuracy: accuracy,
        );
        if (isClosed || better.abort) return;
        if (better.match != null) {
          location = better.location!;
          accuracy = better.accuracy;
          match = better.match;
        }
      }

      emit(
        state.copyWith(
          status: AttendanceStatus.detecting,
          isCheckingIn: false,
          errorMessage: null,
          rangeNotice: SiteRangeNotice.none,
          matchedSite: match?.site,
          distanceMeters: match?.distanceMeters,
        ),
      );

      // Perform check-out with timeout (30 seconds). A timeout is
      // ambiguous (see checkIn): never auto-create a local duplicate.
      AttendanceRecord record;
      try {
        record = await attendanceService
            .checkOut(
              user: currentUser,
              photo: photo,
              location: location,
              accuracy: accuracy,
              allowedSiteIds: _allowedSiteIds,
              face: face,
            )
            .timeout(
              const Duration(seconds: 30),
              onTimeout: () {
                throw TimeoutException(
                  'Check-out timed out. Make sure you are connected.',
                );
              },
            );
      } on TimeoutException catch (_) {
        if (isClosed) return;
        emit(
          state.copyWith(
            status: AttendanceStatus.unconfirmedWrite,
            errorMessage:
                'Check-out may or may not have reached the server '
                '(connection timed out). Nothing was saved offline to '
                'avoid a duplicate — check your record when you are '
                'back online.',
            isCheckingIn: false,
            lastAttempt: _buildAttempt(
              isCheckIn: false,
              location: location,
              match: match,
              succeeded: false,
              message: 'Submission unconfirmed.',
            ),
          ),
        );
        return;
      }

      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.success,
          successMessage: 'Checked out successfully! ✓',
          isCheckingIn: false,
          todayRecord: record,
          lastAttempt: _buildAttempt(
            isCheckIn: false,
            location: location,
            match: match,
            succeeded: true,
            message: 'Checked out successfully! ✓',
          ),
        ),
      );

      // Auto-dismiss message after 2 seconds
      _clearMessagesAfterDelay(const Duration(seconds: 2));
    } on SiteRangeException catch (e) {
      print('❌ CHECK-OUT RANGE: $e');
      _emitRangeRejection(
        error: e,
        notice: e is SiteBoundaryException
            ? SiteRangeNotice.boundary
            : SiteRangeNotice.outside,
        isCheckIn: false,
        location: location,
        match: match,
      );
    } catch (e) {
      print('❌ CHECK-OUT ERROR: $e');
      if (isClosed) return;
      emit(
        state.copyWith(
          status: AttendanceStatus.error,
          errorMessage: friendlyErrorMessage(e),
          rangeNotice: SiteRangeNotice.none,
          isCheckingIn: false,
          lastAttempt: _buildAttempt(
            isCheckIn: false,
            location: location,
            match: match,
            succeeded: false,
            message: friendlyErrorMessage(e),
          ),
        ),
      );
    }
  }

  /// Emits an accuracy-aware range rejection ([SiteBoundaryException] /
  /// [OutsideSiteRangeException]).
  ///
  /// The English [SiteRangeException.message] goes into `errorMessage`
  /// (what logs and tests assert on) while [notice] carries the
  /// structured verdict the widget layer turns into the localized
  /// sentence — the cubit itself has no BuildContext to translate with.
  /// Auto-dismisses like every other error, after long enough to read.
  void _emitRangeRejection({
    required SiteRangeException error,
    required SiteRangeNotice notice,
    required bool isCheckIn,
    required GeoPoint? location,
    required SiteMatch? match,
  }) {
    if (isClosed) return;
    emit(
      state.copyWith(
        status: AttendanceStatus.error,
        errorMessage: error.message,
        rangeNotice: notice,
        positionAccuracy: error.accuracyMeters ?? state.positionAccuracy,
        isCheckingIn: isCheckIn,
        lastAttempt: _buildAttempt(
          isCheckIn: isCheckIn,
          location: location,
          match: match,
          succeeded: false,
          message: error.message,
        ),
      ),
    );
    _clearMessagesAfterDelay(const Duration(seconds: 6));
  }

  /// Clear error and success messages
  void clearMessages() {
    // Cancel any existing timer
    _messageTimer?.cancel();

    if (!isClosed) {
      emit(
        state.copyWith(
          status: AttendanceStatus.initial,
          errorMessage: null,
          successMessage: null,
          rangeNotice: SiteRangeNotice.none,
        ),
      );
    }
  }

  /// Clear messages after a delay (auto-dismiss)
  void _clearMessagesAfterDelay(Duration delay) {
    _messageTimer?.cancel();
    _messageTimer = Timer(delay, clearMessages);
  }

  /// Refresh today's attendance and the location preview.
  ///
  /// Returns the combined future so a caller — notably the swipe-to-refresh
  /// indicator — can keep its spinner up until both the record stream and
  /// the fresh location probe have settled.
  Future<void> refreshToday() async {
    _startWatchingToday();
    await refreshLocation();
  }

  /// Cleanup resources. Idempotent: safe to call more than once
  /// (e.g. test teardown plus provider disposal).
  @override
  Future<void> close() async {
    if (isClosed) return;
    // Cancel timers and subscriptions first to prevent emissions during close
    _messageTimer?.cancel();
    _messageTimer = null;

    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;

    await _todaySubscription?.cancel();
    _todaySubscription = null;

    await _requestSubscription?.cancel();
    _requestSubscription = null;

    await _profileSubscription?.cancel();
    _profileSubscription = null;

    // Then close the cubit
    return super.close();
  }
}

/// Extension to convert Position to GeoPoint
extension PositionToGeoPoint on Position {
  GeoPoint toGeoPoint() => GeoPoint(latitude, longitude);
}
