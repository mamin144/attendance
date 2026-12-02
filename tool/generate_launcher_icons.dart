/// Deterministic launcher-icon generator — "Industrial Precision" identity.
///
/// One analytic rasterizer produces every launcher asset from the same
/// composition (no manual pixel edits, no AI imagery):
///
///   * Android legacy `ic_launcher.png`       (dark tile, rounded corners)
///   * Android legacy `ic_launcher_round.png` (circle-masked tile)
///   * Android adaptive `ic_launcher_foreground.png` (mark inside the v26
///     mask-safe zone on a transparent canvas; background comes from the
///     `ic_launcher_background` color resource)
///   * iOS `Icon-App-*` full set (full-bleed square, fully opaque)
///
/// Tokens (all from `lib/core/theme/app_colors.dart` — "Industrial
/// Precision"):
///   tile  = darkSurface  #101A2C
///   ring  = primary      #165DFF     notch = accent #00A6A6
///   check = white        #FFFFFF
///
/// Run from the repo root:  `dart run tool/generate_launcher_icons.dart`
///
/// 1024-grid composition (analytic coverage, 3×3 supersampled edges):
///   * clock ring — donut, outer r=310 / inner r=214, centred
///   * teal notch — the ±18° arc at 12 o'clock (the subtle time symbol)
///   * check      — two capsules: (386,522)→(474,610)→(664,424), 92 thick
/// Mark half-extent 310; adaptive renders at scale 0.98 → max extent
/// ≈304 < 313 safe-zone radius (0.3055 × 1024) — never clipped by masks.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

const int grid = 1024;
const int ss = 2048; // supersampled master raster

const int tileHex = 0x101A2C; // AppColors.darkSurface
const int ringHex = 0x165DFF; // AppColors.primary
const int tickHex = 0x00A6A6; // AppColors.accent
const int checkHex = 0xFFFFFF; //_white

// Composition constants (1024-space).
const double ringOuter = 310, ringInner = 214;
const double segHalf = 46; // capsule half-thickness (92-wide strokes)
const double aX = 386, aY = 522; // long arm start
const double bX = 474, bY = 610; // elbow
const double cX = 664, cY = 424; // short arm end
const double tealArcCos = 0.95106; // cos(18°): ±18° arc around 12 o'clock

void main() {
  final root = Directory.current.path;

  final legacyTile = _render(adaptive: false);
  final legacyRound = _render(adaptive: false, round: true);
  final foreground = _render(adaptive: true);
  final iosTile = _render(adaptive: false, iosSquare: true);

  final res = '$root/android/app/src/main/res';
  final iosIcons = '$root/ios/Runner/Assets.xcassets/AppIcon.appiconset';

  // Densities: legacy is 48dp-based, adaptive foreground is 108dp-based.
  const legacy = <String, int>{
    'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192,
  };
  const adaptive = <String, int>{
    'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432,
  };

  legacy.forEach((dpi, size) {
    _write('$res/mipmap-$dpi/ic_launcher.png', legacyTile, size);
    _write('$res/mipmap-$dpi/ic_launcher_round.png', legacyRound, size);
  });
  adaptive.forEach((dpi, size) {
    _write('$res/mipmap-$dpi/ic_launcher_foreground.png', foreground, size);
  });

  const iosSizes = <String, int>{
    'Icon-App-1024x1024@1x.png': 1024,
    'Icon-App-20x20@1x.png': 20,
    'Icon-App-20x20@2x.png': 40,
    'Icon-App-20x20@3x.png': 60,
    'Icon-App-29x29@1x.png': 29,
    'Icon-App-29x29@2x.png': 58,
    'Icon-App-29x29@3x.png': 87,
    'Icon-App-40x40@1x.png': 40,
    'Icon-App-40x40@2x.png': 80,
    'Icon-App-40x40@3x.png': 120,
    'Icon-App-60x60@2x.png': 120,
    'Icon-App-60x60@3x.png': 180,
    'Icon-App-76x76@1x.png': 76,
    'Icon-App-76x76@2x.png': 152,
    'Icon-App-83.5x83.5@2x.png': 167,
  };
  iosSizes.forEach((name, size) {
    _write('$iosIcons/$name', iosTile, size);
  });

  // ignore: avoid_print
  print('launcher icons regenerated: '
      '${legacy.length * 2 + adaptive.length} Android + ${iosSizes.length} iOS files');
}

void _write(String path, Uint8List master, int size) {
  final masterImage = img.Image.fromBytes(
    width: ss,
    height: ss,
    bytes: master.buffer,
    numChannels: 4,
  );
  final out = img.copyResize(
    masterImage,
    width: size,
    height: size,
    interpolation: img.Interpolation.average,
  );
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(img.encodePng(out));
}

/// Rasterizes the composition into a straight-alpha RGBA byte buffer.
///
/// `adaptive`    — transparent background, mark scaled 0.98 to sit inside
///                 Android's v26 mask-safe zone.
/// `round`       — circle mask instead of the rounded-corner tile.
/// `iosSquare`   — zero corner radius (iOS full-bleed, fully opaque).
Uint8List _render({
  required bool adaptive,
  bool round = false,
  bool iosSquare = false,
}) {
  final buf = Uint8List(ss * ss * 4);

  final double scale = adaptive ? 0.98 : 1.0;
  final double k = ss / grid; // 1024-unit → raster
  final double sK = k * scale;
  final double scX = (ss - grid * scale * k) / 2; // recentre on canvas

  final corner = iosSquare ? 0.0 : 176.0 * k;

  // Capsule endpoints in raster space.
  final ax = scX + aX * sK, ay = scX + aY * sK;
  final bx = scX + bX * sK, by = scX + bY * sK;
  final cx2 = scX + cX * sK, cy2 = scX + cY * sK;
  final half = segHalf * sK;
  final rO = ringOuter * sK, rI = ringInner * sK;
  final ccx = scX + 512 * sK, ccy = scX + 512 * sK;

  final tileR = _r(tileHex), tileG = _g(tileHex), tileB = _b(tileHex);
  final ringR = _r(ringHex), ringG = _g(ringHex), ringB = _b(ringHex);
  final tickR = _r(tickHex), tickG = _g(tickHex), tickB = _b(tickHex);
  final chr = _r(checkHex), chg = _g(checkHex), chb = _b(checkHex);

  var i = 0;
  for (var y = 0; y < ss; y++) {
    for (var x = 0; x < ss; x++) {
      // 3×3 supersample coverage → anti-aliased edges.
      var covBg = 0, covRing = 0, covTick = 0, covCheck = 0;
      for (var sy = 0; sy < 3; sy++) {
        final fy = y + (sy + 0.5) / 3;
        for (var sx = 0; sx < 3; sx++) {
          final fx = x + (sx + 0.5) / 3;

          if (!adaptive && _insideTile(fx, fy, ss, round, corner)) covBg++;

          final dx = fx - ccx, dy = fy - ccy;
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist <= rO && dist >= rI) {
            covRing++;
            if (dy < 0 && -dy / dist >= tealArcCos) covTick++;
          }

          if (_dSeg(fx, fy, ax, ay, bx, by) <= half ||
              _dSeg(fx, fy, bx, by, cx2, cy2) <= half) {
            covCheck++;
          }
        }
      }

      // Base layer (tile for legacy/round/legacy-iOS, transparent for
      // adaptive); alpha proportional to coverage → AA tile edges.
      if (covBg > 0) {
        buf[i] = tileR;
        buf[i + 1] = tileG;
        buf[i + 2] = tileB;
        buf[i + 3] = covBg * 255 ~/ 9;
      }

      // Artwork layers, source-over in paint order.
      _over(buf, i, ringR, ringG, ringB, covRing * 255 ~/ 9);
      _over(buf, i, tickR, tickG, tickB, covTick * 255 ~/ 9);
      _over(buf, i, chr, chg, chb, covCheck * 255 ~/ 9);
      i += 4;
    }
  }
  return buf;
}

bool _insideTile(double x, double y, int ss, bool round, double corner) {
  if (round) {
    // Full-circle mask for the legacy round icon.
    final dx = x - ss / 2, dy = y - ss / 2;
    return dx * dx + dy * dy <= (ss / 2) * (ss / 2);
  }
  if (corner <= 0) return true;
  if (x < corner && y < corner) return _inCorner(x, y, corner, corner, corner);
  if (x > ss - corner && y < corner) {
    return _inCorner(x, y, ss - corner, corner, corner);
  }
  if (x < corner && y > ss - corner) {
    return _inCorner(x, y, corner, ss - corner, corner);
  }
  if (x > ss - corner && y > ss - corner) {
    return _inCorner(x, y, ss - corner, ss - corner, corner);
  }
  return true;
}

bool _inCorner(double x, double y, double cx, double cy, double r) {
  final dx = x - cx, dy = y - cy;
  return dx * dx + dy * dy <= r * r;
}

double _dSeg(double px, double py, double x1, double y1, double x2, double y2) {
  final vx = x2 - x1, vy = y2 - y1;
  final len2 = vx * vx + vy * vy;
  var t = len2 <= 0 ? 0.0 : ((px - x1) * vx + (py - y1) * vy) / len2;
  if (t < 0) t = 0;
  if (t > 1) t = 1;
  final dx = px - (x1 + t * vx), dy = py - (y1 + t * vy);
  return math.sqrt(dx * dx + dy * dy);
}

/// src-over blend of one straight-alpha sample onto `buf[i..i+3]`.
void _over(Uint8List buf, int i, int r, int g, int b, int a) {
  if (a <= 0) return;
  final sa = a / 255.0;
  final da = buf[i + 3] / 255.0;
  final oa = sa + da * (1.0 - sa);
  if (oa <= 0) {
    buf[i] = buf[i + 1] = buf[i + 2] = buf[i + 3] = 0;
    return;
  }
  final w = da * (1.0 - sa); // destination weight
  buf[i] = ((r * sa + buf[i] * w) / oa).round().clamp(0, 255);
  buf[i + 1] = ((g * sa + buf[i + 1] * w) / oa).round().clamp(0, 255);
  buf[i + 2] = ((b * sa + buf[i + 2] * w) / oa).round().clamp(0, 255);
  buf[i + 3] = (oa * 255).round().clamp(0, 255);
}

int _r(int c) => (c >> 16) & 0xFF;
int _g(int c) => (c >> 8) & 0xFF;
int _b(int c) => c & 0xFF;
