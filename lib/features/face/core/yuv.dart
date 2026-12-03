import 'dart:typed_data';

class RgbImage {
  final Uint8List rgb;
  final int width;
  final int height;
  const RgbImage(this.rgb, this.width, this.height);
}

/// Android camera NV21 frame -> upright interleaved RGB. [rotation] is the
/// clockwise rotation (0/90/180/270) that makes the frame upright — the
/// same value given to ML Kit, so its landmark coordinates line up.
RgbImage nv21ToRgbUpright(Uint8List nv21, int width, int height, int rotation) {
  final ySize = width * height;
  if (nv21.length < ySize + ySize ~/ 2) {
    throw ArgumentError('buffer too small for ${width}x$height NV21');
  }
  if (rotation % 90 != 0) throw ArgumentError('rotation must be 0/90/180/270');
  final rot = ((rotation % 360) + 360) % 360;
  final outW = (rot == 90 || rot == 270) ? height : width;
  final outH = (rot == 90 || rot == 270) ? width : height;
  final out = Uint8List(outW * outH * 3);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final yy = nv21[y * width + x];
      final uvIndex = ySize + (y >> 1) * width + (x & ~1);
      final v = nv21[uvIndex] - 128;
      final u = nv21[uvIndex + 1] - 128;
      final r = (yy + 1.402 * v).round().clamp(0, 255);
      final g = (yy - 0.344136 * u - 0.714136 * v).round().clamp(0, 255);
      final b = (yy + 1.772 * u).round().clamp(0, 255);
      int ox, oy;
      switch (rot) {
        case 90:
          ox = height - 1 - y;
          oy = x;
        case 180:
          ox = width - 1 - x;
          oy = height - 1 - y;
        case 270:
          ox = y;
          oy = width - 1 - x;
        default:
          ox = x;
          oy = y;
      }
      final o = (oy * outW + ox) * 3;
      out[o] = r;
      out[o + 1] = g;
      out[o + 2] = b;
    }
  }
  return RgbImage(out, outW, outH);
}
