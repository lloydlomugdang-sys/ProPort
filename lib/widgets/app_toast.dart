import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_text_styles.dart';
import '../utils/haptics.dart';

enum AppToastKind { info, success, error }

/// The app's floating message: dark bar, a colored icon that says whether it
/// worked, and an optional action. Use [AppToast.build] inside
/// `ScaffoldMessenger.of(context).showSnackBar(...)`.
abstract final class AppToast {
  static SnackBar build({
    required String message,
    AppToastKind kind = AppToastKind.info,
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 4),
  }) {
    switch (kind) {
      case AppToastKind.success:
        AppHaptics.success();
      case AppToastKind.error:
        AppHaptics.error();
      case AppToastKind.info:
        break;
    }
    final (IconData icon, Color color) = switch (kind) {
      AppToastKind.success => (Icons.check_rounded, AppColors.success),
      AppToastKind.error => (Icons.priority_high_rounded, AppColors.danger),
      AppToastKind.info => (Icons.info_outline_rounded, AppColors.secondary),
    };
    return SnackBar(
      duration: duration,
      action: action,
      content: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            // Light mode: white glyph on the colored dot. Dark mode's dots are
            // lighter, so the glyph takes the bar's dark color instead.
            child: Icon(
              icon,
              size: 15,
              color: AppColors.isDark
                  ? AppColors.snackBackground
                  : Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.bodySmall.copyWith(
                color: Colors.white,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Shows a toast, replacing any that is already on screen.
  static void show(
    BuildContext context,
    String message, {
    AppToastKind kind = AppToastKind.info,
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 4),
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        build(message: message, kind: kind, action: action, duration: duration),
      );
  }
}
