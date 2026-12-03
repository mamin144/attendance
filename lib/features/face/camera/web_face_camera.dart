import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../core/face_math.dart';
import '../core/face_pipeline.dart';
import '../core/landmarks.dart';
import '../core/liveness.dart';
import 'face_camera.dart';

const _modelAsset = 'assets/models/face_recognition_sface_2021dec.onnx';
const _viewType = 'attendance-face-camera';

@JS('attendanceFace')
external _Engine? get _engine;

extension type _Engine._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> init(JSString modelUrl);
  external JSPromise<JSAny?> startCamera(web.HTMLVideoElement video);
  external void stopCamera();
  external _Detection? detect(JSNumber nowMs);
  external _Frame? grabFrame();
  external JSPromise<JSFloat32Array> embed(JSFloat32Array input);
}

extension type _Detection._(JSObject _) implements JSObject {
  external int get faces;
  external JSArray<JSArray<JSNumber>>? get eyes;
  external JSArray<JSNumber>? get nose;
  external JSArray<JSArray<JSNumber>>? get mouth;
  external double? get blinkLeft;
  external double? get blinkRight;
}

extension type _Frame._(JSObject _) implements JSObject {
  external int get width;
  external int get height;
  external JSUint8ClampedArray get rgba;
}

FacePoint _pt(JSArray<JSNumber> a) =>
    FacePoint(a.toDart[0].toDartDouble, a.toDart[1].toDartDouble);

class _WebRunner implements FaceModelRunner {
  @override
  Future<Float32List> run(Float32List input) async =>
      (await _engine!.embed(input.toJS).toDart).toDart;
}

/// Lazily loads web/face/face_engine.mjs once per page.
Future<void> _loadEngine() async {
  if (_engine != null) return;
  final ready = Completer<void>();
  void onReady(web.Event _) {
    if (!ready.isCompleted) ready.complete();
  }

  final listener = onReady.toJS;
  web.window.addEventListener('attendanceFaceReady', listener);
  final script = web.HTMLScriptElement()
    ..type = 'module'
    ..src = 'face/face_engine.mjs';
  script.onerror = ((web.Event _) {
    if (!ready.isCompleted) {
      ready.completeError(StateError('face engine failed to load'));
    }
  }).toJS;
  web.document.head!.append(script);
  try {
    await ready.future.timeout(const Duration(seconds: 30));
  } finally {
    web.window.removeEventListener('attendanceFaceReady', listener);
  }
}

bool _registered = false;
web.HTMLVideoElement? _video;

class WebFaceCamera implements FaceCamera {
  final _runner = _WebRunner();
  final _clock = Stopwatch()..start();

  @override
  Future<void> start() async {
    await _loadEngine();
    final video = _video ??= web.HTMLVideoElement()
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.objectFit = 'cover'
      ..style.transform = 'scaleX(-1)';
    if (!_registered) {
      ui_web.platformViewRegistry.registerViewFactory(
        _viewType,
        (int _) => _video!,
      );
      _registered = true;
    }
    final url = ui_web.assetManager.getAssetUrl(_modelAsset);
    await _engine!.init(url.toJS).toDart;
    await _engine!.startCamera(video).toDart;
  }

  @override
  Widget preview() => const HtmlElementView(viewType: _viewType);

  @override
  FaceObservation? observe() {
    final d = _engine?.detect(_clock.elapsedMilliseconds.toDouble().toJS);
    if (d == null) return null;
    final now = _clock.elapsedMilliseconds;
    if (d.faces != 1 || d.eyes == null || d.nose == null || d.mouth == null) {
      return FaceObservation(
        FaceFrame(
          faceCount: d.faces,
          leftEyeOpen: 0,
          rightEyeOpen: 0,
          yawDegrees: 0,
          atMs: now,
        ),
        null,
      );
    }
    final points = fivePoints(
      eyes: d.eyes!.toDart.map(_pt).toList(),
      nose: _pt(d.nose!),
      mouthCorners: d.mouth!.toDart.map(_pt).toList(),
    );
    return FaceObservation(
      FaceFrame(
        faceCount: 1,
        leftEyeOpen: 1 - (d.blinkLeft ?? 0),
        rightEyeOpen: 1 - (d.blinkRight ?? 0),
        yawDegrees: estimateYawDegrees(points),
        atMs: now,
      ),
      points,
    );
  }

  @override
  Future<List<double>> embedCurrent(List<FacePoint> points) async {
    final f = _engine!.grabFrame();
    if (f == null) throw StateError('no camera frame');
    final rgba = Uint8List.view(f.rgba.toDart.buffer);
    return embedFace(
      rgb: rgbaToRgb(rgba),
      width: f.width,
      height: f.height,
      points: points,
      runner: _runner,
    );
  }

  @override
  Future<void> stop() async => _engine?.stopCamera();
}

FaceCamera createFaceCamera() => WebFaceCamera();
