import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';
import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/data/face_profile_repository.dart';

List<double> vec(double seed) => List.generate(128, (i) => seed + i);

(FacePose, List<double>) front(double seed) => (FacePose.front, vec(seed));

void main() {
  late FakeFirebaseFirestore db;
  late FaceProfileRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    repo = FaceProfileRepository(firestore: db);
    CompanyScope.set(id: 'A', name: 'Co A');
  });
  tearDown(CompanyScope.clear);

  test('enroll stores the normalized average, model and samples', () async {
    await repo.enroll(uid: 'u1', enrolledBy: 'u1', samples: [front(1), front(2)]);
    final doc = await db.doc('companies/A/faceProfiles/u1').get();
    final d = doc.data()!;
    expect((d['embedding'] as List).length, 128);
    expect(d['model'], FaceProfileRepository.modelId);
    expect(d['samples'], 2);
    expect(d['enrolledBy'], 'u1');
    expect(d.keys.toSet(), {
      'embedding',
      'poses',
      'model',
      'samples',
      'consentAt',
      'enrolledAt',
      'enrolledBy',
    });
  });

  test('enroll refuses wrong sizes and sample counts', () async {
    expect(
      () => repo.enroll(uid: 'u1', enrolledBy: 'u1', samples: const []),
      throwsArgumentError,
    );
    expect(
      () => repo.enroll(
        uid: 'u1',
        enrolledBy: 'u1',
        samples: [for (var i = 0; i < 31; i++) front(i.toDouble())],
      ),
      throwsArgumentError,
    );
    expect(
      () => repo.enroll(
        uid: 'u1',
        enrolledBy: 'u1',
        samples: [(FacePose.front, List.filled(64, 1.0))],
      ),
      throwsArgumentError,
    );
  });

  test('load returns the template, or null when missing', () async {
    expect(await repo.load('u1'), isNull);
    await repo.enroll(uid: 'u1', enrolledBy: 'u1', samples: [front(1)]);
    final t = await repo.load('u1');
    expect(t!.embedding.length, 128);
    expect(t.model, FaceProfileRepository.modelId);
  });

  test('each pose keeps its own averaged template', () async {
    await repo.enroll(
      uid: 'u1',
      enrolledBy: 'u1',
      samples: [
        for (var i = 0; i < 3; i++) front(1),
        for (var i = 0; i < 3; i++) (FacePose.left, vec(-50)),
        (FacePose.up, vec(7)),
      ],
    );
    final d = (await db.doc('companies/A/faceProfiles/u1').get()).data()!;
    expect(d['samples'], 7);
    final poses = d['poses'] as Map;
    expect(poses.keys.toSet(), {'front', 'left', 'up'});
    for (final v in poses.values) {
      expect((v as List).length, 128);
    }
    final t = (await repo.load('u1'))!;
    expect(t.poses.keys.toSet(), {FacePose.front, FacePose.left, FacePose.up});
    // Overall mean first, then one per pose.
    expect(t.all.length, 4);
    expect(t.all.first, t.embedding);
  });

  test('an older template without poses still loads (mean only)', () async {
    await db.doc('companies/A/faceProfiles/u1').set({
      'embedding': vec(1),
      'model': FaceProfileRepository.modelId,
      'samples': 1,
    });
    final t = (await repo.load('u1'))!;
    expect(t.poses, isEmpty);
    expect(t.all, [t.embedding]);
  });

  test('a malformed pose entry is ignored', () async {
    await db.doc('companies/A/faceProfiles/u1').set({
      'embedding': vec(1),
      'poses': {'front': vec(2), 'left': [1, 2], 'sideways': vec(3)},
      'model': FaceProfileRepository.modelId,
      'samples': 3,
    });
    final t = (await repo.load('u1'))!;
    expect(t.poses.keys.toSet(), {FacePose.front});
  });

  test('a template from another model is treated as not enrolled', () async {
    await db.doc('companies/A/faceProfiles/u1').set({
      'embedding': vec(1),
      'model': 'old-model',
      'samples': 1,
    });
    expect(await repo.load('u1'), isNull);
  });

  test('delete removes the enrollment', () async {
    await repo.enroll(uid: 'u1', enrolledBy: 'u1', samples: [front(1)]);
    await repo.delete('u1');
    expect(await repo.load('u1'), isNull);
  });

  test('policy is read from the company document', () async {
    await db.doc('companies/A').set({
      'name': 'Co A',
      'faceRequired': true,
      'faceThreshold': 0.5,
    });
    final p = await repo.loadPolicy();
    expect(p.required, isTrue);
    expect(p.threshold, 0.5);
    expect(p.failMode, FaceFailMode.review);
  });

  test('saving the policy writes only the face keys', () async {
    await db.doc('companies/A').set({'name': 'Co A'});
    await repo.savePolicy(const FacePolicy(required: true, threshold: 0.45));
    final d = (await db.doc('companies/A').get()).data()!;
    expect(d, {
      'name': 'Co A',
      'faceRequired': true,
      'faceThreshold': 0.45,
      'faceFailMode': 'review',
    });
  });
}
