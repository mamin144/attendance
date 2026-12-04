# Third-party files (self-hosted, no CDN)

| Path | Package | Version | License |
|---|---|---|---|
| `mediapipe/vision_bundle.mjs`, `vision_wasm_internal.*` | @mediapipe/tasks-vision | 1.2.3 | Apache-2.0 |
| `mediapipe/face_landmarker.task` | MediaPipe Face Landmarker (float16/1) | 1 | Apache-2.0 |
| `ort/ort.wasm-core.min.mjs`, `ort-wasm-simd.wasm`, `ort-wasm.wasm` | onnxruntime-web | 1.17.3 (pinned: newer builds run out of memory on iPhone Safari, microsoft/onnxruntime#22086) | MIT |

The SFace recognizer (`assets/models/face_recognition_sface_2021dec.onnx`)
comes from OpenCV Zoo under Apache-2.0 (`assets/models/SFACE_LICENSE`).

The anti-spoofing models (`assets/models/minifasnet_v2.onnx`,
`assets/models/minifasnet_v1se.onnx`) are MiniFASNet from
minivision-ai/Silent-Face-Anti-Spoofing under Apache-2.0
(`assets/models/MINIFASNET_LICENSE`), ONNX export from
huggingface.co/yakhyo/uniface-weights.
sha256 v2 b32929adc2d9c34b9486f8c4c7bc97c1b69bc0ea9befefc380e4faae4e463907,
v1se ebab7f90c7833fbccd46d3a555410e78d969db5438e169b6524be444862b3676.
