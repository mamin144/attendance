import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/company/company_scope.dart';
import '../../../core/config/constants.dart';
import '../core/face_math.dart';
import '../core/face_policy.dart';
import '../core/face_pose.dart';

/// A member's enrolled face: the mean of every sample plus one mean per
/// head pose captured at enrollment (older enrollments have none).
class FaceTemplate {
  final List<double> embedding;
  final Map<FacePose, List<double>> poses;
  final String model;
  const FaceTemplate({
    required this.embedding,
    required this.model,
    this.poses = const {},
  });

  /// Mean of all [samples] plus one mean per pose.
  factory FaceTemplate.fromSamples(
    List<(FacePose, List<double>)> samples, {
    String model = FaceProfileRepository.modelId,
  }) {
    final byPose = <FacePose, List<List<double>>>{};
    for (final (pose, e) in samples) {
      (byPose[pose] ??= []).add(e);
    }
    return FaceTemplate(
      embedding: averageEmbedding([for (final s in samples) s.$2]),
      model: model,
      poses: {
        for (final MapEntry(:key, :value) in byPose.entries)
          key: averageEmbedding(value),
      },
    );
  }

  /// What a live face is compared with: the mean first, then each pose.
  List<List<double>> get all => [embedding, ...poses.values];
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
  static const maxSamples = 30;

  final FirebaseFirestore? _firestoreOverride;
  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _db.companyCollection(AppConstants.faceProfilesCollection).doc(uid);

  Future<FaceTemplate?> load(String uid) async {
    final d = (await _doc(uid).get()).data();
    if (d == null || d['model'] != modelId) return null;
    final mean = _vector(d['embedding']);
    if (mean == null) return null;
    final poses = <FacePose, List<double>>{};
    final raw = d['poses'];
    if (raw is Map) {
      for (final p in FacePose.values) {
        final v = _vector(raw[p.name]);
        if (v != null) poses[p] = v;
      }
    }
    return FaceTemplate(embedding: mean, model: modelId, poses: poses);
  }

  static List<double>? _vector(Object? raw) {
    if (raw is! List || raw.length != embeddingSize) return null;
    if (raw.any((x) => x is! num)) return null;
    return [for (final x in raw) (x as num).toDouble()];
  }

  /// Consent is given on the screen right before this call, so
  /// `consentAt` and `enrolledAt` are both server time (the rules check).
  Future<void> enroll({
    required String uid,
    required String enrolledBy,
    required List<(FacePose, List<double>)> samples,
  }) async {
    if (samples.isEmpty || samples.length > maxSamples) {
      throw ArgumentError('1..$maxSamples samples');
    }
    if (samples.any((s) => s.$2.length != embeddingSize)) {
      throw ArgumentError('embeddings must have $embeddingSize values');
    }
    final t = FaceTemplate.fromSamples(samples);
    await _doc(uid).set({
      'embedding': t.embedding,
      'poses': {
        for (final MapEntry(:key, :value) in t.poses.entries) key.name: value,
      },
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
