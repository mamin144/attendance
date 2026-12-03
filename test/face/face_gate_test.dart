import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/data/face_profile_repository.dart';
import 'package:attendance/features/face/flow/face_cache.dart';
import 'package:attendance/features/face/flow/face_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends FaceProfileRepository {
  _Repo({this.policy = const FacePolicy(), this.template, this.fail = false});
  FacePolicy policy;
  FaceTemplate? template;
  bool fail;

  @override
  Future<FacePolicy> loadPolicy() async {
    if (fail) throw StateError('offline');
    return policy;
  }

  @override
  Future<FaceTemplate?> load(String uid) async {
    if (fail) throw StateError('offline');
    return template;
  }
}

void main() {
  const on = FacePolicy(required: true, threshold: 0.45);
  final tpl = FaceTemplate(
    embedding: List.filled(128, 0.1),
    model: FaceProfileRepository.modelId,
  );

  late FaceCache cache;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    cache = FaceCache(await SharedPreferences.getInstance());
  });

  FaceGate gate(_Repo repo, {bool online = true}) =>
      FaceGate(repo: repo, cache: cache, isOnline: () async => online);

  test('company without face check: skip', () async {
    final plan = await gate(_Repo()).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.skip);
  });

  test('required and not enrolled: enroll', () async {
    final plan = await gate(_Repo(policy: on)).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.enroll);
    expect(plan.policy.threshold, 0.45);
  });

  test('required and enrolled: verify, and both are cached', () async {
    final plan = await gate(
      _Repo(policy: on, template: tpl),
    ).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
    expect(plan.template, tpl.embedding);
    expect(cache.policy('A')!.required, isTrue);
    expect(cache.template('A', 'u'), tpl.embedding);
  });

  test('offline uses the cached policy and template', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final plan = await gate(
      _Repo(fail: true),
      online: false,
    ).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
    expect(plan.policy.threshold, 0.45);
    expect(plan.template, tpl.embedding);
  });

  test('a failed online read falls back to the cache', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final plan = await gate(_Repo(fail: true)).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
  });

  test('offline and required but nothing cached: unavailable', () async {
    await cache.savePolicy('A', on);
    final plan = await gate(
      _Repo(fail: true),
      online: false,
    ).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.unavailable);
  });

  test('offline with no cached policy at all: skip', () async {
    final plan = await gate(
      _Repo(fail: true),
      online: false,
    ).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.skip);
  });

  test('an enrollment deleted by the admin clears the cached template', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final plan = await gate(_Repo(policy: on)).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.enroll);
    expect(cache.template('A', 'u'), isNull);
  });

  test('templates are kept per company and per member', () async {
    await cache.saveTemplate('A', 'u', tpl.embedding);
    expect(cache.template('B', 'u'), isNull);
    expect(cache.template('A', 'v'), isNull);
  });
}
