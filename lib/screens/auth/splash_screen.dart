// LOCATION: lib/screens/auth/splash_screen.dart

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../services/auth_scope.dart';
import '../../services/auth_service.dart';
import '../../services/server_prewarm_service.dart';
import '../main_screen.dart';
import 'login_screen.dart';
import '../../widgets/motion.dart';

/// Opening screen: the navy brand header look from Log In, full screen,
/// shown while the saved session is restored.
///
/// After the short intro the rings behind the logo keep moving (a slow
/// breath plus soft ripples going out) so a long load never looks frozen.
/// With reduced motion the rings stay still.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _rings;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _line;
  late final Animation<double> _footerFade;
  bool _restoreStarted = false;

  /// Seconds since the looping ring motion started; drives [_RingsPainter].
  final ValueNotifier<double> _ambient = ValueNotifier<double>(0);
  Ticker? _ambientTicker;

  @override
  void initState() {
    super.initState();
    ServerPrewarmService.instance.prewarm();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );

    Animation<double> interval(double begin, double end, Curve curve) =>
        CurvedAnimation(
          parent: _ctrl,
          curve: Interval(begin, end, curve: curve),
        );

    _rings = interval(0.0, 0.70, Motion.enter);
    _logoScale = Tween<double>(
      begin: 0.86,
      end: 1.0,
    ).animate(interval(0.0, 0.45, Motion.enter));
    _logoFade = interval(0.0, 0.35, Curves.easeOut);
    _textFade = interval(0.30, 0.60, Curves.easeOut);
    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(interval(0.30, 0.65, Motion.enter));
    _line = interval(0.50, 0.85, Motion.enter);
    _footerFade = interval(0.70, 1.0, Curves.easeOut);
    _ambientTicker = createTicker(
      (elapsed) => _ambient.value = elapsed.inMicroseconds / 1e6,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restoreStarted) return;
    _restoreStarted = true;
    if (Motion.reduced(context)) {
      _ctrl.value = 1;
    } else {
      // Start the looping rings while the intro is still settling, so the
      // motion hands over without a pause.
      _ctrl.forward();
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted && !Motion.reduced(context)) _ambientTicker?.start();
      });
    }
    _completeStartup();
  }

  Future<void> _completeStartup() async {
    final minimumSplashTime = Future<void>.delayed(
      const Duration(milliseconds: 2000),
    );
    final result = await AuthScope.of(context).restoreSession();
    await minimumSplashTime;
    if (!mounted) return;

    final destination = result == SessionRestoreResult.authenticated
        ? const MainScreen()
        : LoginScreen(
            initialMessage: result == SessionRestoreResult.unavailable
                ? 'Unable to restore your session right now. Please log in or try again later.'
                : null,
          );
    Navigator.pushReplacement(
      context,
      AppRoute.fade(
        destination,
        settings: RouteSettings(
          name: destination is MainScreen ? MainScreen.routeName : null,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ambientTicker?.dispose();
    _ambient.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hero = AppColors.heroGradient;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: hero.first,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: hero,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 260,
                          height: 260,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              _Rings(intro: _rings, ambient: _ambient),
                              ScaleTransition(
                                scale: _logoScale,
                                child: FadeTransition(
                                  opacity: _logoFade,
                                  child: const _LogoBadge(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        FadeTransition(
                          opacity: _textFade,
                          child: SlideTransition(
                            position: _textSlide,
                            child: const _Wordmark(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        AnimatedBuilder(
                          animation: _line,
                          builder: (_, _) => Container(
                            width: 56 * _line.value,
                            height: 3,
                            decoration: BoxDecoration(
                              color: AppColors.gold,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                FadeTransition(
                  opacity: _footerFade,
                  child: const Padding(
                    padding: EdgeInsets.only(bottom: 40),
                    child: _LoadingBar(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The white logo tile, as on the Log In header but larger.
class _LogoBadge extends StatelessWidget {
  const _LogoBadge();

  static const double _size = 120;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _size,
      height: _size,
      padding: const EdgeInsets.all(_size * 0.14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(_size * 0.28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 32,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Image.asset('assets/images/proport_logo.png', fit: BoxFit.contain),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    // White and gold on navy: 30px is large text, both pass 3:1 and the
    // white passes 4.5:1.
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'Grad',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          TextSpan(
            text: 'Port',
            style: GoogleFonts.poppins(
              fontWeight: FontWeight.w500,
              color: AppColors.gold,
            ),
          ),
        ],
      ),
      style: GoogleFonts.poppins(fontSize: 30, letterSpacing: 0.3, height: 1.2),
    );
  }
}

/// The rings behind the logo.
///
/// [intro] (0 to 1) opens two soft rings out once. [ambient] (seconds) then
/// keeps them alive: both rings breathe slowly, a little out of step, and
/// thin ripples leave the inner ring and fade out as they travel. A small
/// gold dot circles the outer ring, like the gold in the logo.
class _Rings extends StatelessWidget {
  const _Rings({required this.intro, required this.ambient});

  final Animation<double> intro;
  final ValueListenable<double> ambient;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size.square(260),
        painter: _RingsPainter(intro: intro, ambient: ambient),
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.intro, required this.ambient})
    : super(repaint: Listenable.merge([intro, ambient]));

  final Animation<double> intro;
  final ValueListenable<double> ambient;

  /// One slow breath in and out.
  static const double _breathSeconds = 4.2;

  /// How long one ripple takes to travel out and fade.
  static const double _rippleSeconds = 4.2;
  static const int _ripples = 3;

  /// One lap of the gold dot.
  static const double _orbitSeconds = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = intro.value;
    final s = ambient.value;
    final c = size.center(Offset.zero);

    // Ambient motion eases in over its first second so it never jumps.
    final warm = Curves.easeOut.transform((s / 1.2).clamp(0.0, 1.0));
    double breath(double lagSeconds) =>
        math.sin(2 * math.pi * (s - lagSeconds) / _breathSeconds) * warm;

    final outerR = (75 + 55 * t) * (1 + 0.035 * breath(0));
    final innerR = (70 + 25 * t) * (1 + 0.03 * breath(0.5));

    // Ripples: start at the inner ring, travel past the outer one, fade out.
    for (var i = 0; i < _ripples; i++) {
      final age = s - i * _rippleSeconds / _ripples;
      if (age < 0) continue;
      final p = (age % _rippleSeconds) / _rippleSeconds;
      final eased = Curves.easeOut.transform(p);
      final radius = innerR + (175 - innerR) * eased;
      final fade = math.pow(1 - p, 1.6).toDouble();
      // Fade each ripple in over its first moment so it doesn't pop.
      final fadeIn = (p / 0.08).clamp(0.0, 1.0);
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.22 * fade * fadeIn),
      );
    }

    _ring(canvas, c, outerR, fill: 0.06 * t, border: 0.10 * t);
    _ring(
      canvas,
      c,
      innerR,
      fill: (0.07 + 0.015 * breath(0.5)) * t,
      border: 0.14 * t,
    );

    // Gold dot on the outer ring.
    if (warm > 0) {
      final angle = -math.pi / 2 + 2 * math.pi * (s / _orbitSeconds);
      final dot = c + Offset(math.cos(angle), math.sin(angle)) * outerR;
      canvas.drawCircle(
        dot,
        6,
        Paint()
          ..color = AppColors.gold.withValues(alpha: 0.22 * warm)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawCircle(
        dot,
        2.6,
        Paint()..color = AppColors.gold.withValues(alpha: 0.95 * warm),
      );
    }
  }

  void _ring(
    Canvas canvas,
    Offset c,
    double r, {
    required double fill,
    required double border,
  }) {
    canvas.drawCircle(
      c,
      r,
      Paint()..color = Colors.white.withValues(alpha: fill),
    );
    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: border),
    );
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.intro != intro || old.ambient != ambient;
}

/// A short gold bar that slides while the session is being restored.
class _LoadingBar extends StatelessWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: SizedBox(
        width: 120,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            minHeight: 3,
            color: AppColors.gold,
            backgroundColor: Colors.white.withValues(alpha: 0.14),
          ),
        ),
      ),
    );
  }
}
