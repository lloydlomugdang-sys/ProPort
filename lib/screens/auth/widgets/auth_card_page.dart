import 'package:flutter/material.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_text_styles.dart';
import '../../../constants/app_theme.dart';
import '../../../widgets/motion.dart';
import 'auth_hero.dart';

/// The Log In look for the other account screens (Forgot Password,
/// Verification Code, New Password): navy header with the logo, and the form
/// in a white card that overlaps it. One scroll view, so the keyboard never
/// hides the main button.
class AuthCardPage extends StatelessWidget {
  const AuthCardPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.heroSubtitle = 'New Era University · Student Portfolio',
  });

  final String title;
  final String subtitle;
  final String heroSubtitle;
  final Widget child;

  static const double _overlap = 44;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: AppColors.background,
      resizeToAvoidBottomInset: true,
      body: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AuthHero(
              compact: true,
              subtitle: heroSubtitle,
              onBack: canPop ? () => Navigator.of(context).maybePop() : null,
            ),
            Transform.translate(
              offset: const Offset(0, -_overlap),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: FadeSlideIn(
                  delay: const Duration(milliseconds: 140),
                  offset: const Offset(0, 28),
                  child: Container(
                    decoration: AppTheme.card(radius: 24),
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: AppTextStyles.h1.copyWith(height: 1.25),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 20),
                        child,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}
