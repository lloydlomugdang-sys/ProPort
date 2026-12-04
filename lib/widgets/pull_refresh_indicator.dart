import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../constants/app_colors.dart';
import '../utils/haptics.dart';
import 'logo_art.dart';
import 'motion.dart';

/// Pull to refresh for pages with a navy header. No words, just a small
/// drawing from the logo, picked at random on each pull:
/// - a graduation cap that rises, flips in the air, and lands with a sparkle;
/// - a diploma that unrolls, turns its seal, and gets a check;
/// - a folder that opens, takes in pages, and closes with a check.
///
/// Put it first in a [CustomScrollView] that uses bouncing physics. Passing
/// the trigger point gives a light tap. When [onRefresh] finishes, the done
/// drawing stays for a moment before the page settles back.
class NavyPullRefresh extends StatefulWidget {
  const NavyPullRefresh({super.key, required this.onRefresh});

  final Future<void> Function() onRefresh;

  /// Height of the indicator row below the status bar.
  static const double _rowHeight = 52;

  /// Forces one drawing instead of a random one. For tests only.
  @visibleForTesting
  static RefreshArt? debugArt;

  /// How long the done state stays before the page settles back.
  static const Duration _doneHold = Duration(milliseconds: 600);

  @override
  State<NavyPullRefresh> createState() => _NavyPullRefreshState();
}

class _NavyPullRefreshState extends State<NavyPullRefresh> {
  final math.Random _random = math.Random();
  bool _finished = false;
  RefreshArt? _art;

  /// A new drawing for each pull: picked when a pull starts, kept until the
  /// page is back at rest.
  RefreshArt _artFor(RefreshIndicatorMode state) {
    if (state == RefreshIndicatorMode.inactive) {
      final last = _art;
      _art = null;
      return last ?? RefreshArt.cap;
    }
    return _art ??= _previous =
        NavyPullRefresh.debugArt ?? nextRefreshArt(_previous, _random);
  }

  /// The drawing of the previous pull, so the next one is different.
  RefreshArt? _previous;

  Future<void> _run() async {
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => _finished = true);
        await Future<void>.delayed(NavyPullRefresh._doneHold);
        if (mounted) setState(() => _finished = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return CupertinoSliverRefreshControl(
      refreshTriggerPullDistance: top + 84,
      refreshIndicatorExtent: top + NavyPullRefresh._rowHeight,
      onRefresh: _run,
      builder: (context, state, pulled, trigger, extent) => _Indicator(
        art: _artFor(state),
        state: state,
        finished: _finished,
        pulled: pulled,
        trigger: trigger,
        topInset: top,
      ),
    );
  }
}

class _Indicator extends StatefulWidget {
  const _Indicator({
    required this.art,
    required this.state,
    required this.finished,
    required this.pulled,
    required this.trigger,
    required this.topInset,
  });

  final RefreshArt art;
  final RefreshIndicatorMode state;

  /// The update finished; the check shows until the page settles back.
  final bool finished;
  final double pulled;
  final double trigger;
  final double topInset;

  @override
  State<_Indicator> createState() => _IndicatorState();
}

class _IndicatorState extends State<_Indicator> with TickerProviderStateMixin {
  /// Loops while updating.
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  /// Plays once when the update finishes.
  late final AnimationController _done = AnimationController(
    vsync: this,
    duration: Motion.medium,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Indicator old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state || old.finished != widget.finished) {
      if (widget.state == RefreshIndicatorMode.armed &&
          old.state != RefreshIndicatorMode.armed) {
        AppHaptics.selection();
      }
      _sync();
    }
  }

  bool get _isDone =>
      widget.state == RefreshIndicatorMode.done ||
      (widget.state == RefreshIndicatorMode.refresh && widget.finished);

  void _sync() {
    final reduced = Motion.reduced(context);
    if (widget.state == RefreshIndicatorMode.refresh && !widget.finished) {
      if (!_loop.isAnimating && !reduced) _loop.repeat();
    } else {
      _loop.stop();
    }
    if (_isDone) {
      if (_done.status == AnimationStatus.dismissed) {
        reduced ? _done.value = 1 : _done.forward();
      }
    } else if (widget.state == RefreshIndicatorMode.inactive) {
      _done.value = 0;
      _loop.value = 0;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _done.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    // How far the pull is, below the status bar, from 0 to 1.
    final span = widget.trigger - widget.topInset;
    final progress = span <= 0
        ? 0.0
        : ((widget.pulled - widget.topInset) / span).clamp(0.0, 1.0);
    final active =
        state == RefreshIndicatorMode.armed ||
        state == RefreshIndicatorMode.refresh ||
        state == RefreshIndicatorMode.done;
    final shown = active ? 1.0 : progress;

    return Padding(
      padding: EdgeInsets.only(top: widget.topInset),
      child: ClipRect(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: NavyPullRefresh._rowHeight,
            child: Center(
              child: Opacity(
                opacity: Curves.easeOut.transform(shown),
                child: AnimatedBuilder(
                  animation: Listenable.merge([_loop, _done]),
                  builder: (context, _) => CustomPaint(
                    size: const Size(56, 44),
                    painter: LogoArtPainter(
                      art: widget.art,
                      pull: shown,
                      loop: _loop.value,
                      updating:
                          state == RefreshIndicatorMode.refresh &&
                          !widget.finished,
                      done: Motion.enter.transform(_done.value),
                      gold: AppColors.gold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
