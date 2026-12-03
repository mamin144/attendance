// Face spike (debug only, no sign-in, no Firebase): checks the camera,
// liveness, and SFace matching on a real device before the feature is
// wired into attendance. Nothing is saved anywhere.
//
//   flutter run -t lib/face_spike_main.dart -d web-server --web-port 8091
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'features/face/camera/face_camera.dart';
import 'features/face/core/antispoof.dart';
import 'features/face/core/face_math.dart';
import 'features/face/core/face_policy.dart';
import 'features/face/core/liveness.dart';

void main() {
  if (kReleaseMode) throw StateError('face spike is debug only');
  runApp(const MaterialApp(home: FaceSpikePage()));
}

class FaceSpikePage extends StatefulWidget {
  const FaceSpikePage({super.key});
  @override
  State<FaceSpikePage> createState() => _FaceSpikePageState();
}

class _FaceSpikePageState extends State<FaceSpikePage> {
  final _camera = createFaceCamera();
  Timer? _tick;
  String _status = 'Loading models…';
  FaceObservation? _last;
  LivenessChallenge? _challenge;
  final _enrolled = <List<double>>[];
  List<double>? _template;
  final _log = <String>[];
  bool _busy = false;
  final _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final sw = Stopwatch()..start();
    try {
      await _camera.start();
      setState(() => _status = 'Ready (${sw.elapsedMilliseconds} ms to load)');
      _tick = Timer.periodic(const Duration(milliseconds: 66), (_) => _onTick());
    } catch (e) {
      setState(() => _status = 'Start failed: $e');
    }
  }

  void _onTick() {
    final o = _camera.observe();
    if (o == null) return;
    final c = _challenge;
    if (c != null && c.state == LivenessState.waiting) {
      final s = c.add(o.frame);
      if (s != LivenessState.waiting) _say('Liveness ${c.kind.name}: ${s.name}');
    }
    setState(() => _last = o);
  }

  void _say(String s) => setState(() => _log.insert(0, s));

  void _newChallenge() {
    final kind = LivenessKind.random(_rng);
    final now = _last?.frame.atMs ?? 0;
    setState(() => _challenge = LivenessChallenge(kind, startedAtMs: now));
    _say('Do: ${kind.name}');
  }

  Future<List<double>?> _embed() async {
    final o = _last;
    if (o == null || o.points == null || o.box == null) {
      _say('Need exactly one face');
      return null;
    }
    final sw = Stopwatch()..start();
    final c = await _camera.captureCurrent(o);
    final real = c.realScore.toStringAsFixed(2);
    _say('Captured in ${sw.elapsedMilliseconds} ms, real $real');
    if (c.realScore < antiSpoofMinReal) {
      _say('Looks like a photo/screen (real $real): rejected');
      return null;
    }
    return c.embedding;
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      _say('Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addSample() => _run(() async {
    final e = await _embed();
    if (e == null) return;
    _enrolled.add(e);
    _template = averageEmbedding(_enrolled);
    _say('Enrolled sample ${_enrolled.length}');
  });

  Future<void> _verify() => _run(() async {
    final t = _template;
    if (t == null) return _say('Enroll first');
    final e = await _embed();
    if (e == null) return;
    final s = cosineSimilarity(e, t);
    _say('Score ${s.toStringAsFixed(3)}  ${s >= FacePolicy.defaultThreshold ? 'MATCH' : 'no match'}');
  });

  @override
  void dispose() {
    _tick?.cancel();
    _camera.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _last?.frame;
    return Scaffold(
      appBar: AppBar(title: const Text('Face spike')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(_status),
          const SizedBox(height: 8),
          SizedBox(height: 300, child: _camera.preview()),
          const SizedBox(height: 8),
          if (f != null)
            Text(
              'faces ${f.faceCount}  eyes ${f.leftEyeOpen.toStringAsFixed(2)}/'
              '${f.rightEyeOpen.toStringAsFixed(2)}  yaw ${f.yawDegrees.toStringAsFixed(0)}°'
              '  challenge ${_challenge?.kind.name ?? '-'}:${_challenge?.state.name ?? '-'}',
            ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(onPressed: _newChallenge, child: const Text('Liveness')),
              FilledButton(
                onPressed: _busy ? null : _addSample,
                child: Text('Enroll sample (${_enrolled.length})'),
              ),
              FilledButton(
                onPressed: _busy ? null : _verify,
                child: const Text('Verify'),
              ),
              OutlinedButton(
                onPressed: () => setState(() {
                  _enrolled.clear();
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
