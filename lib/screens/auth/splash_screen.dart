// LOCATION: lib/screens/auth/splash_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../services/auth_scope.dart';
import '../../services/auth_service.dart';
import '../../services/server_prewarm_service.dart';
import '../main_screen.dart';
import 'login_screen.dart';

/// Opening screen: the navy brand header look from Log In, full screen,
/// shown while the saved session is restored.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _rings;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;
  late final Animation<double> _line;
  late final Animation<double> _footerFade;
  bool _restoreStarted = false;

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

    _rings = interval(0.0, 0.70, Curves.easeOutCubic);
    _logoScale = Tween<double>(
      begin: 0.72,
      end: 1.0,
    ).animate(interval(0.0, 0.45, Curves.easeOutBack));
    _logoFade = interval(0.0, 0.35, Curves.easeOut);
    _textFade = interval(0.30, 0.60, Curves.easeOut);
    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(interval(0.30, 0.65, Curves.easeOutCubic));
    _line = interval(0.50, 0.85, Curves.easeOutCubic);
    _footerFade = interval(0.70, 1.0, Curves.easeOut);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restoreStarted) return;
    _restoreStarted = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.value = 1;
    } else {
      _ctrl.forward();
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
      PageRouteBuilder(
        settings: RouteSettings(
          name: destination is MainScreen ? MainScreen.routeName : null,
        ),
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => destination,
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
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
                            children: [
                              _Rings(progress: _rings),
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
                        const SizedBox(height: 14),
                        FadeTransition(
                          opacity: _textFade,
                          child: Text(
                            'New Era University · Student Portfolio',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: AppColors.onHeroMuted,
                              letterSpacing: 0.2,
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

/// Two soft rings that open out behind the logo once, then stay.
class _Rings extends StatelessWidget {
  const _Rings({required this.progress});

  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      builder: (_, _) {
        final t = progress.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            _ring(size: 150 + 110 * t, alpha: 0.06 * t, border: 0.10 * t),
            _ring(size: 140 + 50 * t, alpha: 0.07 * t, border: 0.14 * t),
          ],
        );
      },
    );
  }

  Widget _ring({
    required double size,
    required double alpha,
    required double border,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: alpha),
        border: Border.all(color: Colors.white.withValues(alpha: border)),
      ),
    );
  }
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
