import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/config/constants.dart';

class UserModel {
  final String uid;
  final String name;
  final String email;
  final String phoneNumber;
  final String title;
  final String department;
  final String role;

  /// Account lifecycle gate enforced at login: only 'active' may sign in.
  /// Missing on old documents reads as 'active' (backward compatible).
  final String status;

  /// Company employee identifier. Optional, admin-managed, never used as
  /// a document key; uniqueness is best-effort (bounded pre-check, race
  /// documented in AuthService.provisionManagedUser).
  final String? employeeId;

  /// Companies this account belongs to (`companies/{id}`), with the same
  /// role in each. Empty only for the owner, who works above all
  /// companies. Legacy single-company documents (`companyId`) read as a
  /// one-item list.
  final List<String> companyIds;

  final Timestamp createdAt;
  final bool isOnline;
  final Timestamp? lastSeenAt;
  // Phase 3 device binding. Null = never bound (old users included).
  final String? boundDeviceId;
  final String? boundDeviceLabel;
  final Timestamp? boundDeviceAt;

  /// Sites this user is allowed to check in/out at. Empty list means
  /// "no restriction" (backward compatible: nearest site is used, as
  /// before). Non-empty means the user may only attend at one of these
  /// sites; the nearest-site resolver filters to this set.
  final List<String> assignedSiteIds;

  static const String statusActive = 'active';
  static const String statusInactive = 'inactive';

  UserModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.phoneNumber,
    required this.title,
    required this.department,
    required this.role,
    this.status = statusActive,
    this.employeeId,
    this.companyIds = const [],
    required this.createdAt,
    this.isOnline = false,
    this.lastSeenAt,
    this.boundDeviceId,
    this.boundDeviceLabel,
    this.boundDeviceAt,
    this.assignedSiteIds = const [],
  });

  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return UserModel.fromMap(doc.id, data);
  }

  /// Pure map decoder (unit-testable without Firestore).
  /// Missing keys read as safe defaults so old documents — written before
  /// status/employeeId/binding existed — keep working with no migration.
  factory UserModel.fromMap(String id, Map<String, dynamic> data) {
    return UserModel(
      uid: id,
      name: data['name'] ?? '',
      email: data['email'] ?? '',
      role: data['role'] ?? 'employee',
      department: data['department'] ?? '',
      title: data['title'] ?? '',
      phoneNumber: data['phoneNumber'] ?? '',
      status: data['status'] ?? statusActive,
      employeeId: data['employeeId'] as String?,
      companyIds: _companyIdsOf(data),
      createdAt: data['createdAt'] is Timestamp
          ? data['createdAt']
          : Timestamp.now(),
      isOnline: data['isOnline'] ?? false,
      lastSeenAt: data['lastSeenAt'] as Timestamp?,
      // Old documents predate binding: missing keys read as null (no crash,
      // no migration). Null means "eligible for first-device binding".
      boundDeviceId: data['boundDeviceId'] as String?,
      boundDeviceLabel: data['boundDeviceLabel'] as String?,
      boundDeviceAt: data['boundDeviceAt'] as Timestamp?,
      assignedSiteIds:
          (data['assignedSiteIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toFirestore() {
    final map = <String, dynamic>{
      'name': name,
      'email': email,
      'phoneNumber': phoneNumber,
      'title': title,
      'department': department,
      'role': role,
      'status': status,
      'createdAt': createdAt,
      'isOnline': isOnline,
      'lastSeenAt': lastSeenAt,
    };
    // Optional: omitted while null so the create-rule key allowlist and
    // old readers both stay exact.
    if (employeeId != null) map['employeeId'] = employeeId;
    if (companyIds.isNotEmpty) map['companyIds'] = companyIds;
    // Binding keys are omitted while null on purpose: the create rule
    // forbids their presence, so provisioning must not send them at all.
    if (boundDeviceId != null) map['boundDeviceId'] = boundDeviceId;
    if (boundDeviceLabel != null) map['boundDeviceLabel'] = boundDeviceLabel;
    if (boundDeviceAt != null) map['boundDeviceAt'] = boundDeviceAt;
    if (assignedSiteIds.isNotEmpty) map['assignedSiteIds'] = assignedSiteIds;
    return map;
  }

  bool get isOwner => role == 'owner';

  /// Works in more than one company (picks one at sign-in, can switch).
  bool get hasManyCompanies => companyIds.length > 1;

  /// May open the company picker / "switch company".
  bool get canSwitchCompany => isOwner || hasManyCompanies;

  static List<String> _companyIdsOf(Map<String, dynamic> data) {
    final list = data['companyIds'];
    if (list is List) {
      return [
        for (final id in list)
          if (id is String && id.isNotEmpty) id,
      ];
    }
    final legacy = data['companyId'];
    return legacy is String && legacy.isNotEmpty ? [legacy] : const [];
  }

  /// Platform administrator. The CEO role carries the same authority
  /// (approved 2026-11-05): full capabilities, distinct label. Inside a
  /// company the owner has full admin rights too.
  bool get isAdmin => role == 'admin' || role == UserRole.ceo || isOwner;
  bool get isHr => role == 'hr';
  bool get isManager => role == 'manager';
  bool get isITTeam => department.toLowerCase() == 'it';
  bool get canAssignTasks => isAdmin || isManager;

  UserModel copyWith({
    String? name,
    String? email,
    String? phoneNumber,
    String? title,
    String? department,
    String? role,
    String? status,
    String? employeeId,
    bool clearEmployeeId = false,
    bool? isOnline,
    Timestamp? lastSeenAt,
    String? boundDeviceId,
    String? boundDeviceLabel,
    Timestamp? boundDeviceAt,
    List<String>? assignedSiteIds,
  }) {
    return UserModel(
      uid: uid,
      name: name ?? this.name,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      title: title ?? this.title,
      department: department ?? this.department,
      role: role ?? this.role,
      status: status ?? this.status,
      employeeId: clearEmployeeId ? null : (employeeId ?? this.employeeId),
      companyIds: companyIds,
      createdAt: createdAt,
      isOnline: isOnline ?? this.isOnline,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      boundDeviceId: boundDeviceId ?? this.boundDeviceId,
      boundDeviceLabel: boundDeviceLabel ?? this.boundDeviceLabel,
      boundDeviceAt: boundDeviceAt ?? this.boundDeviceAt,
      assignedSiteIds: assignedSiteIds ?? this.assignedSiteIds,
    );
  }

  /// Whether any device is currently bound to this account.
  bool get hasBoundDevice => boundDeviceId != null;

  /// Login gate: only active accounts may sign in.
  bool get isActive => status == statusActive;

  @override
  String toString() =>
      'UserModel(uid: $uid, name: $name, email: $email, role: $role)';
}
