// LOCATION: lib/screens/settings/settings_screen.dart
// REPLACE the existing file entirely.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../services/appearance_controller.dart';
import '../../services/auth_scope.dart';
import '../../widgets/motion.dart';
import '../../widgets/navy_header_page.dart';
import '../auth/login_screen.dart';
import 'change_password_screen.dart';
import 'help_center_screen.dart';
import 'about_screen.dart';
import 'widgets/appearance_picker.dart';
import 'widgets/delete_account_dialog.dart';
import 'widgets/settings_tile.dart';
import 'widgets/settings_section.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return NavyHeaderPage(
      title: 'Settings',
      subtitle: 'Account, theme, help and app info',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(
            child: SettingsSection(
              title: 'Account Settings',
              children: [
                SettingsTile(
                  icon: Icons.lock_outline_rounded,
                  label: 'Change Password',
                  onTap: () => Navigator.push(
                    context,
                    _slideRoute(const ChangePasswordScreen()),
                  ),
                ),
                SettingsTile(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete Account',
                  iconColor: AppColors.danger,
                  labelColor: AppColors.danger,
                  isLast: true,
                  onTap: () => _confirmDeleteAccount(context),
                ),
              ],
            ),
          ),
          if (AppearanceScope.maybeOf(context) != null) ...[
            const SizedBox(height: 20),
            const FadeSlideIn(
              delay: Duration(milliseconds: 40),
              child: SettingsSection(
                title: 'Appearance',
                children: [AppearancePicker()],
              ),
            ),
          ],
          const SizedBox(height: 20),
          FadeSlideIn(
            delay: const Duration(milliseconds: 80),
            child: SettingsSection(
              title: 'Support & About',
              children: [
                SettingsTile(
                  icon: Icons.help_outline_rounded,
                  label: 'Help Center',
                  onTap: () => Navigator.push(
                    context,
                    _slideRoute(const HelpCenterScreen()),
                  ),
                ),
                SettingsTile(
                  icon: Icons.info_outline_rounded,
                  label: 'About GradPort',
                  isLast: true,
                  onTap: () =>
                      Navigator.push(context, _slideRoute(const AboutScreen())),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          FadeSlideIn(
            delay: const Duration(milliseconds: 160),
            child: SettingsSection(
              title: 'Session',
              children: [
                SettingsTile(
                  icon: Icons.logout_rounded,
                  label: 'Log out',
                  iconColor: AppColors.danger,
                  labelColor: AppColors.danger,
                  showChevron: false,
                  isLast: true,
                  onTap: () => _confirmLogout(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: Text(
              'GradPort v2.0.0',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Navigation helper ────────────────────────────────────────────────────
  PageRoute _slideRoute(Widget screen) {
    return PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => screen,
      transitionsBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.04, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    );
  }

  // ─── Logout confirmation ──────────────────────────────────────────────────
  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Log Out',
          style: GoogleFonts.poppins(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Are you sure you want to log out?',
          style: GoogleFonts.poppins(
            fontSize: 14,
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(dialogContext);
              final authService = AuthScope.of(context);
              try {
                await authService.logout();
              } catch (_) {
                // Local logout and navigation still succeed when offline.
              }
              if (!context.mounted) return;
              Navigator.pushAndRemoveUntil(
                context,
                PageRouteBuilder(
                  transitionDuration: const Duration(milliseconds: 400),
                  pageBuilder: (_, _, _) => const LoginScreen(),
                  transitionsBuilder: (_, anim, _, child) =>
                      FadeTransition(opacity: anim, child: child),
                ),
                (route) => false,
              );
            },
            child: Text(
              'Log Out',
              style: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Delete account ───────────────────────────────────────────────────────
  Future<void> _confirmDeleteAccount(BuildContext context) async {
    final deleted = await DeleteAccountDialog.show(context);
    if (!deleted || !context.mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute<void>(
        builder: (_) => const LoginScreen(
          initialMessage: 'Your account and all of its data were deleted.',
        ),
      ),
      (route) => false,
    );
  }
}
