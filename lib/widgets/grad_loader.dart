import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import 'logo_art.dart';
import 'motion.dart';

/// GradPort's loading animation: one of the logo drawings (cap, diploma or
/// folder) playing its "updating" loop, picked at random when it appears.
/// Use it in place of a plain spinner on light pages. With reduced motion
/// it shows the drawing at rest.
class GradLoader extends StatefulWidget {
  const GradLoader({super.key, this.art, this.semanticsLabel = 'Loading'});

  /// Forces one drawing; random when null.
  final RefreshArt? art;
  final String semanticsLabel;

  @override
  State<GradLoader> createState() => _GradLoaderState();
}

class _GradLoaderState extends State<GradLoader>
    with SingleTickerProviderStateMixin {
  late final RefreshArt _art =
      widget.art ?? nextRefreshArt(null, math.Random());
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return Semantics(
      label: widget.semanticsLabel,
      child: AnimatedBuilder(
        animation: _loop,
        // Drawn at 56x44 and shown 1.4x, the size of a page spinner.
        builder: (context, _) => SizedBox(
          width: 78,
          height: 62,
          child: FittedBox(
            child: CustomPaint(
              size: const Size(56, 44),
              painter: LogoArtPainter(
                art: _art,
                pull: 1,
                loop: _loop.value,
                updating: !reduced,
                done: 0,
                gold: AppColors.gold,
                ink: AppColors.primary,
                paper: AppColors.primarySoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
