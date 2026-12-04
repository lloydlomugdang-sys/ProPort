// LOCATION: lib/screens/portfolio/widgets/step_indicator.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../constants/app_colors.dart';
import '../../../widgets/motion.dart';

/// Three-dot step indicator matching the wireframe.
///
/// Dots:
///   - Current step  → hollow circle (outline only)
///   - Completed     → filled solid circle
///   - Future step   → filled solid circle (dimmer)
///
/// Wireframe step patterns:
///   Step 1: ○ ● ●
///   Step 2: ● ○ ●
///   Step 3: ● ● ○
class StepIndicator extends StatelessWidget {
  const StepIndicator({
    super.key,
    required this.currentStep, // 1-based (1, 2, or 3)
    this.totalSteps = 3,
  });

  final int currentStep;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(totalSteps, (index) {
        final stepNumber = index + 1;
        final isCurrent = stepNumber == currentStep;

        return Padding(
          padding: EdgeInsets.only(right: index < totalSteps - 1 ? 8 : 0),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
            width: isCurrent ? 10 : 10,
            height: isCurrent ? 10 : 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isCurrent ? Colors.transparent : Colors.white,
              border: Border.all(
                color: Colors.white,
                width: isCurrent ? 2.0 : 0,
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Segmented step bar for the Generate Portfolio flow (Title Page,
/// Summary, Export). Done and current steps are filled.
class StepIndicatorLight extends StatelessWidget {
  const StepIndicatorLight({
    super.key,
    required this.currentStep,
    this.totalSteps = 3,
    this.onDark = false,
  });

  final int currentStep;
  final int totalSteps;

  /// Use white segments for the navy step header.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final on = onDark ? AppColors.gold : AppColors.primary;
    final off = onDark
        ? Colors.white.withValues(alpha: 0.22)
        : AppColors.cardBorder;
    return Row(
      children: List.generate(totalSteps, (index) {
        final active = index + 1 <= currentStep;
        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index < totalSteps - 1 ? 6 : 0),
            child: index + 1 == currentStep && !Motion.reduced(context)
                // The step you just reached fills from the left.
                ? Container(
                    height: 5,
                    decoration: BoxDecoration(
                      color: off,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    alignment: Alignment.centerLeft,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      // Waits for the page to arrive, then fills in 300ms.
                      duration: Motion.medium * 2,
                      curve: const Interval(0.5, 1, curve: Motion.enter),
                      builder: (context, fill, _) => FractionallySizedBox(
                        widthFactor: fill,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: on,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  )
                : AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    height: 5,
                    decoration: BoxDecoration(
                      color: active ? on : off,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
          ),
        );
      }),
    );
  }
}

/// Navy header for the Generate Portfolio steps: back button,
/// "Step N of 3", the step title and the segmented step bar.
class PortfolioStepHeader extends StatelessWidget {
  const PortfolioStepHeader({
    super.key,
    required this.step,
    required this.title,
    this.subtitle,
    this.onBack,
    this.totalSteps = 3,
  });

  final int step;
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      padding: EdgeInsets.fromLTRB(8, top + 4, 20, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: AppColors.heroGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                color: Colors.white,
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
              ),
              Text(
                'Step $step of $totalSteps',
                style: GoogleFonts.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                  color: AppColors.onHeroMuted,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: AppColors.onHeroMuted,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                StepIndicatorLight(
                  currentStep: step,
                  totalSteps: totalSteps,
                  onDark: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small uppercase label above a group of fields.
class FormGroupLabel extends StatelessWidget {
  const FormGroupLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.poppins(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}
