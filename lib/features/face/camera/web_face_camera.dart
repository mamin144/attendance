import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../core/antispoof.dart';
import '../core/face_math.dart';
import '../core/face_pipeline.dart';
import '../core/landmarks.dart';
import '../core/liveness.dart';
import 'face_camera.dart';

const _modelAsset = 'assets/models/face_recognition_sface_2021dec.onnx';
const _fasV2Asset = 'assets/models/minifasnet_v2.onnx';
const _fasV1seAsset = 'assets/models/minifasnet_v1se.onnx';
const _viewType = 'attendance-face-camera';

@JS('attendanceFace')
external _Engine? get _engine;

extension type _Engine._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> init(
    JSString modelUrl,
    JSString fasV2Url,
    JSString fasV1seUrl,
  );
  external JSPromise<JSAny?> startCamera(web.HTMLVideoElement video);
  external void stopCamera(web.HTMLVideoElement video);
  external _Detection? detect(JSNumber nowMs);
  external _Frame? grabFrame();
  external JSPromise<JSFloat32Array> embed(JSFloat32Array input);
  external JSPromise<JSFloat32Array> antiSpoof(
    JSString which,
    JSFloat32Array input,
  );
}

extension type _Detection._(JSObject _) implements JSObject {
  external int get faces;
  external int get width;
  external int get height;
  external JSArray<JSArray<JSNumber>>? get eyes;
  external JSArray<JSNumber>? get nose;
  external JSArray<JSArray<JSNumber>>? get mouth;
  external JSArray<JSNumber>? get box;
  external double? get blinkLeft;
  external double? get blinkRight;
  external double? get yaw;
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

class _WebAntiSpoof implements FaceModelRunner {
  const _WebAntiSpoof(this.which);
  final String which;

  @override
  Future<Float32List> run(Float32List input) async =>
      (await _engine!.antiSpoof(which.toJS, input.toJS).toDart).toDart;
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

int _cameraCount = 0;

Future<void> _initModels() async {
  String url(String a) => ui_web.assetManager.getAssetUrl(a);
  await _engine!
      .init(
        url(_modelAsset).toJS,
        url(_fasV2Asset).toJS,
        url(_fasV1seAsset).toJS,
      )
      .toDart;
}

/// Loads the face models in the background (no camera), so the face
/// screen opens ready instead of loading for seconds after the tap.
Future<void> warmUpFaceEngine() async {
  try {
    await _loadEngine();
    await _initModels();
  } catch (_) {
    // The face screen loads (and reports) again when it opens.
  }
}

class WebFaceCamera implements FaceCamera {
  final _runner = _WebRunner();
  final _clock = Stopwatch()..start();

  /// Each screen gets its own <video> and platform view: a shared one
  /// went black when the next screen opened while the last one closed.
  final _id = '$_viewType-${_cameraCount++}';
  web.HTMLVideoElement? _video;
  bool _registered = false;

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
        _id,
        (int _) => video,
      );
      _registered = true;
    }
    // Camera first, so the browser asks for permission right away and a
    // camera problem is told apart from a model-loading problem.
    await _engine!.startCamera(video).toDart;
    try {
      await _initModels();
    } catch (_) {
      _engine?.stopCamera(video);
      rethrow;
    }
  }

  @override
  Widget preview() => HtmlElementView(viewType: _id);

  @override
  FaceObservation? observe() {
    final d = _engine?.detect(_clock.elapsedMilliseconds.toDouble().toJS);
    if (d == null) return null;
    final now = _clock.elapsedMilliseconds;
    final b = d.box?.toDart;
    if (d.faces != 1 ||
        d.eyes == null ||
        d.nose == null ||
        d.mouth == null ||
        b == null ||
        b.length != 4) {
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
        yawDegrees: d.yaw ?? estimateYawDegrees(points),
        atMs: now,
      ),
      points,
      FaceBox(
        left: b[0].toDartDouble,
        top: b[1].toDartDouble,
        width: b[2].toDartDouble,
        height: b[3].toDartDouble,
      ),
      d.width,
      d.height,
    );
  }

  @override
  Future<FaceCapture> captureCurrent(FaceObservation obs) async {
    final points = obs.points;
    final box = obs.box;
    if (points == null || box == null) throw StateError('no single face');
    final f = _engine!.grabFrame();
    if (f == null) throw StateError('no camera frame');
    final rgb = rgbaToRgb(Uint8List.view(f.rgba.toDart.buffer));
    final embedding = await embedFace(
      rgb: rgb,
      width: f.width,
      height: f.height,
      points: points,
      runner: _runner,
    );
    final real = await antiSpoofScore(
      rgb: rgb,
      width: f.width,
      height: f.height,
      box: box,
      v2: const _WebAntiSpoof('v2'),
      v1se: const _WebAntiSpoof('v1se'),
    );
    return FaceCapture(embedding: embedding, realScore: real);
  }

  @override
  Future<void> stop() async {
    final v = _video;
    if (v != null) _engine?.stopCamera(v);
  }
}

FaceCamera createFaceCamera() => WebFaceCamera();
