// LOCATION: lib/widgets/stat_card.dart

import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';
import '../constants/app_theme.dart';
import 'count_up_text.dart';
import 'motion.dart';

/// "Total Files: 43" stat card shown on the Dashboard.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.onTap,
    this.iconColor,
    this.iconBackgroundColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? iconBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final iColor = iconColor ?? AppColors.primary;
    final iBg = iconBackgroundColor ?? iColor.withValues(alpha: 0.08);
    return PressableScale(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.card(radius: 16),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: iBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: iColor, size: 24),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: AppColors.textSecondary,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (int.tryParse(value) case final number?)
                    CountUpText(number, style: AppTextStyles.statNumber)
                  else
                    Text(value, style: AppTextStyles.statNumber),
                ],
              ),
              const Spacer(),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}
