import 'package:flutter/material.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_text_styles.dart';
import '../../../widgets/motion.dart';

/// The password rules the app already enforces, ticked off while the student
/// types: 8+ characters, an uppercase letter, a lowercase letter, a number.
class PasswordRulesChecklist extends StatelessWidget {
  const PasswordRulesChecklist({super.key, required this.controller});

  final TextEditingController controller;

  static final _rules = <(String, bool Function(String))>[
    ('8+ characters', (p) => p.length >= 8),
    ('Uppercase (A-Z)', (p) => RegExp(r'[A-Z]').hasMatch(p)),
    ('Lowercase (a-z)', (p) => RegExp(r'[a-z]').hasMatch(p)),
    ('Number (0-9)', (p) => RegExp(r'[0-9]').hasMatch(p)),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Wrap(
          spacing: 14,
          runSpacing: 6,
          children: [
            for (final (label, passes) in _rules)
              _Rule(label: label, met: passes(value.text)),
          ],
        ),
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.label, required this.met});

  final String label;
  final bool met;

  @override
  Widget build(BuildContext context) {
    final color = met ? AppColors.statusCompleteText : AppColors.textMuted;
    return Semantics(
      label: '$label, ${met ? 'done' : 'not yet'}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Motion.enter,
            switchOutCurve: Curves.easeOut,
            // Fade plus a small grow, never from scale 0.
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                child: child,
              ),
            ),
            child: Icon(
              met ? Icons.check_circle_rounded : Icons.circle_outlined,
              key: ValueKey(met),
              size: 16,
              color: color,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(
              fontSize: 12,
              color: color,
              fontWeight: met ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
