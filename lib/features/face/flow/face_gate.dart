import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';
import 'face_cache.dart';

/// What has to happen before a punch.
enum FaceGateStep {
  /// The company has no face check: punch as today.
  skip,

  /// Face check is on but this member has no template yet.
  enroll,

  /// Compare a live face with [FaceGatePlan.templates].
  verify,

  /// Face check is on but no template is reachable (offline, never
  /// cached). The punch goes through unverified, like a failed check.
  unavailable,
}

class FaceGatePlan {
  final FaceGateStep step;
  final FacePolicy policy;
  final List<List<double>>? templates;
  const FaceGatePlan(this.step, this.policy, [this.templates]);
}

/// Decides the face step for one punch. Online it reads Firestore and
/// refreshes the on-device copy; offline (or when the read fails) it
/// uses that copy.
class FaceGate {
  FaceGate({
    required FaceProfileRepository repo,
    required FaceCache cache,
    required Future<bool> Function() isOnline,
    this.onlineTimeout = const Duration(seconds: 4),
  }) : _repo = repo,
       _cache = cache,
       _isOnline = isOnline;

  final FaceProfileRepository _repo;
  final FaceCache _cache;
  final Future<bool> Function() _isOnline;

  /// A slow network falls back to the on-device copy after this long
  /// instead of holding the punch.
  final Duration onlineTimeout;

  Future<FaceGatePlan> plan({
    required String uid,
    required String companyId,
  }) async {
    if (await _isOnline()) {
      try {
        return await _online(uid, companyId).timeout(onlineTimeout);
      } catch (_) {
        // Fall through to the on-device copy.
      }
    }
    return _offline(uid, companyId);
  }

  Future<FaceGatePlan> _online(String uid, String companyId) async {
    final policy = await _repo.loadPolicy();
    await _cache.savePolicy(companyId, policy);
    if (!policy.required) return FaceGatePlan(FaceGateStep.skip, policy);
    final t = await _repo.load(uid);
    if (t == null) {
      await _cache.clearTemplate(companyId, uid);
      return FaceGatePlan(FaceGateStep.enroll, policy);
    }
    await _cache.saveTemplates(companyId, uid, t.all);
    return FaceGatePlan(FaceGateStep.verify, policy, t.all);
  }

  FaceGatePlan _offline(String uid, String companyId) {
    final policy = _cache.policy(companyId);
    if (policy == null || !policy.required) {
      return FaceGatePlan(FaceGateStep.skip, policy ?? const FacePolicy());
    }
    final t = _cache.templates(companyId, uid);
    if (t == null) return FaceGatePlan(FaceGateStep.unavailable, policy);
    return FaceGatePlan(FaceGateStep.verify, policy, t);
  }
}
