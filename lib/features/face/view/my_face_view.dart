import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/company/company_scope.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../l10n/app_localizations.dart';
import '../core/face_check_result.dart';
import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';
import '../flow/face_cache.dart';
import 'face_check_screen.dart';

/// The member's own face: register it ahead of the first punch, test a
/// match, and (admin only, per the rules) delete it to register again.
class MyFaceView extends StatefulWidget {
  MyFaceView({
    super.key,
    required this.uid,
    required this.isAdmin,
    FaceProfileRepository? repo,
  }) : repo = repo ?? FaceProfileRepository();

  final String uid;
  final bool isAdmin;
  final FaceProfileRepository repo;

  @override
  State<MyFaceView> createState() => _MyFaceViewState();
}

class _MyFaceViewState extends State<MyFaceView> {
  bool _loading = true;
  FaceTemplate? _template;
  String? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final t = await widget.repo.load(widget.uid);
      if (mounted) setState(() => _template = t);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', kind: AppSnackKind.error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cache(List<List<double>>? templates) async {
    final companyId = CompanyScope.currentId;
    if (companyId == null) return;
    final c = FaceCache(await SharedPreferences.getInstance());
    if (templates == null) {
      await c.clearTemplate(companyId, widget.uid);
    } else {
      await c.saveTemplates(companyId, widget.uid, templates);
    }
  }

  Future<void> _enroll() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FaceCheckScreen.enroll(
          onEnrolled: (samples) async {
            await widget.repo.enroll(
              uid: widget.uid,
              enrolledBy: widget.uid,
              samples: samples,
            );
            await _cache(FaceTemplate.fromSamples(samples).all);
          },
        ),
      ),
    );
    if (ok == true) await _load();
  }

  Future<void> _verify() async {
    final t = _template;
    if (t == null) return;
    FacePolicy policy;
    try {
      policy = await widget.repo.loadPolicy();
    } catch (_) {
      policy = const FacePolicy();
    }
    if (!mounted) return;
    // A test run never blocks: always show the score.
    final r = await Navigator.of(context).push<FaceCheckResult?>(
      MaterialPageRoute(
        builder: (_) => FaceCheckScreen.verify(
          policy: FacePolicy(required: true, threshold: policy.threshold),
          templates: t.all,
        ),
      ),
    );
    if (!mounted || r == null) return;
    final l10n = AppLocalizations.of(context)!;
    final score = r.score?.toStringAsFixed(2) ?? '-';
    setState(
      () => _result = r.verified
          ? l10n.myFaceMatch(score)
          : l10n.myFaceNoMatch(score),
    );
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context)!;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(l10n.myFaceDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l10n.faceCancel),
          ),
          FilledButton(
            key: const Key('myFaceDeleteConfirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(l10n.myFaceDeleteConfirm),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.repo.delete(widget.uid);
      await _cache(null);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', kind: AppSnackKind.error);
    }
    _result = null;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final enrolled = _template != null;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.myFaceTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  enrolled ? Icons.verified_user : Icons.face_retouching_natural,
                  size: 96,
                  color: enrolled ? Colors.green : null,
                ),
                const SizedBox(height: 16),
                Text(
                  enrolled ? l10n.myFaceEnrolled : l10n.myFaceNotEnrolled,
                  textAlign: TextAlign.center,
                  style: text.titleLarge,
                ),
                if (_result != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _result!,
                    key: const Key('myFaceResult'),
                    textAlign: TextAlign.center,
                    style: text.titleMedium,
                  ),
                ],
                const SizedBox(height: 24),
                if (!enrolled)
                  FilledButton.icon(
                    key: const Key('myFaceEnroll'),
                    onPressed: _enroll,
                    icon: const Icon(Icons.face),
                    label: Text(l10n.myFaceEnrollAction),
                  )
                else ...[
                  FilledButton.icon(
                    key: const Key('myFaceVerify'),
                    onPressed: _verify,
                    icon: const Icon(Icons.verified_outlined),
                    label: Text(l10n.myFaceVerifyAction),
                  ),
                  const SizedBox(height: 12),
                  if (widget.isAdmin)
                    OutlinedButton.icon(
                      key: const Key('myFaceDelete'),
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(l10n.myFaceDeleteAction),
                    )
                  else
                    Text(
                      l10n.myFaceAskAdmin,
                      textAlign: TextAlign.center,
                      style: text.bodyMedium,
                    ),
                ],
              ],
            ),
    );
  }
}
