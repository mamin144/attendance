// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Attendance';

  @override
  String get signIn => 'Sign In';

  @override
  String get signOut => 'Sign Out';

  @override
  String welcome(Object appName) {
    return 'Welcome to $appName';
  }

  @override
  String get loginEmailLabel => 'Email address';

  @override
  String get loginEmailHint => 'name@example.com';

  @override
  String get loginPasswordLabel => 'Password';

  @override
  String get loginPasswordHint => 'Enter your password';

  @override
  String get loginButton => 'Sign In';

  @override
  String get loginForgotPassword => 'Forgot password?';

  @override
  String get welcomeBack => 'Welcome back';

  @override
  String get signInSubtitle => 'Sign in with your company account to continue.';

  @override
  String get workforceLabel => 'Workforce';

  @override
  String get rememberMe => 'Remember me';

  @override
  String get loginGuestButton => 'Continue as Guest';

  @override
  String get loginGuestError => 'Guest access is not enabled';

  @override
  String get authEmailRequired => 'Email is required';

  @override
  String get authEmailInvalid => 'Enter a valid email address';

  @override
  String get loginAccountsNote => 'Accounts are created by your admin.';

  @override
  String get authPasswordRequired => 'Password is required';

  @override
  String get authPasswordTooShort => 'Password must be at least 6 characters';

  @override
  String get authGuestNotAllowed => 'Guest access is not enabled';

  @override
  String get authGateLoading => 'Verifying your session...';

  @override
  String get profileTab => 'Profile';

  @override
  String get profileName => 'Full name';

  @override
  String get profileEmail => 'Email address';

  @override
  String get profilePhone => 'Phone number (optional)';

  @override
  String get profileEmployeeId => 'Employee ID (optional)';

  @override
  String get profileDepartment => 'Department';

  @override
  String get profileTitle => 'Title';

  @override
  String get profileRole => 'Role';

  @override
  String get profileStatus => 'Status';

  @override
  String get profileSave => 'Save changes';

  @override
  String get profileUpdated => 'Profile updated';

  @override
  String get profileSaveError => 'Failed to update profile';

  @override
  String get adminUsersTab => 'Users';

  @override
  String get addUser => 'Add user';

  @override
  String get editUser => 'Edit user';

  @override
  String get createUser => 'Create user';

  @override
  String get saveChanges => 'Save changes';

  @override
  String get fullName => 'Full name';

  @override
  String get emailAddress => 'Email address';

  @override
  String get phoneLabel => 'Phone number (optional)';

  @override
  String get employeeIdLabel => 'Employee ID (optional)';

  @override
  String get roleLabel => 'Role';

  @override
  String get statusLabel => 'Status';

  @override
  String get employment => 'Employment';

  @override
  String get departmentLabel => 'Department';

  @override
  String get titleLabel => 'Title';

  @override
  String get selectRole => 'Select a role';

  @override
  String get selectStatus => 'Select a status';

  @override
  String get nameRequired => 'Name is required';

  @override
  String get emailRequired => 'Email is required';

  @override
  String get emailInvalid => 'Enter a valid email address';

  @override
  String get employeeIdInvalid =>
      'Enter a valid employee ID (5-10 alphanumeric characters)';

  @override
  String get createUserSuccess => 'New Hire';

  @override
  String get userUpdated => 'User updated';

  @override
  String get deactivateOwnAccount => 'Deactivate your own account?';

  @override
  String get deactivateOwnMessage =>
      'You will be locked out immediately and another admin will have to reactivate you.';

  @override
  String get deactivate => 'Deactivate';

  @override
  String get deactivateConfirmed => 'Account deactivated';

  @override
  String get signInSuccess => 'Signed in successfully';

  @override
  String signInFailure(Object error) {
    return 'Sign in failed: $error';
  }

  @override
  String get signOutSuccess => 'Signed out';

  @override
  String get reportsTab => 'Reports';

  @override
  String get reportsTitle => 'Reports';

  @override
  String get reportDay => 'Day';

  @override
  String get reportWeek => 'Week';

  @override
  String get reportMonth => 'Month';

  @override
  String get reportAllSites => 'All sites';

  @override
  String get reportSiteFilter => 'Site';

  @override
  String get reportsNoSiteRecords => 'No records for this site';

  @override
  String get reportsNoSiteRecordsHint => 'Try another site or a wider period.';

  @override
  String get reportToday => 'Today';

  @override
  String get reportNextPeriod => 'Next period';

  @override
  String get exportExcel => 'Export Excel';

  @override
  String get exporting => 'Exporting…';

  @override
  String exportComplete(Object fileName) {
    return 'Report exported to $fileName';
  }

  @override
  String exportFailed(Object error) {
    return 'Export failed: $error';
  }

  @override
  String get exportRestricted => 'Only admins and managers can export reports';

  @override
  String get reportNoData => 'No attendance records found for this period';

  @override
  String reportReachedLimit(Object limit, Object period) {
    return 'This $period report reached the $limit record limit';
  }

  @override
  String get employeeOwnReportHint => 'You are viewing your own report';

  @override
  String get attendanceLabel => 'Attendance';

  @override
  String get checkIn => 'Check In';

  @override
  String get checkOut => 'Check Out';

  @override
  String get punchSuccess => 'Punched in';

  @override
  String punchFailure(Object error) {
    return 'Check-in failed: $error';
  }

  @override
  String get punchNoLocation => 'Unable to detect location';

  @override
  String get punchLocationDenied => 'Location permission required';

  @override
  String get punchOffline => 'Check-in saved offline';

  @override
  String get locationsLabel => 'Attendance sites';

  @override
  String get locationManage => 'Manage check-in locations';

  @override
  String get devicesLabel => 'Devices';

  @override
  String get siteManage => 'Manage devices';

  @override
  String get usersManage => 'Manage users';

  @override
  String get trackingLabel => 'Tracking';

  @override
  String get trackingRestricted => 'Only admins and managers can view tracking';

  @override
  String get reportsMenu => 'Weekly and monthly attendance';

  @override
  String get settingsLabel => 'Settings';

  @override
  String get offlineModeLabel => 'Offline mode';

  @override
  String get supportLabel => 'Support & Help';

  @override
  String get operations => 'Operations';

  @override
  String get roleAdmin => 'Admin';

  @override
  String get roleCeo => 'CEO';

  @override
  String get roleHr => 'HR';

  @override
  String get roleManager => 'Manager';

  @override
  String get roleEmployee => 'Employee';

  @override
  String get roleAll => 'All';

  @override
  String get statusActive => 'Active';

  @override
  String get statusInactive => 'Inactive';

  @override
  String get statusPresent => 'Present';

  @override
  String get statusAbsent => 'Absent';

  @override
  String get statusLate => 'Late';

  @override
  String get departmentAll => 'All departments';

  @override
  String get commonOnline => 'Online';

  @override
  String get commonOffline => 'Offline';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonRefresh => 'Refresh';

  @override
  String get commonAll => 'All';

  @override
  String get drawerLimitedAccess => 'Limited access';

  @override
  String get drawerWorkspace => 'Workspace';

  @override
  String get drawerSupportTickets => 'Support tickets';

  @override
  String get drawerSupportTicketsIt =>
      'Review, assign, and resolve incoming issues';

  @override
  String get drawerSupportTicketsManager => 'Track department support tickets';

  @override
  String get drawerSupportTicketsEmployee =>
      'Report issues and follow their progress';

  @override
  String get drawerOperations => 'Operations';

  @override
  String get drawerAttendanceSites => 'Attendance sites';

  @override
  String get drawerAttendanceSitesSubtitle => 'Manage check-in locations';

  @override
  String get drawerManagedDevices => 'Managed devices';

  @override
  String get drawerManagedDevicesSubtitle => 'View bindings and unbind devices';

  @override
  String get drawerTeamMembers => 'Team members';

  @override
  String get drawerTeamMembersSubtitle => 'Create and manage users';

  @override
  String get drawerTeamTracking => 'Team tracking';

  @override
  String get drawerTeamTrackingSubtitle => 'Request employee locations';

  @override
  String get drawerSession => 'Session';

  @override
  String get drawerSignOutSubtitle => 'End this session on the device';

  @override
  String get drawerLanguage => 'Language';

  @override
  String get drawerChooseLanguage => 'Choose language';

  @override
  String get drawerChatGroups => 'Chat groups';

  @override
  String get drawerNewGroup => 'New group';

  @override
  String get drawerNoGroups => 'No groups yet';

  @override
  String get drawerNoGroupsHint => 'Tap + to create the first one.';

  @override
  String get drawerVersion => 'Version 1.0.1';

  @override
  String chatMemberSummary(Object members, Object online) {
    return '$online online • $members members';
  }

  @override
  String get chatNewGroupTitle => 'New chat group';

  @override
  String get chatNewGroupSubtitle =>
      'Create a new group and add members after setup.';

  @override
  String get chatGroupName => 'Group name';

  @override
  String get chatGroupDescription => 'Description';

  @override
  String get chatCreateGroup => 'Create group';

  @override
  String get attendanceTitle => 'Attendance';

  @override
  String get attendanceDayComplete => 'Day complete';

  @override
  String get attendanceOnTheClock => 'Checked in — on the clock';

  @override
  String get attendanceReady => 'Ready when you are';

  @override
  String get attendanceCheckInAction => 'Check in';

  @override
  String get punchWaitDontLeave => 'Please wait and keep this page open';

  @override
  String get punchWaitPreparing => 'Getting ready…';

  @override
  String get punchWaitLocation => 'Finding your location…';

  @override
  String get punchWaitSaving => 'Saving your attendance…';

  @override
  String get punchWaitOffline => 'No connection: saving on this phone…';

  @override
  String punchWaitSeconds(int seconds) {
    return '$seconds s';
  }

  @override
  String get attendanceCheckOutAction => 'Check out';

  @override
  String get attendanceCheckedIn => 'Checked in';

  @override
  String get attendanceCheckedOut => 'Checked out';

  @override
  String get attendanceInside => 'Inside';

  @override
  String get attendanceOutside => 'Outside';

  @override
  String get attendanceInsideArea => 'Inside the allowed area';

  @override
  String get attendanceOutsideArea => 'Outside the allowed area';

  @override
  String get attendanceRecorded => 'Recorded';

  @override
  String get attendanceFailed => 'Failed';

  @override
  String attendanceSiteDistance(Object distance, Object radius, Object site) {
    return '$site • $distance m away • allowed $radius m';
  }

  @override
  String get attendanceShowOnMap => 'Show on map';

  @override
  String get attendanceLedger => 'Ledger';

  @override
  String get attendanceTodaySummary => 'Today summary';

  @override
  String get attendanceNoRecordsYet => 'No attendance records yet.';

  @override
  String get attendancePermissionTitle => 'Location permission needed';

  @override
  String get attendancePermissionMessage =>
      'Attendance needs your location to verify the site. Enable it in Settings, then try again.';

  @override
  String get attendanceMockLocationTitle => 'Simulated location detected';

  @override
  String get attendanceMockLocationMessage =>
      'Your device reports a simulated location, so attendance was NOT recorded, and the administration has been notified of this attempt. Repeated attempts may lead to salary deductions. Turn off any location simulation app or developer setting, then try again.';

  @override
  String get mockAlertsTitle => 'Mock location alerts';

  @override
  String get mockAlertsEmpty => 'No simulated-location attempts recorded.';

  @override
  String get mockAlertsImmutableHint =>
      'Alerts are read-only audit evidence. They cannot be edited or deleted.';

  @override
  String mockAlertsReportedFix(Object lat, Object lng) {
    return 'Reported fix (fake): $lat, $lng';
  }

  @override
  String get mockAlertsFakeLabel => 'Fake fix';

  @override
  String get mockAlertsAccuracyLabel => 'Accuracy';

  @override
  String get drawerMockAlerts => 'Mock location alerts';

  @override
  String get drawerMockAlertsSubtitle => 'Simulated-location attempts';

  @override
  String get attendanceServiceTitle => 'Location services are off';

  @override
  String get attendanceServiceMessage =>
      'Switch location services on to check in. No location is recorded while they are off.';

  @override
  String get attendanceNoSitesTitle => 'No attendance sites yet';

  @override
  String get attendanceNoSitesMessage =>
      'Your admin has not added any attendance site. Check-in is unavailable until then.';

  @override
  String get attendanceOpenSettings => 'Open settings';

  @override
  String get attendanceSavingLocal => 'Saving on this device…';

  @override
  String get attendanceSavedLocalTitle => 'Saved on this device';

  @override
  String get attendanceSavedLocalMessage =>
      'Your attendance is stored on this phone and will sync later.';

  @override
  String get attendanceSyncNow => 'Sync now';

  @override
  String get attendanceUnconfirmedTitle => 'Submission unconfirmed';

  @override
  String get attendanceUnconfirmedMessage =>
      'We could not confirm your submission. Nothing was saved offline to avoid a duplicate.';

  @override
  String get attendanceSyncing => 'Syncing…';

  @override
  String get attendanceQueueTitle => 'On-device queue';

  @override
  String attendanceQueuePending(Object count) {
    return '$count event(s) saved on this device, awaiting sync.';
  }

  @override
  String attendanceQueueReview(Object count) {
    return '$count event(s) need admin review';
  }

  @override
  String attendanceQueueReviewReason(Object count, Object reason) {
    return '$count event(s) need admin review: $reason';
  }

  @override
  String get attendanceReviewAndSync => 'Review & sync';

  @override
  String get attendanceReviewQueue => 'Review queue';

  @override
  String get attendanceGettingPosition => 'Getting your position…';

  @override
  String attendanceWithinRadius(Object distance) {
    return 'Within allowed radius • $distance';
  }

  @override
  String attendanceOutsideRadius(Object distance, Object radius) {
    return 'Outside allowed range • $distance (allowed: ${radius}m)';
  }

  @override
  String attendanceAccuracy(Object accuracy) {
    return 'GPS accuracy: ±$accuracy m';
  }

  @override
  String attendanceAccuracyPercent(Object accuracy, Object percent) {
    return 'GPS accuracy: ±$accuracy m ($percent% accurate)';
  }

  @override
  String get attendanceBoundary => 'On the edge';

  @override
  String attendanceBoundaryRadius(Object distance, Object radius) {
    return 'On the edge • $distance (allowed: ${radius}m)';
  }

  @override
  String attendanceRangeBoundary(Object distance, Object radius) {
    return 'You are on the edge of the allowed range — $distance m from a $radius m radius. Move closer to the site and try again.';
  }

  @override
  String attendanceRangeOutside(Object distance, Object radius, Object site) {
    return 'You are outside the allowed range for $site ($distance m away, allowed $radius m). Move inside the site and try again.';
  }

  @override
  String get attendanceSwipeRefresh => 'Pull down to refresh your location';

  @override
  String get attendanceLocationSharing => 'Location sharing';

  @override
  String get attendanceLocationSharingNote =>
      'Current location is shared only when an authorized location request is received.';

  @override
  String get attendanceLocationRequested => 'Location requested — sharing…';

  @override
  String attendanceLastSharedAt(Object time) {
    return 'Last shared at $time';
  }

  @override
  String attendanceCheckInLine(Object checkIn, Object checkOut) {
    return 'Check in: $checkIn   Check out: $checkOut';
  }

  @override
  String attendanceSiteIn(Object site) {
    return 'In: $site';
  }

  @override
  String attendanceSiteOut(Object site) {
    return 'Out: $site';
  }

  @override
  String get attendanceVerificationLabel => 'Face verification';

  @override
  String get attendanceVerificationCheckIn => 'Check-in verification';

  @override
  String get attendanceVerificationCheckOut => 'Check-out verification';

  @override
  String get attendanceVerificationNotAttempted => 'Not attempted';

  @override
  String get attendanceVerificationFailed => 'Failed';

  @override
  String get attendanceVerificationVerified => 'Verified';

  @override
  String get attendanceVerificationUnknownLegacy => 'Not recorded (legacy)';

  @override
  String get attendanceVerificationRetiredNote =>
      'Face verification is retired. Attendance is validated by the GPS site check only; identity is not verified.';

  @override
  String get reportsPreviousPeriod => 'Previous period';

  @override
  String get reportsNoReportYet => 'No report yet.';

  @override
  String get reportsNoReportHint => 'Pull to refresh or pick a period.';

  @override
  String get reportsExportIncompleteTitle =>
      'Export possibly incomplete report?';

  @override
  String reportsExportIncompleteBody(Object limit, Object period) {
    return 'This $period report reached the $limit-record limit, so it may not contain every record. The exported file will be marked as potentially incomplete.';
  }

  @override
  String get reportsExportAnyway => 'Export anyway';

  @override
  String get reportsPresent => 'Present';

  @override
  String get reportsLate => 'Late';

  @override
  String get reportsHours => 'Hours';

  @override
  String get reportsNoAttendanceInPeriod => 'No attendance in this period.';

  @override
  String get reportsNoAttendanceHint => 'Records appear here after check-in.';

  @override
  String reportsDetailsCount(Object count) {
    return 'Details ($count)';
  }

  @override
  String reportsLimitNotice(Object limit) {
    return 'Reached the $limit-record limit — this report may be incomplete. Open a shorter period or a narrower scope for full totals.';
  }

  @override
  String get reportsReview => 'Review';

  @override
  String reportsDetailTimes(Object checkIn, Object checkOut, Object worked) {
    return 'Check in: $checkIn   Check out: $checkOut   Worked: $worked';
  }

  @override
  String reportsDurationMinutes(Object minutes) {
    return '${minutes}m';
  }

  @override
  String reportsDurationHours(Object hours, Object minutes) {
    return '${hours}h ${minutes}m';
  }

  @override
  String get sitesAdd => 'Add site';

  @override
  String get sitesAdminOnly => 'Only admins can manage attendance sites.';

  @override
  String get sitesEmptyHint => 'Add the first site to enable GPS check-in.';

  @override
  String sitesRadius(Object radius) {
    return 'Radius $radius m';
  }

  @override
  String get sitesAccepting => 'Accepting check-ins';

  @override
  String get sitesPaused => 'Paused';

  @override
  String get sitesEdit => 'Edit site';

  @override
  String get sitesSectionSite => 'Site';

  @override
  String get sitesNameHint => 'Site name (e.g. Head office)';

  @override
  String get sitesSectionLocation => 'Location';

  @override
  String get sitesLatHint => 'Latitude (e.g. 30.050700)';

  @override
  String get sitesLngHint => 'Longitude (e.g. 31.248900)';

  @override
  String get sitesMyLocation => 'My location';

  @override
  String get sitesPickOnMap => 'Pick on map';

  @override
  String get sitesGeofenceRadius => 'Geofence radius';

  @override
  String sitesRadiusHint(Object defaultRadius) {
    return 'Radius in meters (empty = ${defaultRadius}m)';
  }

  @override
  String get sitesServicesOff =>
      'Location services are switched off. Enable them first.';

  @override
  String get sitesPermissionDenied => 'Location permission was denied.';

  @override
  String get sitesPermissionDeniedForever =>
      'Location permission is permanently denied. Check Settings.';

  @override
  String sitesLocationError(Object error) {
    return 'Could not get your location. $error';
  }

  @override
  String get sitesMapTitle => 'Drop a pin';

  @override
  String get sitesMapCenter => 'Center on my location';

  @override
  String sitesMapPin(Object lat, Object lng) {
    return 'Pin: $lat, $lng';
  }

  @override
  String get sitesMapHint => 'Tap anywhere on the map to move the pin.';

  @override
  String get sitesMapUse => 'Use this location';

  @override
  String get sitesMapPermissionDenied =>
      'Location permission denied. Enable it in app settings.';

  @override
  String get sitesMapServicesOff => 'Location services are turned off.';

  @override
  String get devicesTitle => 'Managed devices';

  @override
  String get devicesAdminOnly => 'Only admins can manage devices.';

  @override
  String get devicesNoUsers => 'No users found.';

  @override
  String get devicesBoundDevice => 'Bound device';

  @override
  String get devicesNoDevice => 'No device bound';

  @override
  String get devicesBound => 'Bound';

  @override
  String get devicesUnbound => 'Unbound';

  @override
  String get devicesBindingUnknown => 'Binding date unknown';

  @override
  String devicesBoundOn(Object date) {
    return 'Bound $date';
  }

  @override
  String get devicesUnbind => 'Unbind';

  @override
  String get devicesUnbindTitle => 'Unbind device?';

  @override
  String devicesUnbindMessage(Object name) {
    return '$name will be able to bind a new device on next login. This cannot be undone automatically.';
  }

  @override
  String get usersTitle => 'Team members';

  @override
  String get usersAdminOnly => 'Only admins can manage users.';

  @override
  String get usersEmptyTitle => 'No users yet';

  @override
  String get usersEmptyHint => 'Add the first team member to get started.';

  @override
  String get usersNoMatch => 'No users match these filters';

  @override
  String get usersNoMatchHint => 'Try clearing the search or filters.';

  @override
  String get usersSearchHint => 'Search name, email or employee ID';

  @override
  String get devicesSearchHint => 'Search name, email, department or device';

  @override
  String get usersName => 'Name';

  @override
  String get usersEmployeeId => 'Employee ID';

  @override
  String get usersDevice => 'Device';

  @override
  String usersEditTooltip(Object name) {
    return 'Edit $name';
  }

  @override
  String usersIdValue(Object id) {
    return 'ID $id';
  }

  @override
  String get usersPersonal => 'Personal';

  @override
  String get usersAccess => 'Access';

  @override
  String get usersEmployeeIdTooShort => 'Employee ID looks too short';

  @override
  String get usersSelfWarning =>
      'You are editing your own account. Deactivating yourself will lock you out.';

  @override
  String get usersNoPasswordNote =>
      'No password here: the user receives an invitation email and chooses their own on first login.';

  @override
  String get usersDeactivateOwnTitle => 'Deactivate your own account?';

  @override
  String get usersDeactivateOwnMessage =>
      'You will be locked out immediately and another admin will have to reactivate you.';

  @override
  String get usersDeactivate => 'Deactivate';

  @override
  String get trackingTitle => 'Team tracking';

  @override
  String get trackingRefresh => 'Refresh requests';

  @override
  String get trackingAdminOnly => 'Only admins and managers can view tracking.';

  @override
  String get trackingNoEmployees => 'No employees found.';

  @override
  String get trackingRequestLocation => 'Request location';

  @override
  String get trackingExpire => 'Expire';

  @override
  String get trackingNoRequestLine => 'No request yet.';

  @override
  String get trackingResponded => 'Responded';

  @override
  String get trackingWaiting => 'Waiting for response…';

  @override
  String get trackingExpired => 'Expired';

  @override
  String get trackingAnswered => 'Answered';

  @override
  String get trackingPending => 'Pending';

  @override
  String get trackingNoRequest => 'No request';

  @override
  String ticketsDeptTitle(Object department) {
    return '$department Tickets';
  }

  @override
  String get ticketsRefresh => 'Refresh tickets';

  @override
  String get ticketsNone => 'No tickets found';

  @override
  String ticketsNoneHint(Object department) {
    return 'Tickets from the $department department will appear here.';
  }

  @override
  String get ticketsDeptLabel => 'DEPARTMENT';

  @override
  String ticketsOverview(Object department) {
    return '$department overview';
  }

  @override
  String ticketsStats(
    Object active,
    Object pending,
    Object resolved,
    Object total,
  ) {
    return '$total total  •  $pending pending  •  $active active  •  $resolved resolved';
  }

  @override
  String ticketsReportedBy(Object name) {
    return 'Reported by $name';
  }

  @override
  String ticketsAssignedTo(Object name) {
    return 'Assigned to $name';
  }

  @override
  String get ticketsStatusPending => 'Pending';

  @override
  String get ticketsStatusInProgress => 'In Progress';

  @override
  String get ticketsStatusResolved => 'Resolved';

  @override
  String get ticketsStatusClosed => 'Closed';

  @override
  String get overtimeTitle => 'Overtime';

  @override
  String get overtimeSubmit => 'Submit overtime';

  @override
  String get overtimeDate => 'Date';

  @override
  String get overtimeStart => 'Start time';

  @override
  String get overtimeEnd => 'End time';

  @override
  String get overtimeReason => 'Reason';

  @override
  String get overtimeSubmitting => 'Submitting…';

  @override
  String get overtimeSubmitAction => 'Submit';

  @override
  String get overtimeListTitle => 'Overtime sessions';

  @override
  String get overtimeNowTitle => 'On overtime right now';

  @override
  String get overtimeEmpty => 'No overtime sessions yet.';

  @override
  String get overtimeApprove => 'Approve';

  @override
  String get overtimeReject => 'Reject';

  @override
  String get overtimeApproved => 'Approved';

  @override
  String get overtimeRejected => 'Rejected';

  @override
  String get overtimePending => 'Pending';

  @override
  String get overtimeNote => 'Note';

  @override
  String get overtimeStartAction => 'Start overtime';

  @override
  String get overtimeEndAction => 'End overtime';

  @override
  String get overtimeStartedAt => 'Started at';

  @override
  String get overtimeSite => 'Site';

  @override
  String get overtimeInProgress => 'In progress';

  @override
  String get leaveTitle => 'Leave';

  @override
  String get leaveSubmit => 'Request leave';

  @override
  String get leaveType => 'Leave type';

  @override
  String get leaveTypeAnnual => 'Annual';

  @override
  String get leaveTypeSick => 'Sick';

  @override
  String get leaveTypeUnpaid => 'Unpaid';

  @override
  String get leaveTypeOther => 'Other';

  @override
  String get leaveStart => 'Start date';

  @override
  String get leaveEnd => 'End date';

  @override
  String get leaveReason => 'Reason';

  @override
  String get leaveSubmitting => 'Submitting…';

  @override
  String get leaveSubmitAction => 'Submit';

  @override
  String get leaveListTitle => 'My leave requests';

  @override
  String get leaveEmpty => 'No leave requests yet.';

  @override
  String get leaveApprove => 'Approve';

  @override
  String get leaveReject => 'Reject';

  @override
  String get leaveApproved => 'Approved';

  @override
  String get leaveRejected => 'Rejected';

  @override
  String get leavePending => 'Pending';

  @override
  String get leaveNote => 'Note';

  @override
  String get zoneEditorTitle => 'Draw geofence zone';

  @override
  String get zoneEditorSave => 'Save zone';

  @override
  String get zoneEditorNeedThreePoints =>
      'Add at least 3 points to form a zone';

  @override
  String zoneEditorVertexCount(Object count) {
    return '$count vertices';
  }

  @override
  String zoneEditorArea(Object area) {
    return '$area m²';
  }

  @override
  String get zoneEditorUndo => 'Undo';

  @override
  String get zoneEditorClear => 'Clear';

  @override
  String get zoneEditorDeleteVertex => 'Delete point';

  @override
  String get sitesZoneType => 'Zone type';

  @override
  String get sitesZoneCircle => 'Circle (radius)';

  @override
  String get sitesZonePolygon => 'Polygon (drawn)';

  @override
  String get sitesDrawZone => 'Draw zone on map';

  @override
  String sitesZoneVertices(Object count) {
    return '$count vertices drawn';
  }

  @override
  String get sitesZone => 'Zone';

  @override
  String get sitesZoneOnMap => 'Site zone on map';

  @override
  String get updateRequiredTitle => 'Update required';

  @override
  String get updateRequiredBody =>
      'This version of the app is no longer supported. Install the latest version to keep recording attendance.';

  @override
  String get updateNow => 'Update now';

  @override
  String get updateCheckAgain => 'Check again';

  @override
  String get updatePatchTitle => 'Update ready';

  @override
  String get updatePatchDownloadingBody =>
      'Downloading a required update. This only takes a moment.';

  @override
  String get updatePatchReadyBody =>
      'The update is downloaded. Close the app completely, then open it again to continue.';

  @override
  String get updatePatchFailedBody =>
      'The update could not be downloaded. Check your internet connection and try again.';

  @override
  String get updatePatchReopen => 'Close and reopen the app';

  @override
  String get updateOpenFailed =>
      'Could not open the update link. Try again, or ask your administrator for the latest build.';

  @override
  String updateCurrentVersion(String version) {
    return 'Current version: $version';
  }

  @override
  String updateRequiredVersion(String version) {
    return 'Required version: $version';
  }

  @override
  String get faceTitle => 'Face check';

  @override
  String get faceConsentBody =>
      'Your company checks your face when you check in and out. We save a face print once: numbers only, never a photo. Only you and your company\'s admins can see it, and an admin can delete it.';

  @override
  String get faceConsentAgree => 'I agree';

  @override
  String get faceCancel => 'Cancel';

  @override
  String get faceLookAtCamera => 'Look at the camera';

  @override
  String get faceBlink => 'Blink once';

  @override
  String get faceTurnLeft => 'Turn your head to your left, then back';

  @override
  String get faceTurnRight => 'Turn your head to your right, then back';

  @override
  String get faceHoldStill => 'Hold still…';

  @override
  String faceRetry(int attempt, int total) {
    return 'That did not match. Try again ($attempt of $total)';
  }

  @override
  String get faceEnrolled => 'Your face is saved';

  @override
  String get faceBlocked =>
      'Face check failed, so the attendance was not recorded.';

  @override
  String get faceUnavailable =>
      'No saved face print on this device, so this attendance is recorded without a face check.';

  @override
  String get faceEnrollFailed =>
      'Could not capture your face. Try again in better light.';

  @override
  String get faceCameraError => 'The camera could not start.';

  @override
  String faceSamples(int done, int total) {
    return 'Capturing $done of $total';
  }

  @override
  String get faceLookStraight => 'Look straight at the camera';

  @override
  String get facePoseLeft => 'Slowly turn your head to your left';

  @override
  String get facePoseRight => 'Slowly turn your head to your right';

  @override
  String get facePoseUp => 'Tilt your head up a little';

  @override
  String get facePoseDown => 'Tilt your head down a little';

  @override
  String get faceHintNoFace => 'Put your face inside the circle';

  @override
  String get faceHintManyFaces => 'Only one person in front of the camera';

  @override
  String get faceHintTooFar => 'Come a little closer';

  @override
  String get faceHintTooClose => 'Move back a little';

  @override
  String get faceHintOffCenter => 'Center your face in the circle';

  @override
  String get faceHintEyesClosed => 'Keep your eyes open';

  @override
  String faceMovement(int n, int total) {
    return 'Movement $n of $total';
  }

  @override
  String get faceSpoof =>
      'This looks like a photo or a screen. Use your real face.';

  @override
  String get faceEnrollTitle => 'Set up face check';

  @override
  String get faceEnrollTips =>
      'Stand in good light, take off sunglasses or a mask, and hold the phone in front of your face.\n\n1. Look straight at the camera and hold still until the ring starts filling.\n2. Turn your head a little to either side, as if looking at your shoulder, and hold for two seconds.\n3. Turn to the other side and hold for two seconds.\n\nThe screen tells you to turn more or to hold. It all takes under a minute.';

  @override
  String get faceDemoStraight => '1. Look straight at the camera';

  @override
  String get faceDemoSide => '2. Turn your head a little to one side and hold';

  @override
  String get faceDemoOther => '3. Then to the other side and hold';

  @override
  String get faceTurnAnySide =>
      'Turn your head a little to either side, as if looking at your shoulder, and hold';

  @override
  String get faceTurnOtherSide => 'Good! Now turn to the other side and hold';

  @override
  String get faceAdviceTurnMore => 'Turn a bit more…';

  @override
  String get faceAdviceTurnLess => 'Too far, come back a little';

  @override
  String get faceAdviceOtherWay => 'No, the other side';

  @override
  String get faceAdviceHold => 'That\'s it, hold still…';

  @override
  String get faceVerified => 'Face verified';

  @override
  String get faceUnavailableBlocked =>
      'No saved face on this device and you are offline. Connect to the internet and try again.';

  @override
  String get faceSettingsTitle => 'Face check settings';

  @override
  String get faceSettingsSubtitle => 'Face check on check-in and check-out';

  @override
  String get faceRequiredLabel => 'Require face check on every punch';

  @override
  String get faceThresholdLabel => 'Match strictness';

  @override
  String get faceThresholdHelp =>
      'Higher is stricter: look-alikes do not pass, but people may need to retry more.';

  @override
  String get faceFailModeLabel => 'After 3 failed tries';

  @override
  String get faceFailReview => 'Record the punch for admin review';

  @override
  String get faceFailBlock => 'Refuse the punch';

  @override
  String get faceSettingsSave => 'Save';

  @override
  String get faceSettingsSaved => 'Saved';

  @override
  String get myFaceTitle => 'My face';

  @override
  String get myFaceSubtitle => 'Register or test your face';

  @override
  String get myFaceNotEnrolled => 'Your face is not registered yet.';

  @override
  String get myFaceEnrolled => 'Your face is registered.';

  @override
  String get myFaceEnrollAction => 'Register my face';

  @override
  String get myFaceVerifyAction => 'Test face check';

  @override
  String get myFaceDeleteAction => 'Delete and register again';

  @override
  String get myFaceDeleteConfirm => 'Delete';

  @override
  String get myFaceDeleteBody =>
      'Your saved face will be deleted. You can register again right away.';

  @override
  String get myFaceAskAdmin =>
      'To register again, ask your admin to delete your saved face.';

  @override
  String myFaceMatch(String score) {
    return 'Match (score $score)';
  }

  @override
  String myFaceNoMatch(String score) {
    return 'No match (score $score)';
  }

  @override
  String get faceStarting =>
      'Getting the camera ready and loading the face model (the first time can take a minute)…';

  @override
  String get faceStartRetry => 'Try the camera again';
}
