import 'package:flutter/material.dart';

import '../../../constants/app_colors.dart';
import '../../../constants/app_text_styles.dart';
import '../../../services/appearance_controller.dart';
import '../../../widgets/theme_reveal.dart';
import '../../../utils/haptics.dart';

/// Settings row for System, Light or Dark colors. The choice applies at once
/// and is remembered after the app restarts.
class AppearancePicker extends StatelessWidget {
  const AppearancePicker({super.key});

  static const _icons = {
    AppearanceMode.system: Icons.brightness_auto_outlined,
    AppearanceMode.light: Icons.light_mode_outlined,
    AppearanceMode.dark: Icons.dark_mode_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final controller = AppearanceScope.of(context);
    final selected = controller.mode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.palette_outlined,
                  size: 20,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      selected == AppearanceMode.system
                          ? 'Follows your phone\'s setting'
                          : '${selected.label} mode',
                      style: AppTextStyles.labelMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Row(
              children: [
                for (final mode in AppearanceMode.values)
                  Expanded(
                    child: _Segment(
                      key: Key('appearance-${mode.name}'),
                      icon: _icons[mode]!,
                      label: mode.label,
                      selected: mode == selected,
                      onTap: (at) {
                        if (mode == selected) return;
                        AppHaptics.selection();
                        final reveal = ThemeReveal.maybeOf(context);
                        if (reveal == null) {
                          controller.setMode(mode);
                        } else {
                          reveal.run(at, () => controller.setMode(mode));
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;

  /// Called with where the finger lifted, so the theme reveal starts there.
  final ValueChanged<Offset> onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label theme',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => onTap(details.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: 40,
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryFill : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.labelLarge.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
