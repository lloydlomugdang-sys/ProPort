import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/services/scanner/classical_cv_engine.dart';
import 'package:proport_app/services/scanner/frame_quality.dart';

/// White page with lines of small dark "glyphs" of mixed widths and heights,
/// like printed text seen by the preview camera. Seeded, so always the same.
GrayscaleFrame textPage({
  int w = 320,
  int h = 240,
  int paper = 225,
  int ink = 60,
}) {
  final px = Uint8List(w * h)..fillRange(0, w * h, paper);
  var seed = 7;
  int next(int max) {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed % max;
  }

  for (var top = 16; top < h - 24; top += 11 + next(6)) {
    var x = 16;
    while (x < w - 20) {
      final gw = 1 + next(4);
      final gh = 4 + next(5);
      final gy = top + (8 - gh);
      for (var y = gy; y < gy + gh; y++) {
        for (var xx = x; xx < x + gw; xx++) {
          px[y * w + xx] = ink;
        }
      }
      x += gw + 1 + next(3) + (next(6) == 0 ? 5 : 0);
    }
  }
  return GrayscaleFrame(px, w, h);
}

/// Box blur with the given radius, a stand-in for motion blur.
GrayscaleFrame blur(GrayscaleFrame f, int r) {
  final out = Uint8List(f.pixels.length);
  for (var y = 0; y < f.height; y++) {
    for (var x = 0; x < f.width; x++) {
      var s = 0;
      var n = 0;
      for (var dy = -r; dy <= r; dy++) {
        for (var dx = -r; dx <= r; dx++) {
          final yy = (y + dy).clamp(0, f.height - 1);
          final xx = (x + dx).clamp(0, f.width - 1);
          s += f.pixels[yy * f.width + xx];
          n++;
        }
      }
      out[y * f.width + x] = s ~/ n;
    }
  }
  return GrayscaleFrame(out, f.width, f.height);
}

void main() {
  test('black frame is dark, a lit page is not', () {
    final dark = assessFrameQuality(
      GrayscaleFrame(Uint8List(100 * 100), 100, 100),
    );
    expect(dark.isDark, isTrue);
    expect(assessFrameQuality(textPage()).isDark, isFalse);
    expect(assessFrameQuality(textPage(paper: 70, ink: 20)).isDark, isFalse);
  });

  test('sharp text is not blurry; heavily blurred text is', () {
    final sharp = assessFrameQuality(textPage());
    final smeared = assessFrameQuality(blur(textPage(), 4));
    expect(sharp.isBlurry, isFalse);
    expect(smeared.isBlurry, isTrue);
    expect(sharp.sharpness, greaterThan(smeared.sharpness * 10));
  });

  test('slight softness does not trigger the blur hint', () {
    expect(assessFrameQuality(blur(textPage(), 1)).isBlurry, isFalse);
  });

  test('tiny or malformed frames are never flagged', () {
    final q = assessFrameQuality(GrayscaleFrame(Uint8List(4), 2, 2));
    expect(q.isDark, isFalse);
    expect(q.isBlurry, isFalse);
  });
}
