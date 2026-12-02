import 'package:equatable/equatable.dart';
import 'package:sqflite/sqflite.dart';

/// Cached offline-session row (P0: storage only, not wired anywhere).
///
/// A stale-by-design eligibility hint for a FUTURE phase: it records who
/// last authenticated on this device, with which role/department/status
/// and device binding. It is NOT authoritative server authorization —
/// every field must be re-validated online before any upload.
///
/// Minimized: no email, no device label, and never any password, token,
/// or secret of any kind.
class OfflineSession extends Equatable {
  final String uid;
  final String name;
  final String department;
  final String role;
  final String status;
  final String? boundDeviceId;
  final int cachedAtMs;

  /// The user's remember-me choice at login time. This is the ONLY
  /// reliable cold-start restore gate: Firebase's Persistence.NONE is
  /// web-only, and on Android the platform always persists the session,
  /// so the app mirrors the choice here (v5 schema). Defaults to true
  /// for pre-v5 rows — the login UI default.
  final bool rememberMe;

  /// Company the cached user works in (owner: the last company picked).
  /// Null on rows written before v8.
  final String? companyId;
  final String? companyName;

  const OfflineSession({
    required this.uid,
    required this.name,
    required this.department,
    required this.role,
    required this.status,
    this.boundDeviceId,
    required this.cachedAtMs,
    this.rememberMe = true,
    this.companyId,
    this.companyName,
  });

  Map<String, Object?> toMap() {
    return {
      'uid': uid,
      'name': name,
      'department': department,
      'role': role,
      'status': status,
      'boundDeviceId': boundDeviceId,
      'cachedAtMs': cachedAtMs,
      'rememberMe': rememberMe ? 1 : 0,
      'companyId': companyId,
      'companyName': companyName,
    };
  }

  factory OfflineSession.fromMap(Map<String, Object?> map) {
    return OfflineSession(
      uid: map['uid'] as String,
      name: map['name'] as String,
      department: map['department'] as String,
      role: map['role'] as String,
      status: map['status'] as String,
      boundDeviceId: map['boundDeviceId'] as String?,
      cachedAtMs: (map['cachedAtMs'] as num).toInt(),
      rememberMe: ((map['rememberMe'] as num?) ?? 1) != 0,
      companyId: map['companyId'] as String?,
      companyName: map['companyName'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    uid,
    name,
    department,
    role,
    status,
    boundDeviceId,
    cachedAtMs,
    rememberMe,
    companyId,
    companyName,
  ];
}

/// Single-row session cache (P0 only).
class OfflineSessionStore {
  final Database _db;

  OfflineSessionStore(this._db);

  /// Saves (replacing any previous row: one device, one cached session).
  Future<void> saveSession(OfflineSession session) async {
    await _db.transaction((txn) async {
      await txn.delete('offline_session');
      await txn.insert('offline_session', session.toMap());
    });
  }

  Future<OfflineSession?> getSession() async {
    final rows = await _db.query('offline_session', limit: 1);
    if (rows.isEmpty) return null;
    return OfflineSession.fromMap(rows.first);
  }

  Future<void> clearSession() async {
    await _db.delete('offline_session');
  }
}
