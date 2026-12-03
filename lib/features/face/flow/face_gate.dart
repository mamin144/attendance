import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';
import 'face_cache.dart';

/// What has to happen before a punch.
enum FaceGateStep {
  /// The company has no face check: punch as today.
  skip,

  /// Face check is on but this member has no template yet.
  enroll,

  /// Compare a live face with [FaceGatePlan.template].
  verify,

  /// Face check is on but no template is reachable (offline, never
  /// cached). The punch goes through unverified, like a failed check.
  unavailable,
}

class FaceGatePlan {
  final FaceGateStep step;
  final FacePolicy policy;
  final List<double>? template;
  const FaceGatePlan(this.step, this.policy, [this.template]);
}

/// Decides the face step for one punch. Online it reads Firestore and
/// refreshes the on-device copy; offline (or when the read fails) it
/// uses that copy.
class FaceGate {
  FaceGate({
    required FaceProfileRepository repo,
    required FaceCache cache,
    required Future<bool> Function() isOnline,
  }) : _repo = repo,
       _cache = cache,
       _isOnline = isOnline;

  final FaceProfileRepository _repo;
  final FaceCache _cache;
  final Future<bool> Function() _isOnline;

  Future<FaceGatePlan> plan({
    required String uid,
    required String companyId,
  }) async {
    if (await _isOnline()) {
      try {
        return await _online(uid, companyId);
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
    await _cache.saveTemplate(companyId, uid, t.embedding);
    return FaceGatePlan(FaceGateStep.verify, policy, t.embedding);
  }

  FaceGatePlan _offline(String uid, String companyId) {
    final policy = _cache.policy(companyId);
    if (policy == null || !policy.required) {
      return FaceGatePlan(FaceGateStep.skip, policy ?? const FacePolicy());
    }
    final t = _cache.template(companyId, uid);
    if (t == null) return FaceGatePlan(FaceGateStep.unavailable, policy);
    return FaceGatePlan(FaceGateStep.verify, policy, t);
  }
}
