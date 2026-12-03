import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../constants/app_colors.dart';
import '../../../widgets/motion.dart';

/// Navy brand header for the auth screens: logo, wordmark and school line.
/// The form card below overlaps its bottom edge by [overlap].
///
/// The logo's entrance plays only on the first auth screen. Later screens
/// (Sign Up, Forgot Password, code, new password) cross-fade in place, so
/// the header looks like it stays put and only the form changes.
class AuthHero extends StatelessWidget {
  const AuthHero({
    super.key,
    this.onBack,
    this.subtitle = 'New Era University · Student Portfolio',
    this.compact = false,
    this.overlap = 44,
  });

  final VoidCallback? onBack;
  final String subtitle;
  final bool compact;
  final double overlap;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final badge = compact ? 52.0 : 72.0;
    // Only the first screen of the auth flow plays the logo entrance.
    final firstScreen = ModalRoute.of(context)?.isFirst ?? true;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          16,
          top + 8,
          16,
          (compact ? 20 : 32) + overlap,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: AppColors.heroGradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 40,
              child: Align(
                alignment: Alignment.centerLeft,
                child: onBack == null
                    ? null
                    : IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                        color: Colors.white,
                        onPressed: onBack,
                      ),
              ),
            ),
            FadeSlideIn(
              animate: firstScreen,
              offset: Offset.zero,
              scaleFrom: 0.9,
              child: Container(
                width: badge,
                height: badge,
                padding: EdgeInsets.all(badge * 0.14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(badge * 0.28),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Image.asset(
                  'assets/images/proport_logo.png',
                  fit: BoxFit.contain,
                ),
              ),
            ),
            SizedBox(height: compact ? 10 : 14),
            FadeSlideIn(
              animate: firstScreen,
              delay: const Duration(milliseconds: 80),
              offset: const Offset(0, 8),
              child: Column(
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'Grad',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(
                          text: 'Port',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                    style: GoogleFonts.poppins(
                      fontSize: compact ? 18 : 22,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: AppColors.onHeroMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
