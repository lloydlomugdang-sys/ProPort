import 'classical_cv_engine.dart';

/// Brightness and sharpness of a live preview frame, from plain pixel
/// statistics (mean luminance and Laplacian variance). No trained models.
class FrameQuality {
  const FrameQuality({required this.brightness, required this.sharpness});

  /// A frame we could not measure. Never triggers a hint.
  static const unknown = FrameQuality(brightness: 255, sharpness: 1e9);

  /// Mean luminance of the frame, 0 (black) to 255 (white).
  final double brightness;

  /// Variance of the 4-neighbour Laplacian over the centre of the frame,
  /// divided by the plain intensity variance there. Dividing makes it about
  /// edge crispness rather than ink contrast or how much text is on the page:
  /// sharp print scores high, a smeared page scores low.
  final double sharpness;

  /// Below this mean luminance the preview is too dark to read text well.
  /// Phone cameras auto-expose, so this only fires in really dim rooms.
  static const darkBelow = 45.0;

  /// Below this ratio a page with text looks smeared. Chosen low so that only
  /// obvious motion blur or missed focus triggers the hint.
  static const blurryBelow = 0.3;

  bool get isDark => brightness < darkBelow;
  bool get isBlurry => sharpness < blurryBelow;
}

typedef FrameQualityAssessor = FrameQuality Function(GrayscaleFrame frame);

/// Measures [frame] on a 2-pixel grid. Brightness uses the whole frame;
/// sharpness uses the centre 60%, where the document usually is.
FrameQuality assessFrameQuality(GrayscaleFrame frame) {
  final w = frame.width;
  final h = frame.height;
  final px = frame.pixels;
  if (w < 8 || h < 8 || px.length != w * h) return FrameQuality.unknown;

  var sum = 0;
  var count = 0;
  for (var y = 0; y < h; y += 2) {
    final row = y * w;
    for (var x = 0; x < w; x += 2) {
      sum += px[row + x];
      count++;
    }
  }
  final brightness = sum / count;

  final x0 = (w * .2).floor().clamp(1, w - 2);
  final x1 = (w * .8).ceil().clamp(1, w - 2);
  final y0 = (h * .2).floor().clamp(1, h - 2);
  final y1 = (h * .8).ceil().clamp(1, h - 2);
  var lapSum = 0.0;
  var lapSq = 0.0;
  var valSum = 0.0;
  var valSq = 0.0;
  var n = 0;
  for (var y = y0; y <= y1; y += 2) {
    final row = y * w;
    for (var x = x0; x <= x1; x += 2) {
      final i = row + x;
      final lap = px[i - 1] + px[i + 1] + px[i - w] + px[i + w] - 4 * px[i];
      lapSum += lap;
      lapSq += lap * lap;
      valSum += px[i];
      valSq += px[i] * px[i];
      n++;
    }
  }
  if (n == 0) return FrameQuality(brightness: brightness, sharpness: 1e9);
  final valMean = valSum / n;
  final contrast = valSq / n - valMean * valMean;
  // A flat area has no edges to judge. Real blank paper carries sensor noise,
  // which reads as sharp, so it never shows the blur hint.
  if (contrast < 4) return FrameQuality(brightness: brightness, sharpness: 1e9);
  final lapMean = lapSum / n;
  return FrameQuality(
    brightness: brightness,
    sharpness: (lapSq / n - lapMean * lapMean) / contrast,
  );
}
