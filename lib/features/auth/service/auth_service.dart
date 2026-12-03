import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/firebase/firebase_emulator_config.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/core/utils/validators.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/firebase_options.dart';

/// Authentication service handling Firebase Auth operations
class AuthService {
  // Nullable overrides + lazy defaults keep the existing constructor
  // convention while allowing test fakes to subclass without touching
  // Firebase instances (same seam as SiteService/AttendanceService).
  final FirebaseAuth? _authOverride;
  final FirebaseFirestore? _firestoreOverride;
  final DeviceIdentityProvider _deviceIdentity;

  AuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    DeviceIdentityProvider? deviceIdentity,
  }) : _authOverride = auth,
       _firestoreOverride = firestore,
       _deviceIdentity = deviceIdentity ?? const DeviceIdentityProvider();

  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  /// Current user UID
  String? get currentUserUid => _auth.currentUser?.uid;

  /// Login gate: only active accounts may sign in. Pure so it stays
  /// unit-testable; [signIn] invokes it after loading the profile.
  static void ensureActive(UserModel stored) {
    if (!stored.isActive) {
      throw AppException(
        message:
            'This account has been deactivated. '
            'Please contact your admin.',
      );
    }
  }

  /// Sign in with email and password.
  ///
  /// [rememberMe] chooses the Firebase session policy BEFORE the sign-in,
  /// which is the only point at which it takes effect:
  /// - true  -> LOCAL persistence: the session survives app restarts, so
  ///   the employee opens the app straight into attendance. Right default
  ///   for a personal work phone.
  /// - false -> NONE: nothing is cached on the device; every launch needs
  ///   the password. Right default for a shared/kiosk phone.
  ///
  /// The session token is never stored by this app; persistence is owned
  /// entirely by Firebase Auth (encrypted platform storage), so an
  /// "off" device keeps no recoverable credential.
  Future<UserModel> signIn({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    try {
      final cleanEmail = email.trim().toLowerCase();
      await _applyPersistence(rememberMe);
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );

      final uid = userCredential.user!.uid;
      final stored = await _getUserFromFirestore(uid);
      // Deactivated accounts stop here: no binding, no session use.
      try {
        AuthService.ensureActive(stored);
      } on AppException {
        try {
          await _auth.signOut();
        } catch (_) {
          // Cleanup only; the deactivation error is what matters.
        }
        rethrow;
      }
      // Phase 3: device binding is part of login. Mismatch or unreadable
      // device surfaces as a LoginError via the existing error path.
      return await verifyOrBindDevice(user: stored);
    } on FirebaseAuthException catch (e) {
      throw AppException.fromFirebaseException(e);
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Login failed. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Applies the session persistence policy.
  ///
  /// Failures are swallowed on purpose: a device that refuses the setting
  /// still logs in normally, it just re-prompts next launch. Blocking
  /// login over this would be a worse outcome than losing convenience.
  static Future<void> _applyPersistence(bool rememberMe) async {
    try {
      await _persistenceOwner.setPersistence(
        rememberMe ? Persistence.LOCAL : Persistence.NONE,
      );
    } catch (_) {
      // Best-effort; never blocks sign-in.
    }
  }

  /// Injectable persistence owner (tests replace FirebaseAuth.instance).
  static FirebaseAuth _persistenceOwner = FirebaseAuth.instance;

  @visibleForTesting
  static set persistenceOwner(FirebaseAuth owner) => _persistenceOwner = owner;

  /// Get user by UID from Firestore
  Future<UserModel> getUser(String uid) async {
    try {
      final doc = await _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .get();

      if (!doc.exists) {
        throw AppException(
          message: 'We couldn\'t find your profile. Please contact your admin.',
        );
      }

      return UserModel.fromFirestore(doc);
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to fetch user. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Get current user
  Future<UserModel?> getCurrentUser() async {
    try {
      final uid = currentUserUid;
      if (uid == null) return null;
      return await getUser(uid);
    } catch (e) {
      return null;
    }
  }

  /// Cold-start session restore for the ONLINE "remember me" flow.
  ///
  /// Returns the fully validated user when a persisted Firebase session
  /// exists and the account is still usable (profile readable + active);
  /// otherwise null, and the caller falls back to the normal login
  /// form. Important behaviors:
  /// - Deactivated accounts returned as null WITHOUT signing out: the
  ///   user sees the login form, and the deactivation message surfaces
  ///   on the next explicit attempt — restore never traps a user
  ///   without a credential-free exit.
  /// - Firestore/network failures also map to null (fail-closed to the
  ///   login form), so an offline device simply takes the existing
  ///   offline-startup path after this.
  /// - Never throws; never signs out implicitly; a silenced error keeps
  ///   cold start responsive instead of deadlocking on a transient.
  Future<UserModel?> restoreSession() async {
    try {
      final uid = currentUserUid;
      if (uid == null) return null;
      final user = await getUser(uid);
      try {
        AuthService.ensureActive(user);
      } on AppException {
        // Deactivation discovered at restore: leave the token in place
        // (signOut here would race nothing, but staying silent keeps
        // restore side-effect-free) and just show the login form.
        return null;
      }
      // Silent restore NEVER claims a first binding: verifyOrBindDevice
      // auto-writes one, and this launch carries no password exchange.
      // A missing/stale binding (admin unbind, wipe) therefore falls
      // back to explicit sign-in, which owns first-binding claims and
      // mismatch messaging.
      final identity = await _deviceIdentity.current();
      if (user.boundDeviceId == null || user.boundDeviceId != identity.id) {
        return null;
      }
      return user;
    } catch (_) {
      return null;
    }
  }

  /// Sign out
  /// Leaving the account always leaves its company too.
  static Future<void> clearCompanyOnSignOut() async => CompanyScope.clear();

  Future<void> signOut() async {
    try {
      await clearCompanyOnSignOut();
      await _auth.signOut();
    } catch (e) {
      throw AppException(
        message: 'Sign out failed. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Verify the current device against the stored binding, or claim the
  /// first binding when none exists.
  ///
  /// Runs in a Firestore transaction so two devices racing for the first
  /// binding cannot both win: the transaction serializes the read, and
  /// exactly one writer finds `boundDeviceId == null`. The other observes
  /// the fresh binding and gets a mismatch denial. Firestore rules allow
  /// only this narrow first-binding write for non-admins; every other
  /// binding change requires an admin.
  ///
  /// Never exposes the stored identifier: mismatch surfaces a generic,
  /// user-friendly message directing to the administrator.
  Future<UserModel> verifyOrBindDevice({required UserModel user}) async {
    final identity = await _deviceIdentity.current();
    final doc = _firestore
        .collection(AppConstants.usersCollection)
        .doc(user.uid);

    try {
      return await _firestore.runTransaction((transaction) async {
        final snap = await transaction.get(doc);
        final data = snap.data() ?? {};
        final bound = data['boundDeviceId'] as String?;

        switch (resolveBinding(
          boundDeviceId: bound,
          currentDeviceId: identity.id,
        )) {
          case BindingVerdict.bindFirst:
            transaction.set(doc, {
              'boundDeviceId': identity.id,
              'boundDeviceLabel': identity.label,
              'boundDeviceAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            return user.copyWith(
              boundDeviceId: identity.id,
              boundDeviceLabel: identity.label,
              boundDeviceAt: Timestamp.now(),
            );
          case BindingVerdict.allow:
            return user;
          case BindingVerdict.deny:
            throw AppException(
              message:
                  'This account is linked to another device. '
                  'Please contact your administrator to reset it.',
            );
        }
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Stream the current user's profile document only.
  ///
  /// Single-document snapshot so the caller (e.g. [AttendanceCubit])
  /// learns instantly when an admin changes profile fields such as
  /// [UserModel.assignedSiteIds] without re-login. The stream
  /// throws an [AppException] on failure.
  Stream<UserModel> watchSelfUser() {
    final uid = currentUserUid;
    if (uid == null) {
      return Stream.error(AppException(message: 'No signed-in user'));
    }
    try {
      return _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .snapshots()
          .map((snap) {
            if (!snap.exists) {
              throw AppException(
                message:
                    'We couldn\'t find your profile. Please contact your administrator.',
              );
            }
            return UserModel.fromFirestore(snap);
          })
          .handleError(
            (e) => throw AppException(
              message:
                  'Failed to load your profile. ${friendlyErrorMessage(e)}',
              originalException: e,
            ),
          );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load your profile. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Admin user directory for the devices screen (bounded).
  Stream<List<UserModel>> watchAllUsers() {
    try {
      return _firestore
          .collection(AppConstants.usersCollection)
          .where('companyIds', arrayContains: CompanyScope.requireId)
          .limit(100)
          .snapshots()
          .map(
            (snap) => snap.docs.map((d) => UserModel.fromFirestore(d)).toList(),
          )
          .handleError(
            (e) => throw AppException(
              message: 'Failed to load users. ${friendlyErrorMessage(e)}',
              originalException: e,
            ),
          );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to load users. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Explicit admin unbind/reset. Clears all binding fields so the next
  /// valid login may claim a new first binding. Never called implicitly
  /// (not on mismatch, reinstall, or network failure).
  Future<void> unbindDevice({required String uid}) async {
    try {
      await _firestore.collection(AppConstants.usersCollection).doc(uid).update(
        {
          'boundDeviceId': null,
          'boundDeviceLabel': null,
          'boundDeviceAt': null,
        },
      );
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Private helper to get user from Firestore
  Future<UserModel> _getUserFromFirestore(String uid) async {
    final doc = await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .get();

    if (!doc.exists) {
      throw AppException(message: 'User profile not found');
    }

    return UserModel.fromFirestore(doc);
  }

  // ------------------------------------------------------------------
  // Admin user provisioning (secondary-app strategy).
  //
  // Creating a user with the PRIMARY FirebaseAuth instance would sign
  // the admin out and sign them in as the new user. Provisioning runs
  // on a SECONDARY FirebaseApp instead, so the admin session is never
  // touched. Firestore rules still enforce authoritatively: only admins
  // may create user profiles, with validated role/status.
  // ------------------------------------------------------------------

  /// Secondary FirebaseApp for provisioning (created once, reused).
  ///
  /// In explicit emulator mode (`--dart-define=USE_FIREBASE_EMULATOR=true`)
  /// the app's Auth instance is routed to the local Auth emulator so admin
  /// provisioning never touches production Auth. Default/production behavior is
  /// unchanged when emulator mode is disabled.
  Future<FirebaseApp> _provisionApp() async {
    FirebaseApp app;
    try {
      app = Firebase.app('userProvisioning');
    } catch (_) {
      app = await Firebase.initializeApp(
        name: 'userProvisioning',
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    await configureFirebaseAuthEmulatorForAppIfEnabled(app);
    return app;
  }

  /// Creates the Firebase Auth user on the secondary instance.
  /// Override seam for tests (in-memory fake instead of Firebase).
  Future<String> createProvisionedAuthUser({
    required String email,
    required String password,
  }) async {
    final app = await _provisionApp();
    final secondary = FirebaseAuth.instanceFor(app: app);
    try {
      final cred = await secondary.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      return cred.user!.uid;
    } finally {
      // Hygiene: never leave a signed-in session on the secondary app.
      try {
        await secondary.signOut();
      } catch (_) {}
    }
  }

  /// Deletes the just-created secondary-app user (self-cleanup when the
  /// Firestore profile write fails; the credential is fresh by design).
  Future<void> deleteProvisionedAuthUser() async {
    final app = await _provisionApp();
    final secondary = FirebaseAuth.instanceFor(app: app);
    await secondary.currentUser?.delete();
    try {
      await secondary.signOut();
    } catch (_) {}
  }

  /// Invitation: the user sets their own password via reset email.
  /// The admin never knows or holds a real password.
  Future<void> sendProvisionInvite({required String email}) {
    return _auth.sendPasswordResetEmail(email: email);
  }

  /// Bounded employee-ID uniqueness probe (no unbounded scan).
  Future<bool> isEmployeeIdTaken(String employeeId) async {
    final snap = await _firestore
        .collection(AppConstants.usersCollection)
        .where('companyIds', arrayContains: CompanyScope.requireId)
        .where('employeeId', isEqualTo: employeeId)
        .limit(2)
        .get();
    return snap.docs.isNotEmpty;
  }

  /// Admin-only: provision a complete user (Auth + Firestore profile).
  ///
  /// Role/department/status are validated by Firestore rules; the caller
  /// (admin UI) guarantees the admin role, the rules enforce it.
  /// The initial password is random and never stored anywhere: the user
  /// receives a password-reset invitation and chooses their own.
  /// New users start active and unbound; first login runs the existing
  /// device binding. Auth and profile stay consistent: if the profile
  /// write fails, the orphan Auth user is deleted before reporting.
  /// The profile a managed user is created with. It always belongs to the
  /// active company (never chosen in the UI), and the owner role can never
  /// be created from the app.
  static UserModel buildManagedProfile({
    required String uid,
    required String name,
    required String email,
    required String phoneNumber,
    required String title,
    required String department,
    required String role,
    required String? employeeId,
    List<String> assignedSiteIds = const [],
  }) {
    if (role == UserRole.owner) {
      throw AppException(message: "The owner role can't be assigned.");
    }
    return UserModel(
      uid: uid,
      name: name.trim(),
      email: email,
      phoneNumber: phoneNumber.trim(),
      title: title,
      department: department,
      role: role,
      status: UserModel.statusActive,
      employeeId: employeeId,
      assignedSiteIds: assignedSiteIds,
      companyIds: [CompanyScope.requireId],
      createdAt: Timestamp.now(),
    );
  }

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
    final cleanEmail = email.trim().toLowerCase();
    final emailError = Validators.validateEmail(email);
    if (emailError != null) {
      throw AppException(message: emailError);
    }
    // Fail before creating any Auth account when the role or company is
    // wrong (owner role / no active company).
    buildManagedProfile(
      uid: '-',
      name: name,
      email: cleanEmail,
      phoneNumber: phoneNumber,
      title: title,
      department: department,
      role: role,
      employeeId: null,
    );
    final eid = employeeId?.trim();
    final cleanEid = (eid == null || eid.isEmpty) ? null : eid;
    if (cleanEid != null && await isEmployeeIdTaken(cleanEid)) {
      throw AppException(message: 'Employee ID is already in use.');
    }

    late final String uid;
    try {
      uid = await createProvisionedAuthUser(
        email: cleanEmail,
        password: _randomPassword(),
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        // The account may already work in another company: only the
        // owner can link it here (companies screen), never an admin.
        throw AppException(
          message:
              'الإيميل ده عنده حساب بالفعل. لو الموظف شغال في شركة تانية، '
              'المالك هو اللي يربطه بالشركة دي من شاشة الشركات.',
        );
      }
      throw AppException.fromFirebaseException(e);
    }

    final profile = buildManagedProfile(
      uid: uid,
      name: name,
      email: cleanEmail,
      phoneNumber: phoneNumber,
      title: title,
      department: department,
      role: role,
      employeeId: cleanEid,
      assignedSiteIds: assignedSiteIds,
    );
    try {
      await _firestore.collection(AppConstants.usersCollection).doc(uid).set({
        ...profile.toFirestore(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      try {
        await deleteProvisionedAuthUser();
      } catch (_) {
        // Best effort: without a profile the orphan cannot log in, and
        // the admin console can remove it. Never mask the original error.
      }
      if (e is AppException) rethrow;
      throw AppException(
        message:
            'User created but profile save failed. ${friendlyErrorMessage(e)}',
        originalException: e is Exception ? e : null,
      );
    }

    try {
      await sendProvisionInvite(email: cleanEmail);
    } catch (e) {
      // Non-fatal: the account is fully usable; the admin can resend a
      // password-reset email manually at any time.
      print('⚠️ Provision invite email failed for $cleanEmail: $e');
    }
    return profile;
  }

  /// Admin-only: update approved profile fields. Only provided (non-null)
  /// fields are written; email/createdAt are immutable by rule design.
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
    if (role == UserRole.owner) {
      throw AppException(message: "The owner role can't be assigned.");
    }
    final data = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (phoneNumber != null) 'phoneNumber': phoneNumber.trim(),
      'title': ?title,
      'department': ?department,
      'role': ?role,
      'status': ?status,
      if (clearEmployeeId) 'employeeId': null,
      if (!clearEmployeeId && employeeId != null)
        'employeeId': employeeId.trim().isEmpty ? null : employeeId.trim(),
      if (assignedSiteIds != null) 'assignedSiteIds': assignedSiteIds,
    };
    if (data.isEmpty) {
      throw AppException(message: 'Nothing to update.');
    }
    final eid = data['employeeId'] as String?;
    if (eid != null) {
      // Best-effort uniqueness (bounded probe; residual race documented
      // on UserModel.employeeId). Self-match allowed when editing.
      final snap = await _firestore
          .collection(AppConstants.usersCollection)
          .where('companyIds', arrayContains: CompanyScope.requireId)
          .where('employeeId', isEqualTo: eid)
          .limit(2)
          .get();
      final takenByOther = snap.docs.any((d) => d.id != uid);
      if (takenByOther) {
        throw AppException(message: 'Employee ID is already in use.');
      }
    }
    try {
      await _firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .update(data);
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException.fromFirebaseException(e);
    }
  }

  /// Unguessable one-time secret: never stored, never shown, replaced by
  /// the user's own password via the reset invitation.
  String _randomPassword() {
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#';
    final random = Random.secure();
    return List.generate(32, (_) => chars[random.nextInt(chars.length)]).join();
  }
}
