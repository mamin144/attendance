// On-device face engine for the web/iPhone (PWA) build.
//
// Everything runs in the browser; nothing is uploaded. Libraries and
// models are self-hosted under web/face/vendor (no CDN):
//   - MediaPipe Face Landmarker (Apache-2.0): face count, landmarks,
//     eye-blink blendshapes.
//   - onnxruntime-web (MIT): runs the SFace recognizer (Apache-2.0) and
//     the MiniFASNet anti-spoofing models (Apache-2.0).
// Dart (lib/features/face/web/web_face_engine.dart) drives it through
// window.attendanceFace; alignment and the SFace tensor are built in
// Dart so every platform shares the same preprocessing.

import { FaceLandmarker, FilesetResolver } from './vendor/mediapipe/vision_bundle.mjs';
// onnxruntime-web 1.17.3, wasm core without threads: newer builds ask
// for more memory than iPhone Safari gives (RangeError: Out of memory).
import * as ort from './vendor/ort/ort.wasm-core.min.mjs';

const base = new URL('.', import.meta.url).href;

let landmarker = null;
let session = null;
let fasV2 = null;
let fasV1se = null;
let video = null;
let stream = null;
let canvas = null;

// MediaPipe mesh indices: eye corners, nose tip, mouth corners.
// Eye centres come from the corners, not the irises: the irises follow
// the gaze, so a person who turns their head while still looking at the
// screen would hardly register a turn.
const EYE_A = [33, 133];
const EYE_B = [362, 263];
const NOSE = 1;
// Outer face edges (cheek/ear line) for the head turn.
const EDGE_A = 234;
const EDGE_B = 454;
const MOUTH_A = 61;
const MOUTH_B = 291;

// One load at a time: a warm-up started on the attendance page and the
// face screen's own start share it instead of loading the models twice.
let initPromise = null;

function init(modelUrl, fasV2Url, fasV1seUrl) {
  initPromise ??= loadModels(modelUrl, fasV2Url, fasV1seUrl).catch((e) => {
    initPromise = null;
    throw e;
  });
  return initPromise;
}

async function loadModels(modelUrl, fasV2Url, fasV1seUrl) {
  if (!landmarker) {
    const fileset = await FilesetResolver.forVisionTasks(`${base}vendor/mediapipe`);
    landmarker = await FaceLandmarker.createFromOptions(fileset, {
      baseOptions: { modelAssetPath: `${base}vendor/mediapipe/face_landmarker.task` },
      runningMode: 'VIDEO',
      numFaces: 2,
      outputFaceBlendshapes: true,
    });
  }
  if (!session) {
    ort.env.wasm.wasmPaths = `${base}vendor/ort/`;
    // Single thread: no cross-origin isolation needed, least memory.
    ort.env.wasm.numThreads = 1;
    ort.env.wasm.proxy = false;
    session = await ort.InferenceSession.create(modelUrl, {
      executionProviders: ['wasm'],
    });
  }
  if (!fasV2) {
    fasV2 = await ort.InferenceSession.create(fasV2Url, { executionProviders: ['wasm'] });
    fasV1se = await ort.InferenceSession.create(fasV1seUrl, { executionProviders: ['wasm'] });
  }
}

/// Starts the front camera into a <video> the Dart side created. Each
/// screen has its own <video>; stopping one never touches another (the
/// next screen may already be starting while the last one closes).
async function startCamera(videoEl) {
  const s = await navigator.mediaDevices.getUserMedia({
    video: { facingMode: 'user', width: { ideal: 640 }, height: { ideal: 480 } },
    audio: false,
  });
  videoEl._faceStream = s;
  videoEl.muted = true;
  videoEl.playsInline = true;
  videoEl.setAttribute('playsinline', '');
  videoEl.setAttribute('autoplay', '');
  videoEl.srcObject = s;
  await videoEl.play();
  video = videoEl;
  stream = s;
}

function stopCamera(videoEl) {
  const el = videoEl ?? video;
  if (!el) return;
  el._faceStream?.getTracks().forEach((t) => t.stop());
  el._faceStream = null;
  el.srcObject = null;
  if (el === video) {
    video = null;
    stream = null;
  }
}

function blend(categories, name) {
  const c = categories.find((x) => x.categoryName === name);
  return c ? c.score : 0;
}

/// One detector pass on the current video frame. Points are pixels of
/// the raw (unmirrored) frame.
let lastMs = -1;

function detect(nowMs) {
  if (!landmarker || !video || video.readyState < 2) return null;
  const w = video.videoWidth;
  const h = video.videoHeight;
  if (!w || !h) return null;
  // MediaPipe refuses a timestamp that does not move forward.
  const t = Math.max(nowMs, lastMs + 1);
  lastMs = t;
  let r;
  try {
    r = landmarker.detectForVideo(video, t);
  } catch (e) {
    console.warn('face detect failed', e);
    return null;
  }
  const faces = r.faceLandmarks?.length ?? 0;
  const out = { faces, width: w, height: h };
  if (faces >= 1) {
    const lm = r.faceLandmarks[0];
    const px = (i) => [lm[i].x * w, lm[i].y * h];
    const mid = ([a, b]) => {
      const p = px(a), q = px(b);
      return [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2];
    };
    out.eyes = [mid(EYE_A), mid(EYE_B)];
    out.nose = px(NOSE);
    out.mouth = [px(MOUTH_A), px(MOUTH_B)];
    // Face box from the whole mesh (MiniFASNet crops around it).
    let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
    for (const p of lm) {
      x1 = Math.min(x1, p.x); y1 = Math.min(y1, p.y);
      x2 = Math.max(x2, p.x); y2 = Math.max(y2, p.y);
    }
    out.box = [x1 * w, y1 * h, (x2 - x1) * w, (y2 - y1) * h];
    // Head turn from where the nose sits between the two face edges:
    // about tan(yaw), and far more sensitive than the eyes. Positive =
    // nose toward image-right = the subject's own left.
    const a = lm[EDGE_A].x * w, b = lm[EDGE_B].x * w, n = lm[NOSE].x * w;
    const half = Math.abs(b - a) / 2;
    if (half > 1) {
      out.yaw = Math.atan((n - (a + b) / 2) / half) * 180 / Math.PI;
    }
    const bs = r.faceBlendshapes?.[0]?.categories ?? [];
    // Eye closure from two sources, whichever sees more of it: the
    // blink blendshapes (often weak on phones) and the lid gap over the
    // eye width (eye aspect ratio, ~0.3 open, ~0.1 shut).
    const shut = (up, down, a, b) => {
      const [ux, uy] = px(up), [dx, dy] = px(down);
      const [ax, ay] = px(a), [bx, by] = px(b);
      const width = Math.hypot(bx - ax, by - ay);
      if (width < 1) return 0;
      const ear = Math.hypot(dx - ux, dy - uy) / width;
      return Math.min(1, Math.max(0, 1 - ear / 0.3));
    };
    // Mesh 159/145 lids of the eye at 33-133; 386/374 of the one at 362-263.
    const shutA = shut(159, 145, 33, 133);
    const shutB = shut(386, 374, 362, 263);
    out.blinkLeft = Math.max(blend(bs, 'eyeBlinkLeft'), shutB);
    out.blinkRight = Math.max(blend(bs, 'eyeBlinkRight'), shutA);
  }
  return out;
}

/// RGBA bytes of the current raw frame (for the Dart alignment step).
function grabFrame() {
  if (!video || video.readyState < 2) return null;
  const w = video.videoWidth;
  const h = video.videoHeight;
  canvas ??= document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  ctx.drawImage(video, 0, 0, w, h);
  return { width: w, height: h, rgba: ctx.getImageData(0, 0, w, h).data };
}

/// Runs SFace on a 1x3x112x112 Float32Array; returns the 128 values.
async function embed(tensorData) {
  const input = new ort.Tensor('float32', tensorData, [1, 3, 112, 112]);
  const feeds = { [session.inputNames[0]]: input };
  const res = await session.run(feeds);
  return res[session.outputNames[0]].data;
}

/// Runs a MiniFASNet ('v2' or 'v1se') on a 1x3x80x80 Float32Array;
/// returns its 3 logits.
async function antiSpoof(which, tensorData) {
  const s = which === 'v2' ? fasV2 : fasV1se;
  const input = new ort.Tensor('float32', tensorData, [1, 3, 80, 80]);
  const res = await s.run({ [s.inputNames[0]]: input });
  return res[s.outputNames[0]].data;
}

window.attendanceFace = { init, startCamera, stopCamera, detect, grabFrame, embed, antiSpoof };
window.dispatchEvent(new Event('attendanceFaceReady'));
