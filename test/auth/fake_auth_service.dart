import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/features/auth/service/device_identity.dart';

/// In-memory auth backend for binding tests. Overrides every network
/// method (production constructor keeps lazy defaults for this seam).
class FakeAuthService extends AuthService {
  FakeAuthService({
    List<UserModel>? users,
    DeviceIdentityProvider? deviceIdentity,
    this.failWith,
  }) : _users = List.of(users ?? []),
       _fakeIdentity = deviceIdentity ?? const DeviceIdentityProvider(),
       super();

  final List<UserModel> _users;
  final DeviceIdentityProvider _fakeIdentity;
  final Exception? failWith;

  List<UserModel> get current => List.unmodifiable(_users);

  /// Invitation emails "sent" by [sendProvisionInvite] (test seam).
  final List<String> invitesSent = [];

  /// Live-update bus: every mutation re-emits, mirroring Firestore
  /// streams (a one-shot Stream.value would leave views permanently
  /// stale after in-test mutations).
  final StreamController<List<UserModel>> _updates =
      StreamController<List<UserModel>>.broadcast();

  void _emit() {
    if (!_updates.isClosed) _updates.add(current);
  }

  @override
  Stream<List<UserModel>> watchAllUsers() {
    if (failWith != null) return Stream.error(failWith!);
    return Stream.multi((controller) {
      controller.add(current);
      final sub = _updates.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = () => sub.cancel();
    });
  }

  @override
  Future<void> unbindDevice({required String uid}) async {
    if (failWith != null) throw failWith!;
    final index = _users.indexWhere((u) => u.uid == uid);
    if (index == -1) throw AppException(message: 'User not found');
    final user = _users[index];
    _users[index] = UserModel(
      uid: user.uid,
      name: user.name,
      email: user.email,
      phoneNumber: user.phoneNumber,
      title: user.title,
      department: user.department,
      role: user.role,
      createdAt: user.createdAt,
      isOnline: user.isOnline,
      lastSeenAt: user.lastSeenAt,
      boundDeviceId: null,
      boundDeviceLabel: null,
      boundDeviceAt: null,
    );
    _emit();
  }

  /// Mirrors production [AuthService.verifyOrBindDevice] semantics
  /// (decision + no silent overwrite) without Firestore transactions.
  /// Transactional atomicity itself is covered on-device (see report).
  @override
  Future<UserModel> verifyOrBindDevice({required UserModel user}) async {
    if (failWith != null) throw failWith!;
    final identity = await _fakeIdentity.current();
    final index = _users.indexWhere((u) => u.uid == user.uid);
    final stored = index == -1 ? user : _users[index];
    switch (resolveBinding(
      boundDeviceId: stored.boundDeviceId,
      currentDeviceId: identity.id,
    )) {
      case BindingVerdict.bindFirst:
        final bound = UserModel(
          uid: stored.uid,
          name: stored.name,
          email: stored.email,
          phoneNumber: stored.phoneNumber,
          title: stored.title,
          department: stored.department,
          role: stored.role,
          createdAt: stored.createdAt,
          isOnline: stored.isOnline,
          lastSeenAt: stored.lastSeenAt,
          boundDeviceId: identity.id,
          boundDeviceLabel: identity.label,
          boundDeviceAt: Timestamp.now(),
        );
        if (index == -1) {
          _users.add(bound);
        } else {
          _users[index] = bound;
        }
        _emit();
        return bound;
      case BindingVerdict.allow:
        return stored;
      case BindingVerdict.deny:
        throw AppException(
          message:
              'This account is linked to another device. '
              'Please contact your administrator to reset it.',
        );
    }
  }

  /// In-memory mirror of [AuthService.provisionManagedUser]: same
  /// validation, duplicate rejection and unbound/active defaults, no
  /// Firebase. Uids are deterministic per insertion order.
  @override
  Future<UserModel> provisionManagedUser({
    required String name,
    required String email,
    required String phoneNumber,
    String? employeeId,
    required String title,
    required String department,
    required String role,
    List<String> assignedSiteIds = const [],
  }) async {
    if (failWith != null) throw failWith!;
    final cleanEmail = email.trim().toLowerCase();
    if (!RegExp(r'\S+@\S+\.\S+').hasMatch(cleanEmail)) {
      throw AppException(message: 'Enter a valid email');
    }
    if (_users.any((u) => u.email == cleanEmail)) {
      throw AppException(
        message: 'This email is already registered. Try logging in instead.',
      );
    }
    final eid = (employeeId ?? '').trim();
    final cleanEid = eid.isEmpty ? null : eid;
    if (cleanEid != null && _users.any((u) => u.employeeId == cleanEid)) {
      throw AppException(message: 'Employee ID is already in use.');
    }
    final created = UserModel(
      uid: 'provisioned-${_users.length + 1}',
      name: name.trim(),
      email: cleanEmail,
      phoneNumber: phoneNumber.trim(),
      title: title,
      department: department,
      role: role,
      status: UserModel.statusActive,
      employeeId: cleanEid,
      assignedSiteIds: assignedSiteIds,
      createdAt: Timestamp.now(),
    );
    _users.add(created);
    invitesSent.add(cleanEmail);
    _emit();
    return created;
  }

  /// In-memory mirror of [AuthService.updateManagedUser].
  @override
  Future<void> updateManagedUser({
    required String uid,
    String? name,
    String? phoneNumber,
    String? title,
    String? department,
    String? role,
    String? status,
    String? employeeId,
    bool clearEmployeeId = false,
    List<String>? assignedSiteIds,
  }) async {
    if (failWith != null) throw failWith!;
    final index = _users.indexWhere((u) => u.uid == uid);
    if (index == -1) throw AppException(message: 'User not found');
    if (name == null &&
        phoneNumber == null &&
        title == null &&
        department == null &&
        role == null &&
        status == null &&
        employeeId == null &&
        !clearEmployeeId &&
        assignedSiteIds == null) {
      throw AppException(message: 'Nothing to update.');
    }
    final eid = clearEmployeeId
        ? null
        : ((employeeId ?? '').trim().isEmpty ? null : employeeId!.trim());
    if (eid != null && _users.any((u) => u.uid != uid && u.employeeId == eid)) {
      throw AppException(message: 'Employee ID is already in use.');
    }
    final current = _users[index];
    _users[index] = UserModel(
      uid: current.uid,
      name: name ?? current.name,
      email: current.email,
      phoneNumber: phoneNumber ?? current.phoneNumber,
      title: title ?? current.title,
      department: department ?? current.department,
      role: role ?? current.role,
      status: status ?? current.status,
      employeeId: clearEmployeeId ? null : (eid ?? current.employeeId),
      assignedSiteIds: assignedSiteIds ?? current.assignedSiteIds,
      createdAt: current.createdAt,
      isOnline: current.isOnline,
      lastSeenAt: current.lastSeenAt,
      boundDeviceId: current.boundDeviceId,
      boundDeviceLabel: current.boundDeviceLabel,
      boundDeviceAt: current.boundDeviceAt,
    );
    _emit();
  }

  @override
  Future<bool> isEmployeeIdTaken(String employeeId) async {
    return _users.any((u) => u.employeeId == employeeId);
  }
}

UserModel testAuthUser({
  String uid = 'emp-1',
  String role = 'employee',
  String? boundDeviceId,
  String? boundDeviceLabel,
  String status = UserModel.statusActive,
  String? employeeId,
}) => UserModel(
  uid: uid,
  name: 'User $uid',
  email: '$uid@mycompany.com',
  phoneNumber: '01000000001',
  title: 'Junior',
  department: 'Sales',
  role: role,
  status: status,
  employeeId: employeeId,
  createdAt: Timestamp.now(),
  boundDeviceId: boundDeviceId,
  boundDeviceLabel: boundDeviceLabel,
  boundDeviceAt: boundDeviceId == null ? null : Timestamp.now(),
);
