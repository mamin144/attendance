import 'dart:async';

import 'package:attendance/features/face/core/face_policy.dart';
import 'package:attendance/features/face/core/face_pose.dart';
import 'package:attendance/features/face/data/face_profile_repository.dart';
import 'package:attendance/features/face/flow/face_cache.dart';
import 'package:attendance/features/face/flow/face_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends FaceProfileRepository {
  _Repo({
    this.policy = const FacePolicy(),
    this.template,
    this.fail = false,
    this.hang = false,
  });
  FacePolicy policy;
  FaceTemplate? template;
  bool fail;

  /// A very slow network: the reads never answer.
  bool hang;

  @override
  Future<FacePolicy> loadPolicy() async {
    if (hang) await Completer<void>().future;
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
    poses: {FacePose.left: List.filled(128, 0.2)},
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
    expect(plan.templates, tpl.all);
    expect(cache.policy('A')!.required, isTrue);
    expect(cache.templates('A', 'u'), tpl.all);
  });

  test('offline uses the cached policy and template', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final plan = await gate(
      _Repo(fail: true),
      online: false,
    ).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
    expect(plan.policy.threshold, 0.45);
    expect(plan.templates, tpl.all);
  });

  test('a failed online read falls back to the cache', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final plan = await gate(_Repo(fail: true)).plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
  });

  test('a very slow network does not hold the punch: cache after a bound', () async {
    await gate(_Repo(policy: on, template: tpl)).plan(uid: 'u', companyId: 'A');
    final slow = FaceGate(
      repo: _Repo(hang: true),
      cache: cache,
      isOnline: () async => true,
      onlineTimeout: const Duration(milliseconds: 50),
    );
    final plan = await slow.plan(uid: 'u', companyId: 'A');
    expect(plan.step, FaceGateStep.verify);
    expect(plan.templates, tpl.all);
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
    expect(cache.templates('A', 'u'), isNull);
  });

  test('templates are kept per company and per member', () async {
    await cache.saveTemplates('A', 'u', tpl.all);
    expect(cache.templates('B', 'u'), isNull);
    expect(cache.templates('A', 'v'), isNull);
  });

  test('a copy cached by the previous version (one vector) still loads', () async {
    SharedPreferences.setMockInitialValues({
      'face.template.A.u':
          '{"model":"${FaceProfileRepository.modelId}","embedding":${List.filled(128, 0.3)}}',
    });
    final c = FaceCache(await SharedPreferences.getInstance());
    expect(c.templates('A', 'u'), [List.filled(128, 0.3)]);
  });

  test('a cached set with a wrong-sized vector is ignored', () async {
    await cache.saveTemplates('A', 'u', [List.filled(128, 0.1), [1.0, 2.0]]);
    expect(cache.templates('A', 'u'), isNull);
  });
}
