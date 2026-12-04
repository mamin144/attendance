import 'package:flutter/material.dart';

import '../../../core/widgets/app_feedback.dart';
import '../../../l10n/app_localizations.dart';
import '../core/face_policy.dart';
import '../data/face_profile_repository.dart';

/// Company admin: turn the face check on or off, set how strict the
/// match is, and what happens after the last failed try. Rules allow
/// only these three keys, and only the company admin or the owner.
class FaceSettingsView extends StatefulWidget {
  FaceSettingsView({super.key, FaceProfileRepository? repo})
    : repo = repo ?? FaceProfileRepository();

  final FaceProfileRepository repo;

  @override
  State<FaceSettingsView> createState() => _FaceSettingsViewState();
}

class _FaceSettingsViewState extends State<FaceSettingsView> {
  FacePolicy? _policy;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await widget.repo.loadPolicy();
      if (mounted) setState(() => _policy = p);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _edit({bool? required, double? threshold, FaceFailMode? failMode}) {
    final p = _policy!;
    setState(
      () => _policy = FacePolicy(
        required: required ?? p.required,
        threshold: threshold ?? p.threshold,
        failMode: failMode ?? p.failMode,
      ),
    );
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() => _saving = true);
    try {
      await widget.repo.savePolicy(_policy!);
      if (mounted) showAppSnack(context, l10n.faceSettingsSaved);
    } catch (e) {
      if (mounted) showAppSnack(context, '$e', kind: AppSnackKind.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final p = _policy;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.faceSettingsTitle)),
      body: p == null
          ? Center(
              child: _error != null
                  ? Text(_error!)
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SwitchListTile(
                  key: const Key('faceRequiredSwitch'),
                  value: p.required,
                  title: Text(l10n.faceRequiredLabel),
                  onChanged: (v) => _edit(required: v),
                ),
                const Divider(),
                ListTile(
                  title: Text(l10n.faceThresholdLabel),
                  subtitle: Text(l10n.faceThresholdHelp),
                  trailing: Text(
                    p.threshold.toStringAsFixed(2),
                    style: text.titleMedium,
                  ),
                ),
                Slider(
                  key: const Key('faceThresholdSlider'),
                  value: p.threshold,
                  min: FacePolicy.minThreshold,
                  max: FacePolicy.maxThreshold,
                  divisions:
                      ((FacePolicy.maxThreshold - FacePolicy.minThreshold) /
                              0.05)
                          .round(),
                  label: p.threshold.toStringAsFixed(2),
                  onChanged: (v) =>
                      _edit(threshold: (v * 100).roundToDouble() / 100),
                ),
                const Divider(),
                ListTile(title: Text(l10n.faceFailModeLabel)),
                RadioGroup<FaceFailMode>(
                  groupValue: p.failMode,
                  onChanged: (v) => _edit(failMode: v),
                  child: Column(
                    children: [
                      RadioListTile<FaceFailMode>(
                        key: const Key('faceFailReview'),
                        value: FaceFailMode.review,
                        title: Text(l10n.faceFailReview),
                      ),
                      RadioListTile<FaceFailMode>(
                        key: const Key('faceFailBlock'),
                        value: FaceFailMode.block,
                        title: Text(l10n.faceFailBlock),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('faceSettingsSave'),
                  onPressed: _saving ? null : _save,
                  child: Text(l10n.faceSettingsSave),
                ),
              ],
            ),
    );
  }
}
