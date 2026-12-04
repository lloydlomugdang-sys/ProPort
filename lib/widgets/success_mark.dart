import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../utils/haptics.dart';
import 'logo_art.dart';
import 'motion.dart';

/// The one celebration in the app, for a finished portfolio: a page drops
/// into the folder, the folder closes and a gold check is drawn, with a
/// success vibration. Plays once; with reduced motion it shows the end.
class SuccessMark extends StatefulWidget {
  const SuccessMark({super.key});

  @override
  State<SuccessMark> createState() => _SuccessMarkState();
}

class _SuccessMarkState extends State<SuccessMark>
    with SingleTickerProviderStateMixin {
  // Page drop (first 55%), then the folder closes with the check.
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Motion.medium * 3,
  );
  bool _started = false;
  bool _buzzed = false;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() {
      if (!_buzzed && _ctrl.value >= 0.55) {
        _buzzed = true;
        AppHaptics.success();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) {
      _buzzed = true;
      _ctrl.value = 1;
    } else {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Done',
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) {
          final t = _ctrl.value;
          final dropping = t < 0.55;
          return CustomPaint(
            size: const Size(64, 50),
            painter: LogoArtPainter(
              art: RefreshArt.folder,
              pull: 1,
              loop: dropping ? (t / 0.55) * 0.7 : 0.7,
              updating: dropping,
              done: dropping ? 0 : Motion.enter.transform((t - 0.55) / 0.45),
              gold: AppColors.gold,
              ink: AppColors.success,
              paper: AppColors.surface,
            ),
          );
        },
      ),
    );
  }
}
