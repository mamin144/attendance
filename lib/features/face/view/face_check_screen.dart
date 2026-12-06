import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../../l10n/app_localizations.dart';
import '../camera/face_camera.dart';
import '../core/face_check_result.dart';
import '../core/face_policy.dart';
import '../core/face_pose.dart';
import '../core/liveness.dart';
import '../flow/face_flow_controller.dart';
import 'face_avatar.dart';
import 'face_ring.dart';

/// Face ID-style enrollment (consent, then the head turned slowly in
/// each direction while the ring fills) or verification (two live
/// movements and a match, up to 3 tries), on the front camera.
///
/// Enrollment pops `true` once [onEnrolled] saved the samples.
/// Verification pops the [FaceCheckResult] to store with the punch, or
/// null when the punch must not happen (cancelled, or blocked by the
/// company after the last failure).
class FaceCheckScreen extends StatefulWidget {
  const FaceCheckScreen.enroll({
    super.key,
    required Future<void> Function(List<(FacePose, List<double>)> samples)
    this.onEnrolled,
    this.cameraFactory = createFaceCamera,
    this.flowFactory,
  }) : policy = null,
       templates = null;

  const FaceCheckScreen.verify({
    super.key,
    required FacePolicy this.policy,
    required List<List<double>> this.templates,
    this.cameraFactory = createFaceCamera,
    this.flowFactory,
  }) : onEnrolled = null;

  final Future<void> Function(List<(FacePose, List<double>)> samples)?
  onEnrolled;
  final FacePolicy? policy;
  final List<List<double>>? templates;
  final FaceCamera Function() cameraFactory;

  /// Test seam: builds the controller around the camera.
  final FaceFlowController Function(FaceCamera camera)? flowFactory;

  bool get isEnroll => onEnrolled != null;

  @override
  State<FaceCheckScreen> createState() => _FaceCheckScreenState();
}

class _FaceCheckScreenState extends State<FaceCheckScreen>
    with SingleTickerProviderStateMixin {
  static const _successHold = Duration(milliseconds: 1200);
  static const _failHold = Duration(milliseconds: 1500);

  late final FaceFlowController _flow;
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  bool _consented = false;
  bool _running = false;
  bool _success = false;
  bool _popped = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final camera = widget.cameraFactory();
    _flow =
        widget.flowFactory?.call(camera) ?? FaceFlowController(camera: camera);
    _flow.addListener(_onFlow);
    if (!widget.isEnroll) _consented = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  void _onFlow() {
    if (mounted) setState(() {});
  }

  void _pop([Object? result]) {
    if (_popped || !mounted) return;
    _popped = true;
    Navigator.of(context).pop(result);
  }

  Future<void> _boot() async {
    if (_error != null) setState(() => _error = null);
    try {
      await _flow.start();
    } catch (e) {
      // Say why (permission refused, no camera, models not loaded), so
      // the person can fix it, then retry from the same screen.
      if (mounted) {
        setState(
          () => _error = '${AppLocalizations.of(context)!.faceCameraError}\n$e',
        );
      }
      return;
    }
    if (mounted) setState(() {});
    if (!widget.isEnroll) await _verify();
  }

  Future<void> _verify() async {
    setState(() => _running = true);
    final result = await _flow.verify(
      policy: widget.policy!,
      templates: widget.templates!,
    );
    if (!mounted) return;
    if (result?.verified == true) {
      setState(() => _success = true);
      await Future<void>.delayed(_successHold);
    } else if (result == null) {
      setState(() => _error = AppLocalizations.of(context)!.faceBlocked);
      await Future<void>.delayed(_failHold);
    }
    _pop(result);
  }

  Future<void> _enroll() async {
    _flow.spoofSuspected = false;
    setState(() {
      _consented = true;
      _running = true;
      _error = null;
    });
    List<(FacePose, List<double>)>? samples;
    try {
      samples = await _flow.enroll();
    } catch (_) {
      samples = null;
    }
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    if (samples == null) {
      setState(() {
        _running = false;
        _error = _flow.spoofSuspected
            ? spoofMessage(l10n.faceSpoof, _flow.lastRealScore)
            : l10n.faceEnrollFailed;
      });
      return;
    }
    try {
      await widget.onEnrolled!(samples);
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = '$e';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _success = true);
    await Future<void>.delayed(_successHold);
    _pop(true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _flow.removeListener(_onFlow);
    // close() stops notifying at once; the camera stops in the background.
    _flow.close();
    _flow.dispose();
    super.dispose();
  }

  String? _hintText(AppLocalizations l10n) => switch (_flow.hint) {
    FaceHint.ok => null,
    FaceHint.noFace => l10n.faceHintNoFace,
    FaceHint.manyFaces => l10n.faceHintManyFaces,
    FaceHint.tooFar => l10n.faceHintTooFar,
    FaceHint.tooClose => l10n.faceHintTooClose,
    FaceHint.offCenter => l10n.faceHintOffCenter,
    FaceHint.eyesClosed => l10n.faceHintEyesClosed,
  };

  String? _adviceText(AppLocalizations l10n) => switch (_flow.advice) {
    FaceAdvice.none => null,
    FaceAdvice.turnMore => l10n.faceAdviceTurnMore,
    FaceAdvice.turnLess => l10n.faceAdviceTurnLess,
    FaceAdvice.otherWay => l10n.faceAdviceOtherWay,
    FaceAdvice.holdStill => l10n.faceAdviceHold,
  };

  String _poseText(AppLocalizations l10n) {
    if (_flow.anySide) return l10n.faceTurnAnySide;
    if (_flow.sideStage == 2 &&
        (_flow.targetPose == FacePose.left ||
            _flow.targetPose == FacePose.right)) {
      return l10n.faceTurnOtherSide;
    }
    return _plainPoseText(l10n);
  }

  String _plainPoseText(AppLocalizations l10n) => switch (_flow.targetPose) {
    FacePose.left => l10n.facePoseLeft,
    FacePose.right => l10n.facePoseRight,
    FacePose.up => l10n.facePoseUp,
    FacePose.down => l10n.facePoseDown,
    FacePose.front || null => l10n.faceLookStraight,
  };

  String _instruction(AppLocalizations l10n) {
    if (_success) {
      return widget.isEnroll ? l10n.faceEnrolled : l10n.faceVerified;
    }
    switch (_flow.phase) {
      case FacePhase.liveness:
        return switch (_flow.challengeKind) {
          LivenessKind.blink => l10n.faceBlink,
          LivenessKind.turnLeft => l10n.faceTurnLeft,
          LivenessKind.turnRight => l10n.faceTurnRight,
          null => l10n.faceLookAtCamera,
        };
      case FacePhase.posing:
        return _hintText(l10n) ?? _adviceText(l10n) ?? _poseText(l10n);
      case FacePhase.capturing:
        return _hintText(l10n) ?? l10n.faceHoldStill;
      case FacePhase.retry:
        return l10n.faceRetry(_flow.attempt, FacePolicy.maxAttempts);
      case FacePhase.done:
      case FacePhase.starting:
      case FacePhase.ready:
      case FacePhase.failed:
        return l10n.faceLookAtCamera;
    }
  }

  /// Small line under the instruction: samples or movement count.
  String? _detail(AppLocalizations l10n) {
    if (_success) return null;
    if (widget.isEnroll && _flow.samplesTotal > 0 && _running) {
      return l10n.faceSamples(_flow.samplesTaken, _flow.samplesTotal);
    }
    if (!widget.isEnroll && _flow.phase == FacePhase.liveness) {
      return l10n.faceMovement(
        _flow.challengeNumber,
        FaceFlowController.movementsPerAttempt,
      );
    }
    return null;
  }

  /// The avatar shows the movement while one is asked for.
  bool get _showGuide =>
      !_success &&
      _error == null &&
      (_flow.phase == FacePhase.posing ||
          _flow.phase == FacePhase.liveness ||
          _flow.phase == FacePhase.capturing);

  /// What the detector sees right now: faces, left/right and up/down
  /// angle. Lets a person (and us) tell "not detected" from "not turned
  /// far enough".
  String _readout() {
    final faces = _flow.lastFaces ?? 0;
    final yaw = _flow.lastYaw, pitch = _flow.lastPitch;
    if (faces != 1 || yaw == null || pitch == null) return '👤 $faces';
    return '👤 1 · ↔ ${yaw.round()}° · ↕ ${pitch.round()}°';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final showIntro = widget.isEnroll && !_consented;
    return Theme(
      data: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: theme.colorScheme.primary,
        fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          title: Text(widget.isEnroll ? l10n.faceEnrollTitle : l10n.faceTitle),
          automaticallyImplyLeading: false,
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: showIntro ? _intro(l10n) : _cameraCircle(context),
                ),
                const SizedBox(height: 16),
                if (showIntro) ...[
                  if (_flow.phase == FacePhase.starting && _error == null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.faceStarting,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  if (_error != null) ...[
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                    TextButton(
                      key: const Key('faceStartRetry'),
                      onPressed: _boot,
                      child: Text(l10n.faceStartRetry),
                    ),
                  ],
                  const SizedBox(height: 8),
                  FilledButton(
                    key: const Key('faceConsentAgree'),
                    onPressed: _flow.phase == FacePhase.ready ? _enroll : null,
                    child: Text(l10n.faceConsentAgree),
                  ),
                ] else ...[
                  if (_showGuide)
                    Center(
                      child: FaceAvatar(
                        key: const Key('faceAvatarGuide'),
                        motion: AvatarMotion.forStep(
                          phase: _flow.phase,
                          pose: _flow.targetPose,
                          anySide: _flow.anySide,
                          challenge: _flow.challengeKind,
                        ),
                      ),
                    ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      _error ?? _instruction(l10n),
                      key: ValueKey(_error ?? _instruction(l10n)),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: _error != null ? Colors.redAccent : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _detail(l10n) ?? '',
                    key: const Key('faceInstruction'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white70,
                    ),
                  ),
                  if (_running && !_success)
                    Text(
                      _readout(),
                      key: const Key('faceReadout'),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white38,
                      ),
                    ),
                ],
                if (widget.isEnroll &&
                    _consented &&
                    !_running &&
                    _error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton(
                      key: const Key('faceEnrollRetry'),
                      onPressed: _enroll,
                      child: Text(l10n.faceConsentAgree),
                    ),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  key: const Key('faceCancel'),
                  onPressed: () => _pop(),
                  child: Text(l10n.faceCancel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _intro(AppLocalizations l10n) {
    final style = Theme.of(context).textTheme;
    return ListView(
      children: [
        // A head acting out each step, so nobody has to read first.
        Center(
          child: FaceAvatar.demo(
            key: const Key('faceAvatarDemo'),
            captions: [
              l10n.faceDemoStraight,
              l10n.faceDemoSide,
              l10n.faceDemoOther,
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          l10n.faceEnrollTitle,
          textAlign: TextAlign.center,
          style: style.headlineSmall?.copyWith(color: Colors.white),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.faceEnrollTips,
          textAlign: TextAlign.center,
          style: style.bodyLarge?.copyWith(color: Colors.white),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.faceConsentBody,
          textAlign: TextAlign.center,
          style: style.bodyMedium?.copyWith(color: Colors.white70),
        ),
      ],
    );
  }

  Widget _cameraCircle(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(
      builder: (context, box) {
        final side = (box.biggest.shortestSide).clamp(0.0, 340.0);
        final inner = side * 0.82;
        final direction = _flow.phase == FacePhase.posing
            ? _flow.targetPose
            : null;
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, _) => CustomPaint(
                    size: Size.square(side),
                    painter: FaceRingPainter(
                      progress: _success
                          ? 1
                          : widget.isEnroll
                          ? _flow.progress
                          : 0,
                      direction: direction,
                      pulse: _pulse.value,
                      idle: Colors.white24,
                      done: const Color(0xFF34C759),
                      accent: accent,
                    ),
                  ),
                ),
                ClipOval(
                  child: SizedBox.square(
                    dimension: inner,
                    child: ColoredBox(
                      color: Colors.black,
                      child: _flow.phase == FacePhase.starting
                          ? const Center(child: CircularProgressIndicator())
                          : _flow.camera.preview(),
                    ),
                  ),
                ),
                if (_success)
                  SizedBox.square(
                    dimension: inner * 0.7,
                    child: Lottie.asset(
                      'assets/lottie/face_check_done.json',
                      repeat: false,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.check_circle,
                        color: Color(0xFF34C759),
                        size: 96,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The photo/screen error with the last "real face" score, so a wrong
/// rejection can be reported with a number to tune by.
String spoofMessage(String base, double? score) =>
    score == null ? base : '$base (${(score * 100).round()}%)';
