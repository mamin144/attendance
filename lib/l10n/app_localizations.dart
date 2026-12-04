import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Attendance'**
  String get appTitle;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get signIn;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign Out'**
  String get signOut;

  /// No description provided for @welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome to {appName}'**
  String welcome(Object appName);

  /// No description provided for @loginEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get loginEmailLabel;

  /// No description provided for @loginEmailHint.
  ///
  /// In en, this message translates to:
  /// **'name@example.com'**
  String get loginEmailHint;

  /// No description provided for @loginPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPasswordLabel;

  /// No description provided for @loginPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get loginPasswordHint;

  /// No description provided for @loginButton.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get loginButton;

  /// No description provided for @loginForgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get loginForgotPassword;

  /// No description provided for @welcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get welcomeBack;

  /// No description provided for @signInSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your company account to continue.'**
  String get signInSubtitle;

  /// No description provided for @workforceLabel.
  ///
  /// In en, this message translates to:
  /// **'Workforce'**
  String get workforceLabel;

  /// No description provided for @rememberMe.
  ///
  /// In en, this message translates to:
  /// **'Remember me'**
  String get rememberMe;

  /// No description provided for @loginGuestButton.
  ///
  /// In en, this message translates to:
  /// **'Continue as Guest'**
  String get loginGuestButton;

  /// No description provided for @loginGuestError.
  ///
  /// In en, this message translates to:
  /// **'Guest access is not enabled'**
  String get loginGuestError;

  /// No description provided for @authEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Email is required'**
  String get authEmailRequired;

  /// No description provided for @authEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get authEmailInvalid;

  /// No description provided for @loginAccountsNote.
  ///
  /// In en, this message translates to:
  /// **'Accounts are created by your admin.'**
  String get loginAccountsNote;

  /// No description provided for @authPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Password is required'**
  String get authPasswordRequired;

  /// No description provided for @authPasswordTooShort.
  ///
  /// In en, this message translates to:
  /// **'Password must be at least 6 characters'**
  String get authPasswordTooShort;

  /// No description provided for @authGuestNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Guest access is not enabled'**
  String get authGuestNotAllowed;

  /// No description provided for @authGateLoading.
  ///
  /// In en, this message translates to:
  /// **'Verifying your session...'**
  String get authGateLoading;

  /// No description provided for @profileTab.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTab;

  /// No description provided for @profileName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get profileName;

  /// No description provided for @profileEmail.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get profileEmail;

  /// No description provided for @profilePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone number (optional)'**
  String get profilePhone;

  /// No description provided for @profileEmployeeId.
  ///
  /// In en, this message translates to:
  /// **'Employee ID (optional)'**
  String get profileEmployeeId;

  /// No description provided for @profileDepartment.
  ///
  /// In en, this message translates to:
  /// **'Department'**
  String get profileDepartment;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get profileTitle;

  /// No description provided for @profileRole.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get profileRole;

  /// No description provided for @profileStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get profileStatus;

  /// No description provided for @profileSave.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get profileSave;

  /// No description provided for @profileUpdated.
  ///
  /// In en, this message translates to:
  /// **'Profile updated'**
  String get profileUpdated;

  /// No description provided for @profileSaveError.
  ///
  /// In en, this message translates to:
  /// **'Failed to update profile'**
  String get profileSaveError;

  /// No description provided for @adminUsersTab.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get adminUsersTab;

  /// No description provided for @addUser.
  ///
  /// In en, this message translates to:
  /// **'Add user'**
  String get addUser;

  /// No description provided for @editUser.
  ///
  /// In en, this message translates to:
  /// **'Edit user'**
  String get editUser;

  /// No description provided for @createUser.
  ///
  /// In en, this message translates to:
  /// **'Create user'**
  String get createUser;

  /// No description provided for @saveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveChanges;

  /// No description provided for @fullName.
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get fullName;

  /// No description provided for @emailAddress.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get emailAddress;

  /// No description provided for @phoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Phone number (optional)'**
  String get phoneLabel;

  /// No description provided for @employeeIdLabel.
  ///
  /// In en, this message translates to:
  /// **'Employee ID (optional)'**
  String get employeeIdLabel;

  /// No description provided for @roleLabel.
  ///
  /// In en, this message translates to:
  /// **'Role'**
  String get roleLabel;

  /// No description provided for @statusLabel.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get statusLabel;

  /// No description provided for @employment.
  ///
  /// In en, this message translates to:
  /// **'Employment'**
  String get employment;

  /// No description provided for @departmentLabel.
  ///
  /// In en, this message translates to:
  /// **'Department'**
  String get departmentLabel;

  /// No description provided for @titleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get titleLabel;

  /// No description provided for @selectRole.
  ///
  /// In en, this message translates to:
  /// **'Select a role'**
  String get selectRole;

  /// No description provided for @selectStatus.
  ///
  /// In en, this message translates to:
  /// **'Select a status'**
  String get selectStatus;

  /// No description provided for @nameRequired.
  ///
  /// In en, this message translates to:
  /// **'Name is required'**
  String get nameRequired;

  /// No description provided for @emailRequired.
  ///
  /// In en, this message translates to:
  /// **'Email is required'**
  String get emailRequired;

  /// No description provided for @emailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get emailInvalid;

  /// No description provided for @employeeIdInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid employee ID (5-10 alphanumeric characters)'**
  String get employeeIdInvalid;

  /// No description provided for @createUserSuccess.
  ///
  /// In en, this message translates to:
  /// **'New Hire'**
  String get createUserSuccess;

  /// No description provided for @userUpdated.
  ///
  /// In en, this message translates to:
  /// **'User updated'**
  String get userUpdated;

  /// No description provided for @deactivateOwnAccount.
  ///
  /// In en, this message translates to:
  /// **'Deactivate your own account?'**
  String get deactivateOwnAccount;

  /// No description provided for @deactivateOwnMessage.
  ///
  /// In en, this message translates to:
  /// **'You will be locked out immediately and another admin will have to reactivate you.'**
  String get deactivateOwnMessage;

  /// No description provided for @deactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get deactivate;

  /// No description provided for @deactivateConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Account deactivated'**
  String get deactivateConfirmed;

  /// No description provided for @signInSuccess.
  ///
  /// In en, this message translates to:
  /// **'Signed in successfully'**
  String get signInSuccess;

  /// No description provided for @signInFailure.
  ///
  /// In en, this message translates to:
  /// **'Sign in failed: {error}'**
  String signInFailure(Object error);

  /// No description provided for @signOutSuccess.
  ///
  /// In en, this message translates to:
  /// **'Signed out'**
  String get signOutSuccess;

  /// No description provided for @reportsTab.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTab;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTitle;

  /// No description provided for @reportDay.
  ///
  /// In en, this message translates to:
  /// **'Day'**
  String get reportDay;

  /// No description provided for @reportWeek.
  ///
  /// In en, this message translates to:
  /// **'Week'**
  String get reportWeek;

  /// No description provided for @reportMonth.
  ///
  /// In en, this message translates to:
  /// **'Month'**
  String get reportMonth;

  /// No description provided for @reportAllSites.
  ///
  /// In en, this message translates to:
  /// **'All sites'**
  String get reportAllSites;

  /// No description provided for @reportSiteFilter.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get reportSiteFilter;

  /// No description provided for @reportsNoSiteRecords.
  ///
  /// In en, this message translates to:
  /// **'No records for this site'**
  String get reportsNoSiteRecords;

  /// No description provided for @reportsNoSiteRecordsHint.
  ///
  /// In en, this message translates to:
  /// **'Try another site or a wider period.'**
  String get reportsNoSiteRecordsHint;

  /// No description provided for @reportToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get reportToday;

  /// No description provided for @reportNextPeriod.
  ///
  /// In en, this message translates to:
  /// **'Next period'**
  String get reportNextPeriod;

  /// No description provided for @exportExcel.
  ///
  /// In en, this message translates to:
  /// **'Export Excel'**
  String get exportExcel;

  /// No description provided for @exporting.
  ///
  /// In en, this message translates to:
  /// **'Exporting…'**
  String get exporting;

  /// No description provided for @exportComplete.
  ///
  /// In en, this message translates to:
  /// **'Report exported to {fileName}'**
  String exportComplete(Object fileName);

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String exportFailed(Object error);

  /// No description provided for @exportRestricted.
  ///
  /// In en, this message translates to:
  /// **'Only admins and managers can export reports'**
  String get exportRestricted;

  /// No description provided for @reportNoData.
  ///
  /// In en, this message translates to:
  /// **'No attendance records found for this period'**
  String get reportNoData;

  /// No description provided for @reportReachedLimit.
  ///
  /// In en, this message translates to:
  /// **'This {period} report reached the {limit} record limit'**
  String reportReachedLimit(Object limit, Object period);

  /// No description provided for @employeeOwnReportHint.
  ///
  /// In en, this message translates to:
  /// **'You are viewing your own report'**
  String get employeeOwnReportHint;

  /// No description provided for @attendanceLabel.
  ///
  /// In en, this message translates to:
  /// **'Attendance'**
  String get attendanceLabel;

  /// No description provided for @checkIn.
  ///
  /// In en, this message translates to:
  /// **'Check In'**
  String get checkIn;

  /// No description provided for @checkOut.
  ///
  /// In en, this message translates to:
  /// **'Check Out'**
  String get checkOut;

  /// No description provided for @punchSuccess.
  ///
  /// In en, this message translates to:
  /// **'Punched in'**
  String get punchSuccess;

  /// No description provided for @punchFailure.
  ///
  /// In en, this message translates to:
  /// **'Check-in failed: {error}'**
  String punchFailure(Object error);

  /// No description provided for @punchNoLocation.
  ///
  /// In en, this message translates to:
  /// **'Unable to detect location'**
  String get punchNoLocation;

  /// No description provided for @punchLocationDenied.
  ///
  /// In en, this message translates to:
  /// **'Location permission required'**
  String get punchLocationDenied;

  /// No description provided for @punchOffline.
  ///
  /// In en, this message translates to:
  /// **'Check-in saved offline'**
  String get punchOffline;

  /// No description provided for @locationsLabel.
  ///
  /// In en, this message translates to:
  /// **'Attendance sites'**
  String get locationsLabel;

  /// No description provided for @locationManage.
  ///
  /// In en, this message translates to:
  /// **'Manage check-in locations'**
  String get locationManage;

  /// No description provided for @devicesLabel.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get devicesLabel;

  /// No description provided for @siteManage.
  ///
  /// In en, this message translates to:
  /// **'Manage devices'**
  String get siteManage;

  /// No description provided for @usersManage.
  ///
  /// In en, this message translates to:
  /// **'Manage users'**
  String get usersManage;

  /// No description provided for @trackingLabel.
  ///
  /// In en, this message translates to:
  /// **'Tracking'**
  String get trackingLabel;

  /// No description provided for @trackingRestricted.
  ///
  /// In en, this message translates to:
  /// **'Only admins and managers can view tracking'**
  String get trackingRestricted;

  /// No description provided for @reportsMenu.
  ///
  /// In en, this message translates to:
  /// **'Weekly and monthly attendance'**
  String get reportsMenu;

  /// No description provided for @settingsLabel.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsLabel;

  /// No description provided for @offlineModeLabel.
  ///
  /// In en, this message translates to:
  /// **'Offline mode'**
  String get offlineModeLabel;

  /// No description provided for @supportLabel.
  ///
  /// In en, this message translates to:
  /// **'Support & Help'**
  String get supportLabel;

  /// No description provided for @operations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get operations;

  /// No description provided for @roleAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin'**
  String get roleAdmin;

  /// No description provided for @roleCeo.
  ///
  /// In en, this message translates to:
  /// **'CEO'**
  String get roleCeo;

  /// No description provided for @roleHr.
  ///
  /// In en, this message translates to:
  /// **'HR'**
  String get roleHr;

  /// No description provided for @roleManager.
  ///
  /// In en, this message translates to:
  /// **'Manager'**
  String get roleManager;

  /// No description provided for @roleEmployee.
  ///
  /// In en, this message translates to:
  /// **'Employee'**
  String get roleEmployee;

  /// No description provided for @roleAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get roleAll;

  /// No description provided for @statusActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get statusActive;

  /// No description provided for @statusInactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get statusInactive;

  /// No description provided for @statusPresent.
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get statusPresent;

  /// No description provided for @statusAbsent.
  ///
  /// In en, this message translates to:
  /// **'Absent'**
  String get statusAbsent;

  /// No description provided for @statusLate.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get statusLate;

  /// No description provided for @departmentAll.
  ///
  /// In en, this message translates to:
  /// **'All departments'**
  String get departmentAll;

  /// No description provided for @commonOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get commonOnline;

  /// No description provided for @commonOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get commonOffline;

  /// No description provided for @commonCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// No description provided for @commonRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get commonRefresh;

  /// No description provided for @commonAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get commonAll;

  /// No description provided for @drawerLimitedAccess.
  ///
  /// In en, this message translates to:
  /// **'Limited access'**
  String get drawerLimitedAccess;

  /// No description provided for @drawerWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get drawerWorkspace;

  /// No description provided for @drawerSupportTickets.
  ///
  /// In en, this message translates to:
  /// **'Support tickets'**
  String get drawerSupportTickets;

  /// No description provided for @drawerSupportTicketsIt.
  ///
  /// In en, this message translates to:
  /// **'Review, assign, and resolve incoming issues'**
  String get drawerSupportTicketsIt;

  /// No description provided for @drawerSupportTicketsManager.
  ///
  /// In en, this message translates to:
  /// **'Track department support tickets'**
  String get drawerSupportTicketsManager;

  /// No description provided for @drawerSupportTicketsEmployee.
  ///
  /// In en, this message translates to:
  /// **'Report issues and follow their progress'**
  String get drawerSupportTicketsEmployee;

  /// No description provided for @drawerOperations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get drawerOperations;

  /// No description provided for @drawerAttendanceSites.
  ///
  /// In en, this message translates to:
  /// **'Attendance sites'**
  String get drawerAttendanceSites;

  /// No description provided for @drawerAttendanceSitesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage check-in locations'**
  String get drawerAttendanceSitesSubtitle;

  /// No description provided for @drawerManagedDevices.
  ///
  /// In en, this message translates to:
  /// **'Managed devices'**
  String get drawerManagedDevices;

  /// No description provided for @drawerManagedDevicesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'View bindings and unbind devices'**
  String get drawerManagedDevicesSubtitle;

  /// No description provided for @drawerTeamMembers.
  ///
  /// In en, this message translates to:
  /// **'Team members'**
  String get drawerTeamMembers;

  /// No description provided for @drawerTeamMembersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create and manage users'**
  String get drawerTeamMembersSubtitle;

  /// No description provided for @drawerTeamTracking.
  ///
  /// In en, this message translates to:
  /// **'Team tracking'**
  String get drawerTeamTracking;

  /// No description provided for @drawerTeamTrackingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Request employee locations'**
  String get drawerTeamTrackingSubtitle;

  /// No description provided for @drawerSession.
  ///
  /// In en, this message translates to:
  /// **'Session'**
  String get drawerSession;

  /// No description provided for @drawerSignOutSubtitle.
  ///
  /// In en, this message translates to:
  /// **'End this session on the device'**
  String get drawerSignOutSubtitle;

  /// No description provided for @drawerLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get drawerLanguage;

  /// No description provided for @drawerChooseLanguage.
  ///
  /// In en, this message translates to:
  /// **'Choose language'**
  String get drawerChooseLanguage;

  /// No description provided for @drawerChatGroups.
  ///
  /// In en, this message translates to:
  /// **'Chat groups'**
  String get drawerChatGroups;

  /// No description provided for @drawerNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get drawerNewGroup;

  /// No description provided for @drawerNoGroups.
  ///
  /// In en, this message translates to:
  /// **'No groups yet'**
  String get drawerNoGroups;

  /// No description provided for @drawerNoGroupsHint.
  ///
  /// In en, this message translates to:
  /// **'Tap + to create the first one.'**
  String get drawerNoGroupsHint;

  /// No description provided for @drawerVersion.
  ///
  /// In en, this message translates to:
  /// **'Version 1.0.1'**
  String get drawerVersion;

  /// No description provided for @chatMemberSummary.
  ///
  /// In en, this message translates to:
  /// **'{online} online • {members} members'**
  String chatMemberSummary(Object members, Object online);

  /// No description provided for @chatNewGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'New chat group'**
  String get chatNewGroupTitle;

  /// No description provided for @chatNewGroupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Create a new group and add members after setup.'**
  String get chatNewGroupSubtitle;

  /// No description provided for @chatGroupName.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get chatGroupName;

  /// No description provided for @chatGroupDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get chatGroupDescription;

  /// No description provided for @chatCreateGroup.
  ///
  /// In en, this message translates to:
  /// **'Create group'**
  String get chatCreateGroup;

  /// No description provided for @attendanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Attendance'**
  String get attendanceTitle;

  /// No description provided for @attendanceDayComplete.
  ///
  /// In en, this message translates to:
  /// **'Day complete'**
  String get attendanceDayComplete;

  /// No description provided for @attendanceOnTheClock.
  ///
  /// In en, this message translates to:
  /// **'Checked in — on the clock'**
  String get attendanceOnTheClock;

  /// No description provided for @attendanceReady.
  ///
  /// In en, this message translates to:
  /// **'Ready when you are'**
  String get attendanceReady;

  /// No description provided for @attendanceCheckInAction.
  ///
  /// In en, this message translates to:
  /// **'Check in'**
  String get attendanceCheckInAction;

  /// No description provided for @punchWaitDontLeave.
  ///
  /// In en, this message translates to:
  /// **'Please wait and keep this page open'**
  String get punchWaitDontLeave;

  /// No description provided for @punchWaitPreparing.
  ///
  /// In en, this message translates to:
  /// **'Getting ready…'**
  String get punchWaitPreparing;

  /// No description provided for @punchWaitLocation.
  ///
  /// In en, this message translates to:
  /// **'Finding your location…'**
  String get punchWaitLocation;

  /// No description provided for @punchWaitSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving your attendance…'**
  String get punchWaitSaving;

  /// No description provided for @punchWaitOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection: saving on this phone…'**
  String get punchWaitOffline;

  /// No description provided for @punchWaitSeconds.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String punchWaitSeconds(int seconds);

  /// No description provided for @attendanceCheckOutAction.
  ///
  /// In en, this message translates to:
  /// **'Check out'**
  String get attendanceCheckOutAction;

  /// No description provided for @attendanceCheckedIn.
  ///
  /// In en, this message translates to:
  /// **'Checked in'**
  String get attendanceCheckedIn;

  /// No description provided for @attendanceCheckedOut.
  ///
  /// In en, this message translates to:
  /// **'Checked out'**
  String get attendanceCheckedOut;

  /// No description provided for @attendanceInside.
  ///
  /// In en, this message translates to:
  /// **'Inside'**
  String get attendanceInside;

  /// No description provided for @attendanceOutside.
  ///
  /// In en, this message translates to:
  /// **'Outside'**
  String get attendanceOutside;

  /// No description provided for @attendanceInsideArea.
  ///
  /// In en, this message translates to:
  /// **'Inside the allowed area'**
  String get attendanceInsideArea;

  /// No description provided for @attendanceOutsideArea.
  ///
  /// In en, this message translates to:
  /// **'Outside the allowed area'**
  String get attendanceOutsideArea;

  /// No description provided for @attendanceRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get attendanceRecorded;

  /// No description provided for @attendanceFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get attendanceFailed;

  /// No description provided for @attendanceSiteDistance.
  ///
  /// In en, this message translates to:
  /// **'{site} • {distance} m away • allowed {radius} m'**
  String attendanceSiteDistance(Object distance, Object radius, Object site);

  /// No description provided for @attendanceShowOnMap.
  ///
  /// In en, this message translates to:
  /// **'Show on map'**
  String get attendanceShowOnMap;

  /// No description provided for @attendanceLedger.
  ///
  /// In en, this message translates to:
  /// **'Ledger'**
  String get attendanceLedger;

  /// No description provided for @attendanceTodaySummary.
  ///
  /// In en, this message translates to:
  /// **'Today summary'**
  String get attendanceTodaySummary;

  /// No description provided for @attendanceNoRecordsYet.
  ///
  /// In en, this message translates to:
  /// **'No attendance records yet.'**
  String get attendanceNoRecordsYet;

  /// No description provided for @attendancePermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Location permission needed'**
  String get attendancePermissionTitle;

  /// No description provided for @attendancePermissionMessage.
  ///
  /// In en, this message translates to:
  /// **'Attendance needs your location to verify the site. Enable it in Settings, then try again.'**
  String get attendancePermissionMessage;

  /// No description provided for @attendanceMockLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'Simulated location detected'**
  String get attendanceMockLocationTitle;

  /// No description provided for @attendanceMockLocationMessage.
  ///
  /// In en, this message translates to:
  /// **'Your device reports a simulated location, so attendance was NOT recorded, and the administration has been notified of this attempt. Repeated attempts may lead to salary deductions. Turn off any location simulation app or developer setting, then try again.'**
  String get attendanceMockLocationMessage;

  /// No description provided for @mockAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Mock location alerts'**
  String get mockAlertsTitle;

  /// No description provided for @mockAlertsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No simulated-location attempts recorded.'**
  String get mockAlertsEmpty;

  /// No description provided for @mockAlertsImmutableHint.
  ///
  /// In en, this message translates to:
  /// **'Alerts are read-only audit evidence. They cannot be edited or deleted.'**
  String get mockAlertsImmutableHint;

  /// No description provided for @mockAlertsReportedFix.
  ///
  /// In en, this message translates to:
  /// **'Reported fix (fake): {lat}, {lng}'**
  String mockAlertsReportedFix(Object lat, Object lng);

  /// No description provided for @mockAlertsFakeLabel.
  ///
  /// In en, this message translates to:
  /// **'Fake fix'**
  String get mockAlertsFakeLabel;

  /// No description provided for @mockAlertsAccuracyLabel.
  ///
  /// In en, this message translates to:
  /// **'Accuracy'**
  String get mockAlertsAccuracyLabel;

  /// No description provided for @drawerMockAlerts.
  ///
  /// In en, this message translates to:
  /// **'Mock location alerts'**
  String get drawerMockAlerts;

  /// No description provided for @drawerMockAlertsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Simulated-location attempts'**
  String get drawerMockAlertsSubtitle;

  /// No description provided for @attendanceServiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Location services are off'**
  String get attendanceServiceTitle;

  /// No description provided for @attendanceServiceMessage.
  ///
  /// In en, this message translates to:
  /// **'Switch location services on to check in. No location is recorded while they are off.'**
  String get attendanceServiceMessage;

  /// No description provided for @attendanceNoSitesTitle.
  ///
  /// In en, this message translates to:
  /// **'No attendance sites yet'**
  String get attendanceNoSitesTitle;

  /// No description provided for @attendanceNoSitesMessage.
  ///
  /// In en, this message translates to:
  /// **'Your admin has not added any attendance site. Check-in is unavailable until then.'**
  String get attendanceNoSitesMessage;

  /// No description provided for @attendanceOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get attendanceOpenSettings;

  /// No description provided for @attendanceSavingLocal.
  ///
  /// In en, this message translates to:
  /// **'Saving on this device…'**
  String get attendanceSavingLocal;

  /// No description provided for @attendanceSavedLocalTitle.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device'**
  String get attendanceSavedLocalTitle;

  /// No description provided for @attendanceSavedLocalMessage.
  ///
  /// In en, this message translates to:
  /// **'Your attendance is stored on this phone and will sync later.'**
  String get attendanceSavedLocalMessage;

  /// No description provided for @attendanceSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get attendanceSyncNow;

  /// No description provided for @attendanceUnconfirmedTitle.
  ///
  /// In en, this message translates to:
  /// **'Submission unconfirmed'**
  String get attendanceUnconfirmedTitle;

  /// No description provided for @attendanceUnconfirmedMessage.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm your submission. Nothing was saved offline to avoid a duplicate.'**
  String get attendanceUnconfirmedMessage;

  /// No description provided for @attendanceSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get attendanceSyncing;

  /// No description provided for @attendanceQueueTitle.
  ///
  /// In en, this message translates to:
  /// **'On-device queue'**
  String get attendanceQueueTitle;

  /// No description provided for @attendanceQueuePending.
  ///
  /// In en, this message translates to:
  /// **'{count} event(s) saved on this device, awaiting sync.'**
  String attendanceQueuePending(Object count);

  /// No description provided for @attendanceQueueReview.
  ///
  /// In en, this message translates to:
  /// **'{count} event(s) need admin review'**
  String attendanceQueueReview(Object count);

  /// No description provided for @attendanceQueueReviewReason.
  ///
  /// In en, this message translates to:
  /// **'{count} event(s) need admin review: {reason}'**
  String attendanceQueueReviewReason(Object count, Object reason);

  /// No description provided for @attendanceReviewAndSync.
  ///
  /// In en, this message translates to:
  /// **'Review & sync'**
  String get attendanceReviewAndSync;

  /// No description provided for @attendanceReviewQueue.
  ///
  /// In en, this message translates to:
  /// **'Review queue'**
  String get attendanceReviewQueue;

  /// No description provided for @attendanceGettingPosition.
  ///
  /// In en, this message translates to:
  /// **'Getting your position…'**
  String get attendanceGettingPosition;

  /// No description provided for @attendanceWithinRadius.
  ///
  /// In en, this message translates to:
  /// **'Within allowed radius • {distance}'**
  String attendanceWithinRadius(Object distance);

  /// No description provided for @attendanceOutsideRadius.
  ///
  /// In en, this message translates to:
  /// **'Outside allowed range • {distance} (allowed: {radius}m)'**
  String attendanceOutsideRadius(Object distance, Object radius);

  /// No description provided for @attendanceAccuracy.
  ///
  /// In en, this message translates to:
  /// **'GPS accuracy: ±{accuracy} m'**
  String attendanceAccuracy(Object accuracy);

  /// No description provided for @attendanceAccuracyPercent.
  ///
  /// In en, this message translates to:
  /// **'GPS accuracy: ±{accuracy} m ({percent}% accurate)'**
  String attendanceAccuracyPercent(Object accuracy, Object percent);

  /// No description provided for @attendanceBoundary.
  ///
  /// In en, this message translates to:
  /// **'On the edge'**
  String get attendanceBoundary;

  /// No description provided for @attendanceBoundaryRadius.
  ///
  /// In en, this message translates to:
  /// **'On the edge • {distance} (allowed: {radius}m)'**
  String attendanceBoundaryRadius(Object distance, Object radius);

  /// No description provided for @attendanceRangeBoundary.
  ///
  /// In en, this message translates to:
  /// **'You are on the edge of the allowed range — {distance} m from a {radius} m radius. Move closer to the site and try again.'**
  String attendanceRangeBoundary(Object distance, Object radius);

  /// No description provided for @attendanceRangeOutside.
  ///
  /// In en, this message translates to:
  /// **'You are outside the allowed range for {site} ({distance} m away, allowed {radius} m). Move inside the site and try again.'**
  String attendanceRangeOutside(Object distance, Object radius, Object site);

  /// No description provided for @attendanceSwipeRefresh.
  ///
  /// In en, this message translates to:
  /// **'Pull down to refresh your location'**
  String get attendanceSwipeRefresh;

  /// No description provided for @attendanceLocationSharing.
  ///
  /// In en, this message translates to:
  /// **'Location sharing'**
  String get attendanceLocationSharing;

  /// No description provided for @attendanceLocationSharingNote.
  ///
  /// In en, this message translates to:
  /// **'Current location is shared only when an authorized location request is received.'**
  String get attendanceLocationSharingNote;

  /// No description provided for @attendanceLocationRequested.
  ///
  /// In en, this message translates to:
  /// **'Location requested — sharing…'**
  String get attendanceLocationRequested;

  /// No description provided for @attendanceLastSharedAt.
  ///
  /// In en, this message translates to:
  /// **'Last shared at {time}'**
  String attendanceLastSharedAt(Object time);

  /// No description provided for @attendanceCheckInLine.
  ///
  /// In en, this message translates to:
  /// **'Check in: {checkIn}   Check out: {checkOut}'**
  String attendanceCheckInLine(Object checkIn, Object checkOut);

  /// No description provided for @attendanceSiteIn.
  ///
  /// In en, this message translates to:
  /// **'In: {site}'**
  String attendanceSiteIn(Object site);

  /// No description provided for @attendanceSiteOut.
  ///
  /// In en, this message translates to:
  /// **'Out: {site}'**
  String attendanceSiteOut(Object site);

  /// No description provided for @attendanceVerificationLabel.
  ///
  /// In en, this message translates to:
  /// **'Face verification'**
  String get attendanceVerificationLabel;

  /// No description provided for @attendanceVerificationCheckIn.
  ///
  /// In en, this message translates to:
  /// **'Check-in verification'**
  String get attendanceVerificationCheckIn;

  /// No description provided for @attendanceVerificationCheckOut.
  ///
  /// In en, this message translates to:
  /// **'Check-out verification'**
  String get attendanceVerificationCheckOut;

  /// No description provided for @attendanceVerificationNotAttempted.
  ///
  /// In en, this message translates to:
  /// **'Not attempted'**
  String get attendanceVerificationNotAttempted;

  /// No description provided for @attendanceVerificationFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get attendanceVerificationFailed;

  /// No description provided for @attendanceVerificationVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get attendanceVerificationVerified;

  /// No description provided for @attendanceVerificationUnknownLegacy.
  ///
  /// In en, this message translates to:
  /// **'Not recorded (legacy)'**
  String get attendanceVerificationUnknownLegacy;

  /// No description provided for @attendanceVerificationRetiredNote.
  ///
  /// In en, this message translates to:
  /// **'Face verification is retired. Attendance is validated by the GPS site check only; identity is not verified.'**
  String get attendanceVerificationRetiredNote;

  /// No description provided for @reportsPreviousPeriod.
  ///
  /// In en, this message translates to:
  /// **'Previous period'**
  String get reportsPreviousPeriod;

  /// No description provided for @reportsNoReportYet.
  ///
  /// In en, this message translates to:
  /// **'No report yet.'**
  String get reportsNoReportYet;

  /// No description provided for @reportsNoReportHint.
  ///
  /// In en, this message translates to:
  /// **'Pull to refresh or pick a period.'**
  String get reportsNoReportHint;

  /// No description provided for @reportsExportIncompleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Export possibly incomplete report?'**
  String get reportsExportIncompleteTitle;

  /// No description provided for @reportsExportIncompleteBody.
  ///
  /// In en, this message translates to:
  /// **'This {period} report reached the {limit}-record limit, so it may not contain every record. The exported file will be marked as potentially incomplete.'**
  String reportsExportIncompleteBody(Object limit, Object period);

  /// No description provided for @reportsExportAnyway.
  ///
  /// In en, this message translates to:
  /// **'Export anyway'**
  String get reportsExportAnyway;

  /// No description provided for @reportsPresent.
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get reportsPresent;

  /// No description provided for @reportsLate.
  ///
  /// In en, this message translates to:
  /// **'Late'**
  String get reportsLate;

  /// No description provided for @reportsHours.
  ///
  /// In en, this message translates to:
  /// **'Hours'**
  String get reportsHours;

  /// No description provided for @reportsNoAttendanceInPeriod.
  ///
  /// In en, this message translates to:
  /// **'No attendance in this period.'**
  String get reportsNoAttendanceInPeriod;

  /// No description provided for @reportsNoAttendanceHint.
  ///
  /// In en, this message translates to:
  /// **'Records appear here after check-in.'**
  String get reportsNoAttendanceHint;

  /// No description provided for @reportsDetailsCount.
  ///
  /// In en, this message translates to:
  /// **'Details ({count})'**
  String reportsDetailsCount(Object count);

  /// No description provided for @reportsLimitNotice.
  ///
  /// In en, this message translates to:
  /// **'Reached the {limit}-record limit — this report may be incomplete. Open a shorter period or a narrower scope for full totals.'**
  String reportsLimitNotice(Object limit);

  /// No description provided for @reportsReview.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get reportsReview;

  /// No description provided for @reportsDetailTimes.
  ///
  /// In en, this message translates to:
  /// **'Check in: {checkIn}   Check out: {checkOut}   Worked: {worked}'**
  String reportsDetailTimes(Object checkIn, Object checkOut, Object worked);

  /// No description provided for @reportsDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String reportsDurationMinutes(Object minutes);

  /// No description provided for @reportsDurationHours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String reportsDurationHours(Object hours, Object minutes);

  /// No description provided for @sitesAdd.
  ///
  /// In en, this message translates to:
  /// **'Add site'**
  String get sitesAdd;

  /// No description provided for @sitesAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Only admins can manage attendance sites.'**
  String get sitesAdminOnly;

  /// No description provided for @sitesEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Add the first site to enable GPS check-in.'**
  String get sitesEmptyHint;

  /// No description provided for @sitesRadius.
  ///
  /// In en, this message translates to:
  /// **'Radius {radius} m'**
  String sitesRadius(Object radius);

  /// No description provided for @sitesAccepting.
  ///
  /// In en, this message translates to:
  /// **'Accepting check-ins'**
  String get sitesAccepting;

  /// No description provided for @sitesPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get sitesPaused;

  /// No description provided for @sitesEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit site'**
  String get sitesEdit;

  /// No description provided for @sitesSectionSite.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get sitesSectionSite;

  /// No description provided for @sitesNameHint.
  ///
  /// In en, this message translates to:
  /// **'Site name (e.g. Head office)'**
  String get sitesNameHint;

  /// No description provided for @sitesSectionLocation.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get sitesSectionLocation;

  /// No description provided for @sitesLatHint.
  ///
  /// In en, this message translates to:
  /// **'Latitude (e.g. 30.050700)'**
  String get sitesLatHint;

  /// No description provided for @sitesLngHint.
  ///
  /// In en, this message translates to:
  /// **'Longitude (e.g. 31.248900)'**
  String get sitesLngHint;

  /// No description provided for @sitesMyLocation.
  ///
  /// In en, this message translates to:
  /// **'My location'**
  String get sitesMyLocation;

  /// No description provided for @sitesPickOnMap.
  ///
  /// In en, this message translates to:
  /// **'Pick on map'**
  String get sitesPickOnMap;

  /// No description provided for @sitesGeofenceRadius.
  ///
  /// In en, this message translates to:
  /// **'Geofence radius'**
  String get sitesGeofenceRadius;

  /// No description provided for @sitesRadiusHint.
  ///
  /// In en, this message translates to:
  /// **'Radius in meters (empty = {defaultRadius}m)'**
  String sitesRadiusHint(Object defaultRadius);

  /// No description provided for @sitesServicesOff.
  ///
  /// In en, this message translates to:
  /// **'Location services are switched off. Enable them first.'**
  String get sitesServicesOff;

  /// No description provided for @sitesPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Location permission was denied.'**
  String get sitesPermissionDenied;

  /// No description provided for @sitesPermissionDeniedForever.
  ///
  /// In en, this message translates to:
  /// **'Location permission is permanently denied. Check Settings.'**
  String get sitesPermissionDeniedForever;

  /// No description provided for @sitesLocationError.
  ///
  /// In en, this message translates to:
  /// **'Could not get your location. {error}'**
  String sitesLocationError(Object error);

  /// No description provided for @sitesMapTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop a pin'**
  String get sitesMapTitle;

  /// No description provided for @sitesMapCenter.
  ///
  /// In en, this message translates to:
  /// **'Center on my location'**
  String get sitesMapCenter;

  /// No description provided for @sitesMapPin.
  ///
  /// In en, this message translates to:
  /// **'Pin: {lat}, {lng}'**
  String sitesMapPin(Object lat, Object lng);

  /// No description provided for @sitesMapHint.
  ///
  /// In en, this message translates to:
  /// **'Tap anywhere on the map to move the pin.'**
  String get sitesMapHint;

  /// No description provided for @sitesMapUse.
  ///
  /// In en, this message translates to:
  /// **'Use this location'**
  String get sitesMapUse;

  /// No description provided for @sitesMapPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Location permission denied. Enable it in app settings.'**
  String get sitesMapPermissionDenied;

  /// No description provided for @sitesMapServicesOff.
  ///
  /// In en, this message translates to:
  /// **'Location services are turned off.'**
  String get sitesMapServicesOff;

  /// No description provided for @devicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Managed devices'**
  String get devicesTitle;

  /// No description provided for @devicesAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Only admins can manage devices.'**
  String get devicesAdminOnly;

  /// No description provided for @devicesNoUsers.
  ///
  /// In en, this message translates to:
  /// **'No users found.'**
  String get devicesNoUsers;

  /// No description provided for @devicesBoundDevice.
  ///
  /// In en, this message translates to:
  /// **'Bound device'**
  String get devicesBoundDevice;

  /// No description provided for @devicesNoDevice.
  ///
  /// In en, this message translates to:
  /// **'No device bound'**
  String get devicesNoDevice;

  /// No description provided for @devicesBound.
  ///
  /// In en, this message translates to:
  /// **'Bound'**
  String get devicesBound;

  /// No description provided for @devicesUnbound.
  ///
  /// In en, this message translates to:
  /// **'Unbound'**
  String get devicesUnbound;

  /// No description provided for @devicesBindingUnknown.
  ///
  /// In en, this message translates to:
  /// **'Binding date unknown'**
  String get devicesBindingUnknown;

  /// No description provided for @devicesBoundOn.
  ///
  /// In en, this message translates to:
  /// **'Bound {date}'**
  String devicesBoundOn(Object date);

  /// No description provided for @devicesUnbind.
  ///
  /// In en, this message translates to:
  /// **'Unbind'**
  String get devicesUnbind;

  /// No description provided for @devicesUnbindTitle.
  ///
  /// In en, this message translates to:
  /// **'Unbind device?'**
  String get devicesUnbindTitle;

  /// No description provided for @devicesUnbindMessage.
  ///
  /// In en, this message translates to:
  /// **'{name} will be able to bind a new device on next login. This cannot be undone automatically.'**
  String devicesUnbindMessage(Object name);

  /// No description provided for @usersTitle.
  ///
  /// In en, this message translates to:
  /// **'Team members'**
  String get usersTitle;

  /// No description provided for @usersAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Only admins can manage users.'**
  String get usersAdminOnly;

  /// No description provided for @usersEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No users yet'**
  String get usersEmptyTitle;

  /// No description provided for @usersEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Add the first team member to get started.'**
  String get usersEmptyHint;

  /// No description provided for @usersNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No users match these filters'**
  String get usersNoMatch;

  /// No description provided for @usersNoMatchHint.
  ///
  /// In en, this message translates to:
  /// **'Try clearing the search or filters.'**
  String get usersNoMatchHint;

  /// No description provided for @usersSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, email or employee ID'**
  String get usersSearchHint;

  /// No description provided for @devicesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search name, email, department or device'**
  String get devicesSearchHint;

  /// No description provided for @usersName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get usersName;

  /// No description provided for @usersEmployeeId.
  ///
  /// In en, this message translates to:
  /// **'Employee ID'**
  String get usersEmployeeId;

  /// No description provided for @usersDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get usersDevice;

  /// No description provided for @usersEditTooltip.
  ///
  /// In en, this message translates to:
  /// **'Edit {name}'**
  String usersEditTooltip(Object name);

  /// No description provided for @usersIdValue.
  ///
  /// In en, this message translates to:
  /// **'ID {id}'**
  String usersIdValue(Object id);

  /// No description provided for @usersPersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get usersPersonal;

  /// No description provided for @usersAccess.
  ///
  /// In en, this message translates to:
  /// **'Access'**
  String get usersAccess;

  /// No description provided for @usersEmployeeIdTooShort.
  ///
  /// In en, this message translates to:
  /// **'Employee ID looks too short'**
  String get usersEmployeeIdTooShort;

  /// No description provided for @usersSelfWarning.
  ///
  /// In en, this message translates to:
  /// **'You are editing your own account. Deactivating yourself will lock you out.'**
  String get usersSelfWarning;

  /// No description provided for @usersNoPasswordNote.
  ///
  /// In en, this message translates to:
  /// **'No password here: the user receives an invitation email and chooses their own on first login.'**
  String get usersNoPasswordNote;

  /// No description provided for @usersDeactivateOwnTitle.
  ///
  /// In en, this message translates to:
  /// **'Deactivate your own account?'**
  String get usersDeactivateOwnTitle;

  /// No description provided for @usersDeactivateOwnMessage.
  ///
  /// In en, this message translates to:
  /// **'You will be locked out immediately and another admin will have to reactivate you.'**
  String get usersDeactivateOwnMessage;

  /// No description provided for @usersDeactivate.
  ///
  /// In en, this message translates to:
  /// **'Deactivate'**
  String get usersDeactivate;

  /// No description provided for @trackingTitle.
  ///
  /// In en, this message translates to:
  /// **'Team tracking'**
  String get trackingTitle;

  /// No description provided for @trackingRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh requests'**
  String get trackingRefresh;

  /// No description provided for @trackingAdminOnly.
  ///
  /// In en, this message translates to:
  /// **'Only admins and managers can view tracking.'**
  String get trackingAdminOnly;

  /// No description provided for @trackingNoEmployees.
  ///
  /// In en, this message translates to:
  /// **'No employees found.'**
  String get trackingNoEmployees;

  /// No description provided for @trackingRequestLocation.
  ///
  /// In en, this message translates to:
  /// **'Request location'**
  String get trackingRequestLocation;

  /// No description provided for @trackingExpire.
  ///
  /// In en, this message translates to:
  /// **'Expire'**
  String get trackingExpire;

  /// No description provided for @trackingNoRequestLine.
  ///
  /// In en, this message translates to:
  /// **'No request yet.'**
  String get trackingNoRequestLine;

  /// No description provided for @trackingResponded.
  ///
  /// In en, this message translates to:
  /// **'Responded'**
  String get trackingResponded;

  /// No description provided for @trackingWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for response…'**
  String get trackingWaiting;

  /// No description provided for @trackingExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get trackingExpired;

  /// No description provided for @trackingAnswered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get trackingAnswered;

  /// No description provided for @trackingPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get trackingPending;

  /// No description provided for @trackingNoRequest.
  ///
  /// In en, this message translates to:
  /// **'No request'**
  String get trackingNoRequest;

  /// No description provided for @ticketsDeptTitle.
  ///
  /// In en, this message translates to:
  /// **'{department} Tickets'**
  String ticketsDeptTitle(Object department);

  /// No description provided for @ticketsRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh tickets'**
  String get ticketsRefresh;

  /// No description provided for @ticketsNone.
  ///
  /// In en, this message translates to:
  /// **'No tickets found'**
  String get ticketsNone;

  /// No description provided for @ticketsNoneHint.
  ///
  /// In en, this message translates to:
  /// **'Tickets from the {department} department will appear here.'**
  String ticketsNoneHint(Object department);

  /// No description provided for @ticketsDeptLabel.
  ///
  /// In en, this message translates to:
  /// **'DEPARTMENT'**
  String get ticketsDeptLabel;

  /// No description provided for @ticketsOverview.
  ///
  /// In en, this message translates to:
  /// **'{department} overview'**
  String ticketsOverview(Object department);

  /// No description provided for @ticketsStats.
  ///
  /// In en, this message translates to:
  /// **'{total} total  •  {pending} pending  •  {active} active  •  {resolved} resolved'**
  String ticketsStats(
    Object active,
    Object pending,
    Object resolved,
    Object total,
  );

  /// No description provided for @ticketsReportedBy.
  ///
  /// In en, this message translates to:
  /// **'Reported by {name}'**
  String ticketsReportedBy(Object name);

  /// No description provided for @ticketsAssignedTo.
  ///
  /// In en, this message translates to:
  /// **'Assigned to {name}'**
  String ticketsAssignedTo(Object name);

  /// No description provided for @ticketsStatusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get ticketsStatusPending;

  /// No description provided for @ticketsStatusInProgress.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get ticketsStatusInProgress;

  /// No description provided for @ticketsStatusResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get ticketsStatusResolved;

  /// No description provided for @ticketsStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get ticketsStatusClosed;

  /// No description provided for @overtimeTitle.
  ///
  /// In en, this message translates to:
  /// **'Overtime'**
  String get overtimeTitle;

  /// No description provided for @overtimeSubmit.
  ///
  /// In en, this message translates to:
  /// **'Submit overtime'**
  String get overtimeSubmit;

  /// No description provided for @overtimeDate.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get overtimeDate;

  /// No description provided for @overtimeStart.
  ///
  /// In en, this message translates to:
  /// **'Start time'**
  String get overtimeStart;

  /// No description provided for @overtimeEnd.
  ///
  /// In en, this message translates to:
  /// **'End time'**
  String get overtimeEnd;

  /// No description provided for @overtimeReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get overtimeReason;

  /// No description provided for @overtimeSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Submitting…'**
  String get overtimeSubmitting;

  /// No description provided for @overtimeSubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get overtimeSubmitAction;

  /// No description provided for @overtimeListTitle.
  ///
  /// In en, this message translates to:
  /// **'Overtime sessions'**
  String get overtimeListTitle;

  /// No description provided for @overtimeNowTitle.
  ///
  /// In en, this message translates to:
  /// **'On overtime right now'**
  String get overtimeNowTitle;

  /// No description provided for @overtimeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No overtime sessions yet.'**
  String get overtimeEmpty;

  /// No description provided for @overtimeApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get overtimeApprove;

  /// No description provided for @overtimeReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get overtimeReject;

  /// No description provided for @overtimeApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get overtimeApproved;

  /// No description provided for @overtimeRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get overtimeRejected;

  /// No description provided for @overtimePending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get overtimePending;

  /// No description provided for @overtimeNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get overtimeNote;

  /// No description provided for @overtimeStartAction.
  ///
  /// In en, this message translates to:
  /// **'Start overtime'**
  String get overtimeStartAction;

  /// No description provided for @overtimeEndAction.
  ///
  /// In en, this message translates to:
  /// **'End overtime'**
  String get overtimeEndAction;

  /// No description provided for @overtimeStartedAt.
  ///
  /// In en, this message translates to:
  /// **'Started at'**
  String get overtimeStartedAt;

  /// No description provided for @overtimeSite.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get overtimeSite;

  /// No description provided for @overtimeInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress'**
  String get overtimeInProgress;

  /// No description provided for @leaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get leaveTitle;

  /// No description provided for @leaveSubmit.
  ///
  /// In en, this message translates to:
  /// **'Request leave'**
  String get leaveSubmit;

  /// No description provided for @leaveType.
  ///
  /// In en, this message translates to:
  /// **'Leave type'**
  String get leaveType;

  /// No description provided for @leaveTypeAnnual.
  ///
  /// In en, this message translates to:
  /// **'Annual'**
  String get leaveTypeAnnual;

  /// No description provided for @leaveTypeSick.
  ///
  /// In en, this message translates to:
  /// **'Sick'**
  String get leaveTypeSick;

  /// No description provided for @leaveTypeUnpaid.
  ///
  /// In en, this message translates to:
  /// **'Unpaid'**
  String get leaveTypeUnpaid;

  /// No description provided for @leaveTypeOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get leaveTypeOther;

  /// No description provided for @leaveStart.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get leaveStart;

  /// No description provided for @leaveEnd.
  ///
  /// In en, this message translates to:
  /// **'End date'**
  String get leaveEnd;

  /// No description provided for @leaveReason.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get leaveReason;

  /// No description provided for @leaveSubmitting.
  ///
  /// In en, this message translates to:
  /// **'Submitting…'**
  String get leaveSubmitting;

  /// No description provided for @leaveSubmitAction.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get leaveSubmitAction;

  /// No description provided for @leaveListTitle.
  ///
  /// In en, this message translates to:
  /// **'My leave requests'**
  String get leaveListTitle;

  /// No description provided for @leaveEmpty.
  ///
  /// In en, this message translates to:
  /// **'No leave requests yet.'**
  String get leaveEmpty;

  /// No description provided for @leaveApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get leaveApprove;

  /// No description provided for @leaveReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get leaveReject;

  /// No description provided for @leaveApproved.
  ///
  /// In en, this message translates to:
  /// **'Approved'**
  String get leaveApproved;

  /// No description provided for @leaveRejected.
  ///
  /// In en, this message translates to:
  /// **'Rejected'**
  String get leaveRejected;

  /// No description provided for @leavePending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get leavePending;

  /// No description provided for @leaveNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get leaveNote;

  /// No description provided for @zoneEditorTitle.
  ///
  /// In en, this message translates to:
  /// **'Draw geofence zone'**
  String get zoneEditorTitle;

  /// No description provided for @zoneEditorSave.
  ///
  /// In en, this message translates to:
  /// **'Save zone'**
  String get zoneEditorSave;

  /// No description provided for @zoneEditorNeedThreePoints.
  ///
  /// In en, this message translates to:
  /// **'Add at least 3 points to form a zone'**
  String get zoneEditorNeedThreePoints;

  /// No description provided for @zoneEditorVertexCount.
  ///
  /// In en, this message translates to:
  /// **'{count} vertices'**
  String zoneEditorVertexCount(Object count);

  /// No description provided for @zoneEditorArea.
  ///
  /// In en, this message translates to:
  /// **'{area} m²'**
  String zoneEditorArea(Object area);

  /// No description provided for @zoneEditorUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get zoneEditorUndo;

  /// No description provided for @zoneEditorClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get zoneEditorClear;

  /// No description provided for @zoneEditorDeleteVertex.
  ///
  /// In en, this message translates to:
  /// **'Delete point'**
  String get zoneEditorDeleteVertex;

  /// No description provided for @sitesZoneType.
  ///
  /// In en, this message translates to:
  /// **'Zone type'**
  String get sitesZoneType;

  /// No description provided for @sitesZoneCircle.
  ///
  /// In en, this message translates to:
  /// **'Circle (radius)'**
  String get sitesZoneCircle;

  /// No description provided for @sitesZonePolygon.
  ///
  /// In en, this message translates to:
  /// **'Polygon (drawn)'**
  String get sitesZonePolygon;

  /// No description provided for @sitesDrawZone.
  ///
  /// In en, this message translates to:
  /// **'Draw zone on map'**
  String get sitesDrawZone;

  /// No description provided for @sitesZoneVertices.
  ///
  /// In en, this message translates to:
  /// **'{count} vertices drawn'**
  String sitesZoneVertices(Object count);

  /// No description provided for @sitesZone.
  ///
  /// In en, this message translates to:
  /// **'Zone'**
  String get sitesZone;

  /// No description provided for @sitesZoneOnMap.
  ///
  /// In en, this message translates to:
  /// **'Site zone on map'**
  String get sitesZoneOnMap;

  /// No description provided for @updateRequiredTitle.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get updateRequiredTitle;

  /// No description provided for @updateRequiredBody.
  ///
  /// In en, this message translates to:
  /// **'This version of the app is no longer supported. Install the latest version to keep recording attendance.'**
  String get updateRequiredBody;

  /// No description provided for @updateNow.
  ///
  /// In en, this message translates to:
  /// **'Update now'**
  String get updateNow;

  /// No description provided for @updateCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get updateCheckAgain;

  /// No description provided for @updatePatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Update ready'**
  String get updatePatchTitle;

  /// No description provided for @updatePatchDownloadingBody.
  ///
  /// In en, this message translates to:
  /// **'Downloading a required update. This only takes a moment.'**
  String get updatePatchDownloadingBody;

  /// No description provided for @updatePatchReadyBody.
  ///
  /// In en, this message translates to:
  /// **'The update is downloaded. Close the app completely, then open it again to continue.'**
  String get updatePatchReadyBody;

  /// No description provided for @updatePatchFailedBody.
  ///
  /// In en, this message translates to:
  /// **'The update could not be downloaded. Check your internet connection and try again.'**
  String get updatePatchFailedBody;

  /// No description provided for @updatePatchReopen.
  ///
  /// In en, this message translates to:
  /// **'Close and reopen the app'**
  String get updatePatchReopen;

  /// No description provided for @updateOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open the update link. Try again, or ask your administrator for the latest build.'**
  String get updateOpenFailed;

  /// No description provided for @updateCurrentVersion.
  ///
  /// In en, this message translates to:
  /// **'Current version: {version}'**
  String updateCurrentVersion(String version);

  /// No description provided for @updateRequiredVersion.
  ///
  /// In en, this message translates to:
  /// **'Required version: {version}'**
  String updateRequiredVersion(String version);

  /// No description provided for @faceTitle.
  ///
  /// In en, this message translates to:
  /// **'Face check'**
  String get faceTitle;

  /// No description provided for @faceConsentBody.
  ///
  /// In en, this message translates to:
  /// **'Your company checks your face when you check in and out. We save a face print once: numbers only, never a photo. Only you and your company\'s admins can see it, and an admin can delete it.'**
  String get faceConsentBody;

  /// No description provided for @faceConsentAgree.
  ///
  /// In en, this message translates to:
  /// **'I agree'**
  String get faceConsentAgree;

  /// No description provided for @faceCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get faceCancel;

  /// No description provided for @faceLookAtCamera.
  ///
  /// In en, this message translates to:
  /// **'Look at the camera'**
  String get faceLookAtCamera;

  /// No description provided for @faceBlink.
  ///
  /// In en, this message translates to:
  /// **'Blink once'**
  String get faceBlink;

  /// No description provided for @faceTurnLeft.
  ///
  /// In en, this message translates to:
  /// **'Turn your head to your left, then back'**
  String get faceTurnLeft;

  /// No description provided for @faceTurnRight.
  ///
  /// In en, this message translates to:
  /// **'Turn your head to your right, then back'**
  String get faceTurnRight;

  /// No description provided for @faceHoldStill.
  ///
  /// In en, this message translates to:
  /// **'Hold still…'**
  String get faceHoldStill;

  /// No description provided for @faceRetry.
  ///
  /// In en, this message translates to:
  /// **'That did not match. Try again ({attempt} of {total})'**
  String faceRetry(int attempt, int total);

  /// No description provided for @faceEnrolled.
  ///
  /// In en, this message translates to:
  /// **'Your face is saved'**
  String get faceEnrolled;

  /// No description provided for @faceBlocked.
  ///
  /// In en, this message translates to:
  /// **'Face check failed, so the attendance was not recorded.'**
  String get faceBlocked;

  /// No description provided for @faceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No saved face print on this device, so this attendance is recorded without a face check.'**
  String get faceUnavailable;

  /// No description provided for @faceEnrollFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not capture your face. Try again in better light.'**
  String get faceEnrollFailed;

  /// No description provided for @faceCameraError.
  ///
  /// In en, this message translates to:
  /// **'The camera could not start.'**
  String get faceCameraError;

  /// No description provided for @faceSamples.
  ///
  /// In en, this message translates to:
  /// **'Capturing {done} of {total}'**
  String faceSamples(int done, int total);

  /// No description provided for @faceLookStraight.
  ///
  /// In en, this message translates to:
  /// **'Look straight at the camera'**
  String get faceLookStraight;

  /// No description provided for @facePoseLeft.
  ///
  /// In en, this message translates to:
  /// **'Slowly turn your head to your left'**
  String get facePoseLeft;

  /// No description provided for @facePoseRight.
  ///
  /// In en, this message translates to:
  /// **'Slowly turn your head to your right'**
  String get facePoseRight;

  /// No description provided for @facePoseUp.
  ///
  /// In en, this message translates to:
  /// **'Tilt your head up a little'**
  String get facePoseUp;

  /// No description provided for @facePoseDown.
  ///
  /// In en, this message translates to:
  /// **'Tilt your head down a little'**
  String get facePoseDown;

  /// No description provided for @faceHintNoFace.
  ///
  /// In en, this message translates to:
  /// **'Put your face inside the circle'**
  String get faceHintNoFace;

  /// No description provided for @faceHintManyFaces.
  ///
  /// In en, this message translates to:
  /// **'Only one person in front of the camera'**
  String get faceHintManyFaces;

  /// No description provided for @faceHintTooFar.
  ///
  /// In en, this message translates to:
  /// **'Come a little closer'**
  String get faceHintTooFar;

  /// No description provided for @faceHintTooClose.
  ///
  /// In en, this message translates to:
  /// **'Move back a little'**
  String get faceHintTooClose;

  /// No description provided for @faceHintOffCenter.
  ///
  /// In en, this message translates to:
  /// **'Center your face in the circle'**
  String get faceHintOffCenter;

  /// No description provided for @faceHintEyesClosed.
  ///
  /// In en, this message translates to:
  /// **'Keep your eyes open'**
  String get faceHintEyesClosed;

  /// No description provided for @faceMovement.
  ///
  /// In en, this message translates to:
  /// **'Movement {n} of {total}'**
  String faceMovement(int n, int total);

  /// No description provided for @faceSpoof.
  ///
  /// In en, this message translates to:
  /// **'This looks like a photo or a screen. Use your real face.'**
  String get faceSpoof;

  /// No description provided for @faceEnrollTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up face check'**
  String get faceEnrollTitle;

  /// No description provided for @faceEnrollTips.
  ///
  /// In en, this message translates to:
  /// **'Stand in good light, take off sunglasses or a mask, and hold the phone in front of your face.\n\n1. Look straight at the camera and hold still until the ring starts filling.\n2. Turn your head a little to either side, as if looking at your shoulder, and hold for two seconds.\n3. Turn to the other side and hold for two seconds.\n\nThe screen tells you to turn more or to hold. It all takes under a minute.'**
  String get faceEnrollTips;

  /// No description provided for @faceDemoStraight.
  ///
  /// In en, this message translates to:
  /// **'1. Look straight at the camera'**
  String get faceDemoStraight;

  /// No description provided for @faceDemoSide.
  ///
  /// In en, this message translates to:
  /// **'2. Turn your head a little to one side and hold'**
  String get faceDemoSide;

  /// No description provided for @faceDemoOther.
  ///
  /// In en, this message translates to:
  /// **'3. Then to the other side and hold'**
  String get faceDemoOther;

  /// No description provided for @faceTurnAnySide.
  ///
  /// In en, this message translates to:
  /// **'Turn your head a little to either side, as if looking at your shoulder, and hold'**
  String get faceTurnAnySide;

  /// No description provided for @faceTurnOtherSide.
  ///
  /// In en, this message translates to:
  /// **'Good! Now turn to the other side and hold'**
  String get faceTurnOtherSide;

  /// No description provided for @faceAdviceTurnMore.
  ///
  /// In en, this message translates to:
  /// **'Turn a bit more…'**
  String get faceAdviceTurnMore;

  /// No description provided for @faceAdviceTurnLess.
  ///
  /// In en, this message translates to:
  /// **'Too far, come back a little'**
  String get faceAdviceTurnLess;

  /// No description provided for @faceAdviceOtherWay.
  ///
  /// In en, this message translates to:
  /// **'No, the other side'**
  String get faceAdviceOtherWay;

  /// No description provided for @faceAdviceHold.
  ///
  /// In en, this message translates to:
  /// **'That\'s it, hold still…'**
  String get faceAdviceHold;

  /// No description provided for @faceVerified.
  ///
  /// In en, this message translates to:
  /// **'Face verified'**
  String get faceVerified;

  /// No description provided for @faceUnavailableBlocked.
  ///
  /// In en, this message translates to:
  /// **'No saved face on this device and you are offline. Connect to the internet and try again.'**
  String get faceUnavailableBlocked;

  /// No description provided for @faceSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Face check settings'**
  String get faceSettingsTitle;

  /// No description provided for @faceSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Face check on check-in and check-out'**
  String get faceSettingsSubtitle;

  /// No description provided for @faceRequiredLabel.
  ///
  /// In en, this message translates to:
  /// **'Require face check on every punch'**
  String get faceRequiredLabel;

  /// No description provided for @faceThresholdLabel.
  ///
  /// In en, this message translates to:
  /// **'Match strictness'**
  String get faceThresholdLabel;

  /// No description provided for @faceThresholdHelp.
  ///
  /// In en, this message translates to:
  /// **'Higher is stricter: look-alikes do not pass, but people may need to retry more.'**
  String get faceThresholdHelp;

  /// No description provided for @faceFailModeLabel.
  ///
  /// In en, this message translates to:
  /// **'After 3 failed tries'**
  String get faceFailModeLabel;

  /// No description provided for @faceFailReview.
  ///
  /// In en, this message translates to:
  /// **'Record the punch for admin review'**
  String get faceFailReview;

  /// No description provided for @faceFailBlock.
  ///
  /// In en, this message translates to:
  /// **'Refuse the punch'**
  String get faceFailBlock;

  /// No description provided for @faceSettingsSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get faceSettingsSave;

  /// No description provided for @faceSettingsSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get faceSettingsSaved;

  /// No description provided for @myFaceTitle.
  ///
  /// In en, this message translates to:
  /// **'My face'**
  String get myFaceTitle;

  /// No description provided for @myFaceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Register or test your face'**
  String get myFaceSubtitle;

  /// No description provided for @myFaceNotEnrolled.
  ///
  /// In en, this message translates to:
  /// **'Your face is not registered yet.'**
  String get myFaceNotEnrolled;

  /// No description provided for @myFaceEnrolled.
  ///
  /// In en, this message translates to:
  /// **'Your face is registered.'**
  String get myFaceEnrolled;

  /// No description provided for @myFaceEnrollAction.
  ///
  /// In en, this message translates to:
  /// **'Register my face'**
  String get myFaceEnrollAction;

  /// No description provided for @myFaceVerifyAction.
  ///
  /// In en, this message translates to:
  /// **'Test face check'**
  String get myFaceVerifyAction;

  /// No description provided for @myFaceDeleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete and register again'**
  String get myFaceDeleteAction;

  /// No description provided for @myFaceDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get myFaceDeleteConfirm;

  /// No description provided for @myFaceDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Your saved face will be deleted. You can register again right away.'**
  String get myFaceDeleteBody;

  /// No description provided for @myFaceAskAdmin.
  ///
  /// In en, this message translates to:
  /// **'To register again, ask your admin to delete your saved face.'**
  String get myFaceAskAdmin;

  /// No description provided for @myFaceMatch.
  ///
  /// In en, this message translates to:
  /// **'Match (score {score})'**
  String myFaceMatch(String score);

  /// No description provided for @myFaceNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No match (score {score})'**
  String myFaceNoMatch(String score);

  /// No description provided for @faceStarting.
  ///
  /// In en, this message translates to:
  /// **'Getting the camera ready and loading the face model (the first time can take a minute)…'**
  String get faceStarting;

  /// No description provided for @faceStartRetry.
  ///
  /// In en, this message translates to:
  /// **'Try the camera again'**
  String get faceStartRetry;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
