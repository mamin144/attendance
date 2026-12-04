import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/company/company_scope.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../l10n/app_localizations.dart';
import '../../attendance/offline/connectivity_probe.dart';
import '../camera/face_camera.dart';
import '../core/face_check_result.dart';
import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';
import '../view/face_check_screen.dart';
import 'face_cache.dart';
import 'face_gate.dart';

/// The face step that runs before a check-in or check-out.
abstract class PunchFaceStep {
  /// The face result to store with the punch, or null when the punch
  /// must not happen (cancelled, blocked, or enrollment not finished).
  Future<FaceCheckResult?> run(BuildContext context, {required String uid});
}

/// No face check (tests, and builds without the feature).
class NoFaceStep implements PunchFaceStep {
  const NoFaceStep();
  @override
  Future<FaceCheckResult?> run(BuildContext context, {required String uid}) async =>
      FaceCheckResult.none;
}

/// Company face check: enroll the first time, then two live movements
/// and a match on every punch. The steps are injected so the decision
/// logic is testable; [FacePunchStep.production] wires the real ones.
class FacePunchStep implements PunchFaceStep {
  FacePunchStep({
    required this.plan,
    required this.enroll,
    required this.verify,
    this.notify = _snack,
    this.warm,
  });

  /// Loads the face models in the background while the attendance page
  /// is open, so the face screen opens ready.
  final Future<void> Function()? warm;

  Future<void> warmUp() async => warm?.call();

  /// Production wiring: Firestore + on-device copy + the camera screens.
  factory FacePunchStep.production() {
    final repo = FaceProfileRepository();
    Future<FaceCache> cache() async =>
        FaceCache(await SharedPreferences.getInstance());
    return FacePunchStep(
      warm: () async {
        // Only for members of a company that asks for a face.
        final id = CompanyScope.currentId;
        if (id == null) return;
        final policy = (await cache()).policy(id);
        if (policy?.required == true) await warmUpFaceEngine();
      },
      plan: (uid) async => FaceGate(
        repo: repo,
        cache: await cache(),
        isOnline: ConnectivityPlusProbe().hasUsableInterface,
      ).plan(uid: uid, companyId: CompanyScope.requireId),
      enroll: (context, uid) async {
        final companyId = CompanyScope.requireId;
        final c = await cache();
        List<List<double>>? saved;
        if (!context.mounted) return null;
        final ok = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => FaceCheckScreen.enroll(
              onEnrolled: (samples) async {
                await repo.enroll(uid: uid, enrolledBy: uid, samples: samples);
                final t = FaceTemplate.fromSamples(samples);
                await c.saveTemplates(companyId, uid, t.all);
                saved = t.all;
              },
            ),
          ),
        );
        return ok == true ? saved : null;
      },
      verify: (context, policy, templates) async {
        if (!context.mounted) return null;
        return Navigator.of(context).push<FaceCheckResult?>(
          MaterialPageRoute(
            builder: (_) =>
                FaceCheckScreen.verify(policy: policy, templates: templates),
          ),
        );
      },
    );
  }

  final Future<FaceGatePlan> Function(String uid) plan;

  /// Runs enrollment; the new templates, or null when not finished.
  final Future<List<List<double>>?> Function(BuildContext context, String uid)
  enroll;
  final Future<FaceCheckResult?> Function(
    BuildContext context,
    FacePolicy policy,
    List<List<double>> templates,
  )
  verify;
  final void Function(BuildContext context, String text) notify;

  static void _snack(BuildContext context, String text) =>
      showAppSnack(context, text, kind: AppSnackKind.error);

  @override
  Future<FaceCheckResult?> run(BuildContext context, {required String uid}) async {
    final p = await plan(uid);
    if (!context.mounted) return null;
    switch (p.step) {
      case FaceGateStep.skip:
        return FaceCheckResult.none;
      case FaceGateStep.unavailable:
        final l10n = AppLocalizations.of(context)!;
        if (p.policy.failMode == FaceFailMode.block) {
          notify(context, l10n.faceUnavailableBlocked);
          return null;
        }
        notify(context, l10n.faceUnavailable);
        return FaceCheckResult.notMatched;
      case FaceGateStep.enroll:
        final templates = await enroll(context, uid);
        if (templates == null || !context.mounted) return null;
        return verify(context, p.policy, templates);
      case FaceGateStep.verify:
        return verify(context, p.policy, p.templates!);
    }
  }
}
