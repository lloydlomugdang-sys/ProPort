import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../widgets/motion.dart';

/// Asks before leaving a screen that still has unsaved edits.
///
/// [hasChanges] is checked when the student tries to leave (system back,
/// the app bar back button, or a swipe), so edits made inside text fields
/// that never trigger a rebuild are still caught.
class UnsavedChangesGuard extends StatelessWidget {
  const UnsavedChangesGuard({
    super.key,
    required this.hasChanges,
    required this.child,
    this.title = 'Discard changes?',
    this.message =
        'You have unsaved changes. If you leave now, they will be lost.',
    this.leaveLabel = 'Discard',
  });

  final bool Function() hasChanges;
  final Widget child;
  final String title;
  final String message;
  final String leaveLabel;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!hasChanges() || await confirmLeave(context)) {
          navigator.pop(result);
        }
      },
      child: child,
    );
  }

  Future<bool> confirmLeave(BuildContext context) async {
    final leave = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('unsaved-changes-dialog'),
        backgroundColor: AppColors.surface,
        title: Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          message,
          style: GoogleFonts.poppins(
            fontSize: 13.5,
            color: AppColors.textSecondary,
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('unsaved-changes-stay'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Keep Editing'),
          ),
          TextButton(
            key: const Key('unsaved-changes-leave'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: Text(leaveLabel),
          ),
        ],
      ),
    );
    return leave == true;
  }
}
