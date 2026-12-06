/// Application constants
class AppConstants {
  // Firestore collections
  static const String usersCollection = 'users';
  static const String companiesCollection = 'companies';
  static const String postsCollection = 'posts';
  static const String tasksCollection = 'tasks';
  static const String commentsSubcollection = 'comments';
  static const String attendanceCollection = 'attendance';
  static const String faceProfilesCollection = 'faceProfiles';
  static const String ticketsCollection = 'tickets';
  static const String sitesCollection = 'attendance_sites';
  static const String locationRequestsCollection = 'location_requests';
  static const String mockAlertsCollection = 'mockLocationAlerts';

  /// Mandatory-update policy document. Read-only from the app; any
  /// signed-in user may read it, only admins may write it (firestore.rules
  /// `/system` block). Written by an operator (console/CLI), never by the app.
  ///
  /// The rules enforce the floor on employee attendance writes using ONLY
  /// `minimumBuild` (number) and `forceUpdate` (bool) — see `clientBuildOk`.
  /// Use those exact keys; the client-side parser's other spellings are not
  /// seen by the rules.
  static const String systemCollection = 'system';
  static const String appVersionDocId = 'app_version';

  // Mandatory-update configuration.
  //
  // These mirror pubspec `version: 1.0.6+7`. They are only a FALLBACK: the
  // authoritative values come from `PackageInfo.fromPlatform()`, which reads
  // the real APK manifest. Keeping them here means a platform plugin failure
  // degrades to "unknown-ish but plausible" instead of crashing the gate.
  static const String appVersion = '1.0.6';
  /// Also the fallback build stamped on writes by `ClientBuild` when
  /// `PackageInfo` fails. Bump it together with pubspec's `+N`.
  static const int appBuildNumber = 7;

  /// Stable landing page for Firebase App Distribution testers.
  ///
  /// There is no per-app store URL because builds are distributed through
  /// App Distribution (Gmail invite). The server sends the per-release invite
  /// link in the rejection payload; this is the fallback when it is absent,
  /// stale or malformed. Always opened in the external browser — Google
  /// blocks its sign-in flow inside embedded WebViews.
  static const String updatePortalUrl =
      'https://appdistribution.firebase.google.com/';

  // Azure Face API Configuration
  // 🧪 TESTING MODE: Keep these as dummy values to test without Azure credentials
  // 🚀 PRODUCTION: Replace with your actual Azure credentials
  // Get credentials from: AZURE_FREE_TIER_GUIDE.md
  static const String azureFaceApiKey =
      'testing-key'; // Your Azure key here (or keep as dummy for testing)
  static const String azureFaceApiEndpoint =
      'https://westeurope.cognitive.microsoft.com/'; // Your endpoint here (or keep as dummy for testing)
  static const String azureFaceApiVersion = '2023-02-01-preview';

  // Attendance Configuration
  static const double officeRadiusMeters = 100.0; // 100m radius for check-in
  static const double officeLatitude = 30.0507; // Office location
  static const double officeLongitude = 31.2489; // Office location

  // Password validation
  static const int minPasswordLength = 8;

  // Pagination
  static const int defaultPageLimit = 50;
  static const int commentsLimit = 100;
  static const int taskLimit = 100;
  static const int usersSearchLimit = 20;
  static const int attendanceHistoryLimit = 30;
}

/// User roles
class UserRole {
  /// Above all companies. Created from the Firebase console only; never
  /// assignable from the app, so it is not part of [all].
  static const String owner = 'owner';
  static const String admin = 'admin';
  static const String ceo = 'ceo';
  static const String hr = 'hr';
  static const String manager = 'manager';
  static const String employee = 'employee';

  static List<String> get all => [admin, ceo, hr, manager, employee];

  /// CEO carries the same authority as admin (approved 2026-11-05):
  /// full platform capabilities (devices, users, sites, reports, chat),
  /// just a distinct label for the leadership hierarchy.
  static List<String> get adminEquivalent => [admin, ceo];
  static List<String> get canAssignTasks => [admin, ceo, manager];

  /// Firestore rules allowlist — keep in lockstep with
  /// firestore.rules validUserCreate/adminUserUpdateOk role checks.
  static List<String> get ruleAllowlist => [admin, ceo, manager, employee, hr];
}

/// Task status
class TaskStatus {
  static const String pending = 'pending';
  static const String inProgress = 'in_progress';
  static const String done = 'done';

  static List<String> get all => [pending, inProgress, done];
}

/// Common validation patterns
class ValidationPatterns {
  static final emailRegex = RegExp(r'\S+@\S+\.\S+');
  static final uppercaseRegex = RegExp(r'(?=.*[A-Z])');
  static final lowercaseRegex = RegExp(r'(?=.*[a-z])');
  static final digitRegex = RegExp(r'(?=.*\d)');
}

/// Default list of departments (single source of truth).
/// Existing values (HR/IT/Sales/Marketing) are kept first so stored
/// profiles, filters and rules language stay stable; new operational
/// departments follow. All user-facing and rule-adjacent code reads
/// this list — never a duplicated literal elsewhere.
class Departments {
  static const List<String> all = [
    'HR',
    'IT',
    'Sales',
    'Marketing',
    'Purchasing',
    'Accounting',
    'Document Control',
  ];
}

/// Controlled department -> job-titles mapping (single source of truth).
///
/// Titles are department-scoped on purpose: one giant cross-department
/// list lets invalid combinations through. Legacy free-form titles
/// stored on old profiles (e.g. 'Senior', 'COO') keep loading because
/// the model stores plain strings; the user form additionally offers
/// the stored value when it is missing from the mapped list.
class DepartmentTitles {
  static const Map<String, List<String>> _byDepartment = {
    'HR': [
      'HR Manager',
      'HR Specialist',
      'Personnel Specialist',
      'Recruitment Specialist',
      'HR Coordinator',
    ],
    'IT': [
      'IT Manager',
      'IT Specialist',
      'System Administrator',
      'Network Administrator',
      'IT Support',
    ],
    'Sales': [
      'Sales Manager',
      'Sales Supervisor',
      'Sales Representative',
      'Sales Coordinator',
    ],
    'Marketing': [
      'Marketing Manager',
      'Marketing Specialist',
      'Marketing Coordinator',
      'Social Media Specialist',
    ],
    'Purchasing': [
      'Purchasing Manager',
      'Procurement Specialist',
      'Purchasing Officer',
      'Procurement Coordinator',
      'Buyer',
    ],
    'Accounting': [
      'Finance Manager',
      'Chief Accountant',
      'Accountant',
      'Accounts Payable Accountant',
      'Accounts Receivable Accountant',
      'Financial Accountant',
    ],
    'Document Control': [
      'Document Control Manager',
      'Document Controller',
      'Senior Document Controller',
      'Document Control Coordinator',
    ],
  };

  /// Titles selectable for [department]. Unknown departments yield an
  /// empty list (caller falls back explicitly, never silently).
  static List<String> forDepartment(String department) =>
      List.unmodifiable(_byDepartment[department] ?? const <String>[]);

  /// Every known title, for validation and search indexing.
  static List<String> get all =>
      _byDepartment.values.expand((titles) => titles).toList();
}
