import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';

/// On-device copy of the company's face settings and the member's own
/// template, so a punch can still be face-checked offline. Numbers only
/// (128 values), never an image; kept per company and per member.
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

  List<double>? template(String companyId, String uid) {
    final raw = _prefs.getString(_templateKey(companyId, uid));
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map;
      if (m['model'] != FaceProfileRepository.modelId) return null;
      final e = m['embedding'] as List;
      if (e.length != FaceProfileRepository.embeddingSize) return null;
      return [for (final x in e) (x as num).toDouble()];
    } catch (_) {
      return null;
    }
  }

  Future<void> saveTemplate(String companyId, String uid, List<double> e) =>
      _prefs.setString(
        _templateKey(companyId, uid),
        jsonEncode({'model': FaceProfileRepository.modelId, 'embedding': e}),
      );

  Future<void> clearTemplate(String companyId, String uid) =>
      _prefs.remove(_templateKey(companyId, uid));
}
