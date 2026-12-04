import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_colors.dart';

/// Shared motion values so animations feel the same across the app.
///
/// Rules of thumb (keep new animations inside these):
/// - Things that enter or leave use [enter] (a strong ease-out). Never
///   ease-in for UI: it starts slow, so the app feels like it lags.
/// - Things that move on screen use [move].
/// - UI animations stay at or under 300ms. Exits are faster than entrances.
/// - Actions people do many times a day (switching tabs, pressing buttons)
///   get the shortest animations.
/// - Nothing appears from scale 0; start at 0.95 or more with a fade.
class Motion {
  Motion._();

  /// Press feedback on buttons and cards.
  static const Duration press = Duration(milliseconds: 120);

  /// Small state changes: chips, toggles, icons swapping.
  static const Duration fast = Duration(milliseconds: 160);

  /// Content entering: cards, sections, list items.
  static const Duration medium = Duration(milliseconds: 300);

  /// A new page coming in.
  static const Duration page = Duration(milliseconds: 300);

  /// A page going away, faster than it came in.
  static const Duration pageExit = Duration(milliseconds: 220);

  /// Strong ease-out: moves right away, then settles. For enter and exit.
  static const Curve enter = Cubic(0.23, 1, 0.32, 1);

  /// Strong ease-in-out, for things moving from one spot to another.
  static const Curve move = Cubic(0.77, 0, 0.175, 1);

  /// iOS-like sheet curve, for bottom sheets.
  static const Curve sheet = Cubic(0.32, 0.72, 0, 1);

  /// Delay for the [index]th item of a staggered group. Capped so long
  /// lists never make people wait for the items further down.
  static Duration stagger(int index, {int stepMs = 40, int maxItems = 6}) =>
      Duration(milliseconds: stepMs * index.clamp(0, maxItems));

  /// Bottom sheets: iOS-like curve in, quicker out.
  static const AnimationStyle sheetStyle = AnimationStyle(
    duration: Duration(milliseconds: 320),
    reverseDuration: Duration(milliseconds: 200),
    curve: sheet,
    reverseCurve: Curves.easeOut,
  );

  /// True when the user turned animations off in system settings.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Fades and slides [child] in once, after [delay]. Use increasing delays on
/// sibling sections for a staggered entrance. Uses one controller and an
/// [Interval] instead of timers, and shows the child at rest when the user
/// has reduced motion or [animate] is false.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = Motion.medium,
    this.offset = const Offset(0, 12),
    this.scaleFrom = 1,
    this.animate = true,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;

  /// Starting offset in logical pixels.
  final Offset offset;

  /// Starting scale; 1 means no scaling.
  final double scaleFrom;

  /// False shows the child at rest right away. Lists pass false for items
  /// that already played their entrance, so scrolling back up doesn't
  /// replay it.
  final bool animate;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _t;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final total = widget.delay + widget.duration;
    _ctrl = AnimationController(vsync: this, duration: total);
    final start = total.inMicroseconds == 0
        ? 0.0
        : widget.delay.inMicroseconds / total.inMicroseconds;
    _t = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(start, 1, curve: Motion.enter),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.animate || Motion.reduced(context)) {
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
    // The widget tree keeps the same shape before, during and after the
    // entrance, so the child is never torn down and rebuilt when it ends.
    // FadeTransition fades without rebuilding the child each frame.
    return FadeTransition(
      opacity: _t,
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) {
          final v = _t.value;
          return Transform.translate(
            offset: widget.offset * (1 - v),
            child: Transform.scale(
              scale: widget.scaleFrom + (1 - widget.scaleFrom) * v,
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Remembers which list items already played their entrance, so items that
/// scroll out and back in don't animate again. Keep one per list in the
/// screen's State and pass `animate: seen.firstTime(id)` to [FadeSlideIn].
class EntranceMemory {
  final Set<Object> _seen = <Object>{};

  /// True only the first time [id] is asked about.
  bool firstTime(Object id) => _seen.add(id);
}

/// Shrinks [child] slightly while it is pressed, for tactile feedback.
/// Listens to raw pointer events, so it never steals the tap from the
/// InkWell or GestureDetector inside it. Pressing in is quick; letting go
/// springs back a little slower, so a quick tap still shows the press.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.scale = 0.97,
    this.enabled = true,
  });

  final Widget child;
  final double scale;

  /// False turns the press effect off, e.g. for a disabled button.
  final bool enabled;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Motion.press,
    reverseDuration: const Duration(milliseconds: 220),
  );
  late final Animation<double> _scale =
      Tween<double>(begin: 1, end: widget.scale).animate(
        CurvedAnimation(
          parent: _ctrl,
          curve: Curves.easeOut,
          reverseCurve: Motion.enter,
        ),
      );

  // Where the finger went down, to tell a tap from a scroll.
  Offset? _downAt;

  void _down(PointerDownEvent e) {
    if (!widget.enabled || Motion.reduced(context)) return;
    _downAt = e.position;
    _ctrl.forward();
  }

  void _move(PointerMoveEvent e) {
    final start = _downAt;
    if (start == null) return;
    // Scrolling the list, not pressing this item: let go right away.
    if ((e.position - start).distance > 12) _up();
  }

  void _up([PointerEvent? _]) {
    _downAt = null;
    if (_ctrl.status == AnimationStatus.forward ||
        _ctrl.status == AnimationStatus.completed) {
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
  }
}

/// Page routes that move the same way everywhere.
class AppRoute {
  AppRoute._();

  /// Fade with a small rise, for moving forward to a new screen or
  /// swapping one screen for another (e.g. Log In to Home). With
  /// [move] false it only fades, for screens that share a header (the auth
  /// screens), so the header stays still while the form changes.
  static PageRoute<T> fade<T>(
    Widget page, {
    RouteSettings? settings,
    Duration duration = Motion.page,
    bool move = true,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: duration,
      reverseTransitionDuration: Motion.pageExit,
      pageBuilder: (_, _, _) => PredictiveBack(child: page),
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Motion.enter,
          reverseCurve: Curves.easeOut,
        );
        if (!move || Motion.reduced(context)) {
          return FadeTransition(opacity: curved, child: child);
        }
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.025),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  /// Container transform: the tapped card grows into the new screen, and the
  /// screen shrinks back into the card on back. [from] is the card's context.
  /// Falls back to [fade] with reduced motion or when the card can't be
  /// measured.
  static PageRoute<T> grow<T>(
    Widget page, {
    required BuildContext from,
    double radius = 16,
    RouteSettings? settings,
  }) {
    final box = from.findRenderObject();
    if (box is! RenderBox || !box.hasSize || Motion.reduced(from)) {
      return fade<T>(page, settings: settings);
    }
    final source = box.localToGlobal(Offset.zero) & box.size;
    return PageRouteBuilder<T>(
      settings: settings,
      // Routes below still draw while it animates; once open it hides them.
      opaque: true,
      transitionDuration: Motion.page,
      reverseTransitionDuration: Motion.pageExit,
      pageBuilder: (_, _, _) => PredictiveBack(child: page),
      transitionsBuilder: (context, animation, _, child) => _GrowTransition(
        animation: animation,
        source: source,
        radius: radius,
        child: child,
      ),
    );
  }

  /// Next step in a flow (Title Page → Summary → Export): the new step
  /// slides in a little from the right while the old one slides left and
  /// fades, so the steps read as one line. Back reverses it.
  static PageRoute<T> step<T>(Widget page, {RouteSettings? settings}) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: Motion.page,
      reverseTransitionDuration: Motion.pageExit,
      pageBuilder: (_, _, _) => PredictiveBack(child: page),
      transitionsBuilder: (context, animation, secondary, child) {
        if (Motion.reduced(context)) {
          return FadeTransition(opacity: animation, child: child);
        }
        final inT = CurvedAnimation(
          parent: animation,
          curve: Motion.enter,
          reverseCurve: Curves.easeOut,
        );
        final outT = CurvedAnimation(parent: secondary, curve: Motion.enter);
        final page = SlideTransition(
          position: Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(-0.08, 0),
          ).animate(outT),
          child: FadeTransition(
            opacity: Tween<double>(begin: 1, end: 0).animate(
              CurvedAnimation(
                parent: secondary,
                curve: const Interval(0, 0.35, curve: Curves.easeOut),
              ),
            ),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.08, 0),
                end: Offset.zero,
              ).animate(inT),
              child: FadeTransition(
                opacity: CurvedAnimation(
                  parent: animation,
                  curve: const Interval(0.3, 1, curve: Curves.easeOut),
                ),
                child: child,
              ),
            ),
          ),
        );
        // A page-colored fill behind both steps, so nothing behind them
        // shows through while one fades out and the other fades in.
        return AnimatedBuilder(
          animation: Listenable.merge([animation, secondary]),
          child: page,
          builder: (context, page) => ColoredBox(
            color: AppColors.background.withValues(
              alpha: secondary.value > 0 ? 1 : animation.value,
            ),
            child: page,
          ),
        );
      },
    );
  }
}

class _GrowTransition extends StatelessWidget {
  const _GrowTransition({
    required this.animation,
    required this.source,
    required this.radius,
    required this.child,
  });

  final Animation<double> animation;
  final Rect source;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Motion.enter,
      reverseCurve: Curves.easeOut,
    );
    // The page shows up over the first part of the grow; before that the
    // growing card is a plain surface.
    final reveal = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.2, 0.75, curve: Curves.easeOut),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final full = Offset.zero & constraints.biggest;
        return AnimatedBuilder(
          animation: curved,
          child: child,
          builder: (context, page) {
            final t = curved.value;
            final rect = Rect.lerp(source, full, t)!;
            return Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.28 * t),
                    ),
                  ),
                ),
                Positioned.fromRect(
                  rect: rect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius * (1 - t)),
                    child: ColoredBox(
                      color: AppColors.surface,
                      child: FadeTransition(
                        opacity: reveal,
                        child: FittedBox(
                          fit: BoxFit.fitWidth,
                          alignment: Alignment.topCenter,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox.fromSize(
                            size: full.size,
                            child: page,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// [showDialog] with a calmer entrance: the dialog fades in while growing
/// from 96% (dialogs stay centered), and leaves faster than it came.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    useRootNavigator: useRootNavigator,
    animationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 220),
      reverseDuration: Duration(milliseconds: 150),
      curve: Motion.enter,
      reverseCurve: Curves.easeOut,
    ),
    builder: (dialogContext) => _DialogScale(child: Builder(builder: builder)),
  );
}

class _DialogScale extends StatelessWidget {
  const _DialogScale({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || Motion.reduced(context)) return child;
    return ScaleTransition(
      scale: Tween<double>(begin: 0.96, end: 1).animate(
        CurvedAnimation(
          parent: animation,
          curve: Motion.enter,
          reverseCurve: Curves.easeOut,
        ),
      ),
      child: child,
    );
  }
}

/// Android's predictive back (Android 14 and up, with
/// `android:enableOnBackInvokedCallback="true"` in the manifest): while you
/// swipe back from the screen edge, the screen shrinks a little, rounds its
/// corners and follows your finger, and the previous screen shows behind
/// it. Let go to go back, or swipe back the other way to stay. The back
/// button and screens that block back (PopScope) work as before.
///
/// [AppRoute] pages get this automatically.
class PredictiveBack extends StatefulWidget {
  const PredictiveBack({super.key, required this.child});

  final Widget child;

  @override
  State<PredictiveBack> createState() => _PredictiveBackState();
}

class _PredictiveBackState extends State<PredictiveBack>
    with WidgetsBindingObserver {
  ModalRoute<Object?>? _route;
  bool _active = false;
  double _progress = 0;
  bool _fromLeft = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool get _canHandle {
    final route = _route;
    return defaultTargetPlatform == TargetPlatform.android &&
        route != null &&
        route.isCurrent &&
        route.popGestureEnabled;
  }

  // The screen stays solid while it follows the finger. Moving the route's
  // transition off "done" (by a hair) is what makes the previous screen
  // draw behind it.
  static const _peek = 0.999;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canHandle) return false;
    _route!.handleStartBackGesture(progress: _peek);
    setState(() {
      _active = true;
      _progress = backEvent.progress;
      _fromLeft = backEvent.swipeEdge == SwipeEdge.left;
    });
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!_active) return;
    setState(() => _progress = backEvent.progress);
  }

  @override
  void handleCancelBackGesture() {
    if (!_active) return;
    _route!.handleCancelBackGesture();
    setState(() => _active = false);
  }

  @override
  void handleCommitBackGesture() {
    if (!_active) return;
    // Keeps its shrunk shape while the normal exit fade plays.
    _route!.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) {
    // Returns to normal size over a short time when the gesture ends.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _active ? _progress : 0),
      duration: _active ? Duration.zero : Motion.fast,
      curve: Motion.enter,
      child: widget.child,
      builder: (context, p, child) {
        // Same widget shape at rest and in the gesture, so the page keeps
        // its state (typed text, scroll position) when a swipe starts.
        final width = MediaQuery.sizeOf(context).width;
        return Transform.translate(
          offset: Offset((_fromLeft ? 1 : -1) * (width / 20 - 8) * p, 0),
          child: Transform.scale(
            scale: 1 - 0.1 * p,
            child: ClipRRect(
              clipBehavior: p == 0 ? Clip.none : Clip.antiAlias,
              borderRadius: BorderRadius.circular(28 * p),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
