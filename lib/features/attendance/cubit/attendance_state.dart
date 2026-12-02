part of 'attendance_cubit.dart';

/// Status enum for attendance operations
enum AttendanceStatus {
  initial, // Initial state
  loadingLocation, // Getting GPS location + resolving site
  cameraReady, // Camera opened for capture (photo policy only)
  detecting, // Detecting face in image (photo policy only)
  verifying, // Retired (WP-02): photo-era face step, never a verification signal
  success, // Operation successful
  error, // Error occurred
  permissionDenied, // Location permission denied / permanently denied
  serviceDisabled, // Location services switched off on the device
  noSites, // No active attendance site available
  savingOffline, // Writing the event to the on-device queue (P2)
  savedOffline, // Saved on this device, awaiting sync (P2, never server-confirmed)
  unconfirmedWrite, // Online write outcome ambiguous; no duplicate created (P2)
  syncing, // Bounded sync batch in progress (P3)
  mockLocationRejected, // Positively simulated location; no write was made (WP-01)
}

/// What the latest position means for the matched site's radius, once the
/// GPS accuracy of the fix is folded in (see [SiteMatch.rangeVerdict]).
///
/// Kept as its own flag — separate from `errorMessage` — because the
/// cubit has no BuildContext: the widget layer turns this into the
/// localized sentence while `errorMessage` stays English (logs/tests).
enum SiteRangeNotice {
  /// No range problem (or none measured yet).
  none,

  /// The accuracy circle straddles the radius: "you are on the edge".
  boundary,

  /// Confidently outside the site's radius.
  outside,
}

/// State for attendance feature
class AttendanceState extends Equatable {
  final AttendanceStatus status;
  final AttendanceRecord? todayRecord; // Today's attendance record (if exists)
  final List<AttendanceRecord> history; // Attendance history
  final String? errorMessage; // Error message to display
  final String? successMessage; // Success message to display
  final SiteModel? matchedSite; // Nearest active site for current position
  final double? distanceMeters; // Distance to matchedSite in meters
  final double? positionAccuracy; // GPS accuracy (m) of the last fix
  final SiteRangeNotice rangeNotice; // Latest accuracy-aware range verdict
  final bool isCheckingIn; // Whether currently checking in (vs checking out)
  final String? requestStatus; // Live location-request status (Phase 4)
  final DateTime? lastSharedAt; // When this device last shared location
  final CheckInAttempt? lastAttempt; // Last check-in/out request + its position
  final int pendingOfflineCount; // Queued local events awaiting sync (P2)
  final bool hasLocalCheckInToday; // Local pending check-in exists (P2)
  final int reviewOfflineCount; // Local rows needing admin review (P3)
  final String? latestReviewReason; // Newest review reason, if any (P3)
  final List<OfflineEvent> reviewEvents; // Review rows for the queue browser (P4.1)
  final List<OfflineEvent> pendingEvents; // Pending rows for the queue browser (P4.1)
  final int syncingCount; // Rows uploading right now (P4.1)
  final int syncedCount; // Synced local rows (server-confirmed) (P4.1)

  // Admin verdict picture for the same review rows (P7-review). The
  // submitted count is a delivery receipt, never a verdict.
  final int reviewApprovedCount;
  final int reviewRejectedCount;
  final int reviewSubmittedCount;

  const AttendanceState({
    this.status = AttendanceStatus.initial,
    this.todayRecord,
    this.history = const [],
    this.errorMessage,
    this.successMessage,
    this.matchedSite,
    this.distanceMeters,
    this.positionAccuracy,
    this.rangeNotice = SiteRangeNotice.none,
    this.isCheckingIn = true,
    this.requestStatus,
    this.lastSharedAt,
    this.lastAttempt,
    this.pendingOfflineCount = 0,
    this.hasLocalCheckInToday = false,
    this.reviewOfflineCount = 0,
    this.latestReviewReason,
    this.reviewEvents = const [],
    this.pendingEvents = const [],
    this.syncingCount = 0,
    this.syncedCount = 0,
    this.reviewApprovedCount = 0,
    this.reviewRejectedCount = 0,
    this.reviewSubmittedCount = 0,
    this.isConnected = true,
  });

  /// Create a copy with optional field updates.
  ///
  /// [lastAttempt] intentionally keeps the previous value when omitted
  /// (`?? this.lastAttempt`): a request only replaces the attempt it
  /// produced, it never erases an earlier one.
  AttendanceState copyWith({
    AttendanceStatus? status,
    AttendanceRecord? todayRecord,
    List<AttendanceRecord>? history,
    String? errorMessage,
    String? successMessage,
    SiteModel? matchedSite,
    double? distanceMeters,
    double? positionAccuracy,
    SiteRangeNotice? rangeNotice,
    bool? isCheckingIn,
    String? requestStatus,
    DateTime? lastSharedAt,
    CheckInAttempt? lastAttempt,
    int? pendingOfflineCount,
    bool? hasLocalCheckInToday,
    int? reviewOfflineCount,
    String? latestReviewReason,
    List<OfflineEvent>? reviewEvents,
    List<OfflineEvent>? pendingEvents,
    int? syncingCount,
    int? syncedCount,
    int? reviewApprovedCount,
    int? reviewRejectedCount,
    int? reviewSubmittedCount,
    bool? isConnected,
  }) {
    return AttendanceState(
      status: status ?? this.status,
      todayRecord: todayRecord ?? this.todayRecord,
      history: history ?? this.history,
      errorMessage: errorMessage,
      successMessage: successMessage,
      matchedSite: matchedSite ?? this.matchedSite,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      positionAccuracy: positionAccuracy ?? this.positionAccuracy,
      rangeNotice: rangeNotice ?? this.rangeNotice,
      isCheckingIn: isCheckingIn ?? this.isCheckingIn,
      requestStatus: requestStatus ?? this.requestStatus,
      lastSharedAt: lastSharedAt ?? this.lastSharedAt,
      lastAttempt: lastAttempt ?? this.lastAttempt,
      pendingOfflineCount: pendingOfflineCount ?? this.pendingOfflineCount,
      hasLocalCheckInToday: hasLocalCheckInToday ?? this.hasLocalCheckInToday,
      reviewOfflineCount: reviewOfflineCount ?? this.reviewOfflineCount,
      latestReviewReason: latestReviewReason ?? this.latestReviewReason,
      reviewEvents: reviewEvents ?? this.reviewEvents,
      pendingEvents: pendingEvents ?? this.pendingEvents,
      syncingCount: syncingCount ?? this.syncingCount,
      syncedCount: syncedCount ?? this.syncedCount,
      reviewApprovedCount: reviewApprovedCount ?? this.reviewApprovedCount,
      reviewRejectedCount: reviewRejectedCount ?? this.reviewRejectedCount,
      reviewSubmittedCount: reviewSubmittedCount ?? this.reviewSubmittedCount,
      isConnected: isConnected ?? this.isConnected,
    );
  }

  /// Whether user has checked in today
  bool get hasCheckedInToday => todayRecord?.hasCheckedIn ?? false;

  /// Whether user has checked out today
  bool get hasCheckedOutToday => todayRecord?.hasCheckedOut ?? false;

  /// Whether the device currently has a usable network interface.
  /// Drives the connectivity badge (tab header + drawer). Initial value
  /// is optimistic (true) and corrected on the first probe, so a slow
  /// start never flashes a false "Offline".
  final bool isConnected;

  /// Whether user is online (checked in but not checked out)
  /// True while the employee is clocked in and has not checked out.
  ///
  /// NOT a network flag — the name is historical. Use [isConnected] for
  /// connectivity; using this for a connectivity badge showed "Offline"
  /// on a fully connected phone the moment the employee checked out.
  bool get isOnline => hasCheckedInToday && !hasCheckedOutToday;

  /// Review rows still waiting on an admin verdict. Derived from the
  /// counts the badges already show and clamped, so it can never go
  /// negative or exceed the queue it describes.
  int get reviewUndecidedCount => (reviewOfflineCount - reviewApprovedCount -
          reviewRejectedCount)
      .clamp(0, reviewOfflineCount);

  /// Check-in time formatted for display
  String? get checkInTimeDisplay {
    if (todayRecord?.checkInTime == null) return null;
    final time = todayRecord!.checkInTime!;
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  /// Check-out time formatted for display
  String? get checkOutTimeDisplay {
    if (todayRecord?.checkOutTime == null) return null;
    final time = todayRecord!.checkOutTime!;
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  /// Duration worked today formatted for display
  String? get durationDisplay {
    final duration = todayRecord?.duration;
    if (duration == null) return null;

    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);

    if (hours == 0) {
      return '${minutes}m';
    }
    return '${hours}h ${minutes}m';
  }

  /// Legacy persisted flag, NOT a face-verification result in WP-02.
  ///
  /// Active paths write `false`, and a stored `true` from an older build must
  /// not be presented as verification. Read the record's
  /// `AttendanceVerification` state instead.
  bool get checkInVerified => todayRecord?.checkInVerified ?? false;

  /// Legacy persisted flag, NOT a face-verification result in WP-02.
  ///
  /// See [checkInVerified] for the same limitation.
  bool get checkOutVerified => todayRecord?.checkOutVerified ?? false;

  /// Current distance from the matched site, formatted for display
  String? get distanceDisplay {
    if (distanceMeters == null) return null;

    if (distanceMeters! < 1) {
      return '${(distanceMeters! * 100).toStringAsFixed(0)}cm';
    }
    return '${distanceMeters!.toStringAsFixed(0)}m';
  }

  /// Accuracy-aware verdict of the last fix against [matchedSite]'s own
  /// radius, computed the exact same way the authoritative guard does
  /// ([SiteMatch.rangeVerdict] — one rule, one place).
  ///
  /// Null when there is no matched site or no measured distance yet:
  /// nothing can be claimed, so callers must treat null as "unknown".
  SiteRangeVerdict? get siteRangeVerdict {
    final site = matchedSite;
    final distance = distanceMeters;
    if (site == null || distance == null) return null;
    return SiteMatch(
      site: site,
      distanceMeters: distance,
      accuracyMeters: positionAccuracy,
    ).rangeVerdict;
  }

  /// Whether the current location counts as inside the matched site's
  /// radius. Unknown (no site / no distance) is `false`, never `true`.
  bool get isWithinSiteRadius => siteRangeVerdict == SiteRangeVerdict.inside;

  /// Latitude/longitude of the last request, formatted for display.
  String? get attemptPositionDisplay {
    final a = lastAttempt;
    if (a == null) return null;
    return '${a.latitude.toStringAsFixed(6)}, '
        '${a.longitude.toStringAsFixed(6)}';
  }

  @override
  List<Object?> get props => [
    status,
    todayRecord,
    history,
    errorMessage,
    successMessage,
    matchedSite,
    distanceMeters,
    positionAccuracy,
    rangeNotice,
    isCheckingIn,
    requestStatus,
    lastSharedAt,
    lastAttempt,
    pendingOfflineCount,
    hasLocalCheckInToday,
    reviewOfflineCount,
    latestReviewReason,
    reviewEvents,
    pendingEvents,
    syncingCount,
    syncedCount,
    reviewApprovedCount,
    reviewRejectedCount,
    reviewSubmittedCount,
    isConnected,
  ];
}
