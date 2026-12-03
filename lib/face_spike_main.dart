// Face spike (debug/profile only, no sign-in, no Firebase): runs the real
// enroll and verify flow (live challenge, photo/screen check, SFace match)
// on a device before it is wired into attendance. Nothing is saved.
//
//   flutter run -t lib/face_spike_main.dart -d web-server --web-port 8091
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'features/face/camera/face_camera.dart';
import 'features/face/core/face_policy.dart';
import 'features/face/core/face_pose.dart';
import 'features/face/core/liveness.dart';
import 'features/face/data/face_profile_repository.dart';
import 'features/face/flow/face_flow_controller.dart';

void main() {
  if (kReleaseMode) throw StateError('face spike is not for release builds');
  runApp(const MaterialApp(home: FaceSpikePage()));
}

class FaceSpikePage extends StatefulWidget {
  const FaceSpikePage({super.key});
  @override
  State<FaceSpikePage> createState() => _FaceSpikePageState();
}

class _FaceSpikePageState extends State<FaceSpikePage> {
  late final FaceFlowController _flow = FaceFlowController(
    camera: createFaceCamera(),
  );
  String _status = 'Loading models…';
  FaceTemplate? _template;
  final _log = <String>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _flow.addListener(() => mounted ? setState(() {}) : null);
    _start();
  }

  Future<void> _start() async {
    final sw = Stopwatch()..start();
    try {
      await _flow.start();
      setState(() => _status = 'Ready (${sw.elapsedMilliseconds} ms to load)');
    } catch (e) {
      setState(() => _status = 'Start failed: $e');
    }
  }

  void _say(String s) => setState(() => _log.insert(0, s));

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    _flow.spoofSuspected = false;
    try {
      await f();
    } catch (e) {
      _say('Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enroll() => _run(() async {
    final samples = await _flow.enroll();
    if (samples == null) {
      return _say(
        _flow.spoofSuspected
            ? 'Enroll refused: looks like a photo/screen'
            : 'Enroll failed (pose not held, or no face)',
      );
    }
    _template = FaceTemplate.fromSamples(samples);
    _say('Enrolled (${samples.length} samples, ${_template!.poses.length} poses)');
  });

  Future<void> _verify() => _run(() async {
    final t = _template;
    if (t == null) return _say('Enroll first');
    final r = await _flow.verify(
      policy: const FacePolicy(required: true),
      templates: t.all,
    );
    final score = r?.score?.toStringAsFixed(3) ?? '-';
    final spoof = _flow.spoofSuspected ? '  (photo/screen suspected)' : '';
    _say(
      r == null
          ? 'Blocked$spoof'
          : '${r.verified ? 'MATCH' : 'NO MATCH'}  score $score$spoof',
    );
  });

  String _instruction() => switch (_flow.phase) {
    FacePhase.liveness => switch (_flow.challengeKind) {
      LivenessKind.blink => 'Blink once',
      LivenessKind.turnLeft => 'Turn your head to YOUR left, then back',
      LivenessKind.turnRight => 'Turn your head to YOUR right, then back',
      null => 'Look at the camera',
    },
    FacePhase.posing =>
      '${_poseText(_flow.targetPose)}  '
          '${_flow.samplesTaken}/${_flow.samplesTotal}  ${_flow.hint.name}',
    FacePhase.capturing => 'Hold still…  ${_flow.hint.name}',
    FacePhase.retry => 'Try again (${_flow.attempt}/${FacePolicy.maxAttempts})',
    _ => '',
  };

  static String _poseText(FacePose? p) => switch (p) {
    FacePose.front => 'Look straight ahead',
    FacePose.left => 'Turn a little to YOUR left',
    FacePose.right => 'Turn a little to YOUR right',
    FacePose.up => 'Tilt your head up a little',
    FacePose.down => 'Tilt your head down a little',
    null => '',
  };

  @override
  void dispose() {
    _flow.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Face spike')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(_status),
          Text(
            'Threshold ${FacePolicy.defaultThreshold}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 300,
            child: _flow.phase == FacePhase.starting
                ? const Center(child: CircularProgressIndicator())
                : _flow.camera.preview(),
          ),
          const SizedBox(height: 8),
          Text(
            _instruction(),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _busy ? null : _enroll,
                child: Text(_template == null ? 'Enroll' : 'Enroll again'),
              ),
              FilledButton(
                onPressed: _busy || _template == null ? null : _verify,
                child: const Text('Verify'),
              ),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _template = null;
                        _log.clear();
                      }),
                child: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final l in _log.take(20)) Text(l),
        ],
      ),
    );
  }
}
