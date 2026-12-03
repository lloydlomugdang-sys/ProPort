import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'motion.dart';

/// Switches light and dark mode with a circle that spreads the new theme
/// from where the student tapped, instead of flipping in one frame.
///
/// Wrap the app with it (MaterialApp.builder). [run] takes a picture of the
/// screen, applies the new theme underneath, and opens a growing hole in
/// the picture. With reduced motion the theme just switches.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  final Widget child;

  static ThemeRevealState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ThemeRevealState>();

  @override
  State<ThemeReveal> createState() => ThemeRevealState();
}

class ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundary = GlobalKey();
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Motion.medium * 1.5,
  );
  ui.Image? _old;
  Offset _center = Offset.zero;

  /// Applies [apply] with the reveal starting at [globalCenter].
  Future<void> run(Offset globalCenter, VoidCallback apply) async {
    final box = _boundary.currentContext?.findRenderObject();
    if (Motion.reduced(context) ||
        box is! RenderRepaintBoundary ||
        _ctrl.isAnimating) {
      apply();
      return;
    }
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final ui.Image image;
    try {
      image = await box.toImage(pixelRatio: ratio);
    } catch (_) {
      apply();
      return;
    }
    if (!mounted) {
      image.dispose();
      return;
    }
    setState(() {
      _old?.dispose();
      _old = image;
      _center = (box.globalToLocal(globalCenter));
    });
    apply();
    await _ctrl.forward(from: 0);
    if (!mounted) return;
    setState(() {
      _old?.dispose();
      _old = null;
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _old?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (old != null)
          Positioned.fill(
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, box) {
                  // Far enough to uncover the farthest corner.
                  final far = [
                    Offset.zero,
                    Offset(box.maxWidth, 0),
                    Offset(0, box.maxHeight),
                    Offset(box.maxWidth, box.maxHeight),
                  ].map((p) => (p - _center).distance).reduce(math.max);
                  return AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, child) => ClipPath(
                      clipper: _HoleClipper(
                        _center,
                        far * Motion.enter.transform(_ctrl.value),
                      ),
                      child: child,
                    ),
                    child: RawImage(image: old, fit: BoxFit.fill),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Everything except a circle: the old theme with a hole showing the new.
class _HoleClipper extends CustomClipper<Path> {
  _HoleClipper(this.center, this.radius);

  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addOval(Rect.fromCircle(center: center, radius: radius));

  @override
  bool shouldReclip(_HoleClipper old) =>
      old.center != center || old.radius != radius;
}
