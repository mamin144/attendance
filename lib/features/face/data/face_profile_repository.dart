import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/company/company_scope.dart';
import '../../../core/config/constants.dart';
import '../core/face_math.dart';
import '../core/face_policy.dart';

/// A member's enrolled face template.
class FaceTemplate {
  final List<double> embedding;
  final String model;
  const FaceTemplate({required this.embedding, required this.model});
}

/// `companies/{id}/faceProfiles/{uid}` and the company's face settings.
/// Numbers only: no photo is ever stored.
class FaceProfileRepository {
  FaceProfileRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  /// Bump when the recognizer changes: older templates stop matching and
  /// the member enrolls again.
  static const modelId = 'sface-2021dec';
  static const embeddingSize = 128;
  static const maxSamples = 10;

  final FirebaseFirestore? _firestoreOverride;
  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _db.companyCollection(AppConstants.faceProfilesCollection).doc(uid);

  Future<FaceTemplate?> load(String uid) async {
    final d = (await _doc(uid).get()).data();
    if (d == null || d['model'] != modelId) return null;
    final raw = d['embedding'];
    if (raw is! List || raw.length != embeddingSize) return null;
    return FaceTemplate(
      embedding: [for (final x in raw) (x as num).toDouble()],
      model: modelId,
    );
  }

  /// Consent is given on the screen right before this call, so
  /// `consentAt` and `enrolledAt` are both server time (the rules check).
  Future<void> enroll({
    required String uid,
    required String enrolledBy,
    required List<List<double>> samples,
  }) async {
    if (samples.isEmpty || samples.length > maxSamples) {
      throw ArgumentError('1..$maxSamples samples');
    }
    if (samples.any((s) => s.length != embeddingSize)) {
      throw ArgumentError('embeddings must have $embeddingSize values');
    }
    await _doc(uid).set({
      'embedding': averageEmbedding(samples),
      'model': modelId,
      'samples': samples.length,
      'consentAt': FieldValue.serverTimestamp(),
      'enrolledAt': FieldValue.serverTimestamp(),
      'enrolledBy': enrolledBy,
    });
  }

  /// Admin only (rules). The member enrolls again afterwards.
  Future<void> delete(String uid) => _doc(uid).delete();

  Future<FacePolicy> loadPolicy() async =>
      FacePolicy.fromCompany((await _db.companyDoc.get()).data() ?? const {});

  Future<void> savePolicy(FacePolicy p) => _db.companyDoc.update({
    'faceRequired': p.required,
    'faceThreshold': p.threshold,
    'faceFailMode': p.failMode.name,
  });
}
