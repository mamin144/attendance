import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../core/face_math.dart';
import '../core/face_pipeline.dart';
import '../core/landmarks.dart';
import '../core/liveness.dart';
import '../core/yuv.dart';
import 'face_camera.dart';

const _modelAsset = 'assets/models/face_recognition_sface_2021dec.onnx';

class _OrtRunner implements FaceModelRunner {
  _OrtRunner(this.session);
  final OrtSession session;

  @override
  Future<Float32List> run(Float32List input) async {
    final t = await OrtValue.fromList(input, [1, 3, 112, 112]);
    try {
      final out = await session.run({session.inputNames.first: t});
      final v = out[session.outputNames.first]!;
      final list = await v.asFlattenedList();
      for (final o in out.values) {
        await o.dispose();
      }
      return Float32List.fromList([
        for (final x in list) (x as num).toDouble(),
      ]);
    } finally {
      await t.dispose();
    }
  }
}

/// Android: `camera` image stream (NV21) -> ML Kit face detection
/// (classification for eyes, contours for the nose tip) -> shared Dart
/// alignment -> SFace through ONNX Runtime.
class AndroidFaceCamera implements FaceCamera {
  CameraController? _controller;
  FaceDetector? _detector;
  OrtSession? _session;
  _OrtRunner? _runner;
  final _clock = Stopwatch()..start();

  CameraImage? _lastImage;
  int _rotation = 0;
  FaceObservation? _lastObs;
  bool _detecting = false;

  @override
  Future<void> start() async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Face camera: Android and web only for now');
    }
    _session ??= await OnnxRuntime().createSessionFromAsset(_modelAsset);
    _runner ??= _OrtRunner(_session!);
    _detector ??= FaceDetector(
      options: FaceDetectorOptions(
        enableClassification: true,
        enableContours: true,
        enableLandmarks: true,
        performanceMode: FaceDetectorMode.fast,
        minFaceSize: 0.2,
      ),
    );
    final cams = await availableCameras();
    final front = cams.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.front,
      orElse: () => cams.first,
    );
    _rotation = front.sensorOrientation;
    final c = CameraController(
      front,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    await c.initialize();
    _controller = c;
    await c.startImageStream(_onImage);
  }

  void _onImage(CameraImage image) {
    _lastImage = image;
    if (_detecting) return;
    _detecting = true;
    _detect(image).whenComplete(() => _detecting = false);
  }

  Future<void> _detect(CameraImage image) async {
    final input = InputImage.fromBytes(
      bytes: image.planes.first.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation:
            InputImageRotationValue.fromRawValue(_rotation) ??
            InputImageRotation.rotation0deg,
        format: InputImageFormat.nv21,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
    final faces = await _detector!.processImage(input);
    final now = _clock.elapsedMilliseconds;
    if (faces.length != 1) {
      _lastObs = FaceObservation(
        FaceFrame(
          faceCount: faces.length,
          leftEyeOpen: 0,
          rightEyeOpen: 0,
          yawDegrees: 0,
          atMs: now,
        ),
        null,
      );
      return;
    }
    final f = faces.first;
    final points = _points(f);
    _lastObs = FaceObservation(
      FaceFrame(
        faceCount: 1,
        leftEyeOpen: f.leftEyeOpenProbability ?? 0,
        rightEyeOpen: f.rightEyeOpenProbability ?? 0,
        yawDegrees: points == null ? 0 : estimateYawDegrees(points),
        atMs: now,
      ),
      points,
    );
  }

  List<FacePoint>? _points(Face f) {
    FacePoint? lm(FaceLandmarkType t) {
      final p = f.landmarks[t]?.position;
      return p == null ? null : FacePoint(p.x.toDouble(), p.y.toDouble());
    }

    final le = lm(FaceLandmarkType.leftEye);
    final re = lm(FaceLandmarkType.rightEye);
    final lmo = lm(FaceLandmarkType.leftMouth);
    final rmo = lm(FaceLandmarkType.rightMouth);
    // Nose tip = last point of the nose-bridge contour (the web build
    // uses the mesh nose tip; landmark noseBase sits lower).
    final bridge = f.contours[FaceContourType.noseBridge]?.points;
    if (le == null || re == null || lmo == null || rmo == null) return null;
    if (bridge == null || bridge.isEmpty) return null;
    final tip = FacePoint(bridge.last.x.toDouble(), bridge.last.y.toDouble());
    return fivePoints(eyes: [le, re], nose: tip, mouthCorners: [lmo, rmo]);
  }

  @override
  Widget preview() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    return CameraPreview(c);
  }

  @override
  FaceObservation? observe() => _lastObs;

  @override
  Future<List<double>> embedCurrent(List<FacePoint> points) async {
    final img = _lastImage;
    if (img == null) throw StateError('no camera frame');
    final p = img.planes.first;
    final rgb = await compute(_toRgb, (
      Uint8List.fromList(p.bytes),
      img.width,
      img.height,
      _rotation,
    ));
    return embedFace(
      rgb: rgb.rgb,
      width: rgb.width,
      height: rgb.height,
      points: points,
      runner: _runner!,
    );
  }

  @override
  Future<void> stop() async {
    final c = _controller;
    _controller = null;
    if (c != null) {
      if (c.value.isStreamingImages) await c.stopImageStream();
      await c.dispose();
    }
    await _detector?.close();
    _detector = null;
    await _session?.close();
    _session = null;
    _runner = null;
  }
}

RgbImage _toRgb((Uint8List, int, int, int) a) =>
    nv21ToRgbUpright(a.$1, a.$2, a.$3, a.$4);

FaceCamera createFaceCamera() => AndroidFaceCamera();
