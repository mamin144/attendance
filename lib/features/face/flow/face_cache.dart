import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';

/// On-device copy of the company's face settings and the member's own
/// templates, so a punch can still be face-checked offline. Numbers
/// only (128 values each), never an image; kept per company and member.
class FaceCache {
  FaceCache(this._prefs);

  final SharedPreferences _prefs;

  static String _policyKey(String companyId) => 'face.policy.$companyId';
  static String _templateKey(String companyId, String uid) =>
      'face.template.$companyId.$uid';

  FacePolicy? policy(String companyId) {
    final raw = _prefs.getString(_policyKey(companyId));
    if (raw == null) return null;
    try {
      return FacePolicy.fromCompany(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> savePolicy(String companyId, FacePolicy p) =>
      _prefs.setString(
        _policyKey(companyId),
        jsonEncode({
          'faceRequired': p.required,
          'faceThreshold': p.threshold,
          'faceFailMode': p.failMode.name,
        }),
      );

  /// The member's templates, or null when none (or a damaged copy) is
  /// cached. A copy from the previous version holds one `embedding`.
  List<List<double>>? templates(String companyId, String uid) {
    final raw = _prefs.getString(_templateKey(companyId, uid));
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map;
      if (m['model'] != FaceProfileRepository.modelId) return null;
      final list = m.containsKey('embeddings')
          ? m['embeddings'] as List
          : [m['embedding']];
      if (list.isEmpty) return null;
      final out = <List<double>>[];
      for (final e in list) {
        final v = e as List;
        if (v.length != FaceProfileRepository.embeddingSize) return null;
        out.add([for (final x in v) (x as num).toDouble()]);
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveTemplates(
    String companyId,
    String uid,
    List<List<double>> templates,
  ) => _prefs.setString(
    _templateKey(companyId, uid),
    jsonEncode({
      'model': FaceProfileRepository.modelId,
      'embeddings': templates,
    }),
  );

  Future<void> clearTemplate(String companyId, String uid) =>
      _prefs.remove(_templateKey(companyId, uid));
}
