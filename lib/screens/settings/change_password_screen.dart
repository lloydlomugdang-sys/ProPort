// LOCATION: lib/screens/settings/change_password_screen.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_theme.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/grad_app_bar.dart';
import '../auth/login_screen.dart';
import '../auth/forgot_password_screen.dart';
import '../auth/widgets/auth_form_feedback.dart';
import '../../services/auth_scope.dart';
import '../../services/form_validation.dart';
import 'widgets/password_field.dart';

/// Change Password screen — matches wireframe exactly.
/// Dark teal card with 3 password fields + Forgot Password link.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen>
    with
        SingleTickerProviderStateMixin,
        AuthFormFeedback<ChangePasswordScreen> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _isSaving = false;

  late final AnimationController _entranceCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _fadeAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
    _slideAnim = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(
          CurvedAnimation(parent: _entranceCtrl, curve: Curves.easeOutCubic),
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _entranceCtrl.forward();
    });
  }

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    _entranceCtrl.dispose();
    super.dispose();
  }

  // Validate locally; report success only after the server commits the change.
  Future<void> _onSave() async {
    if (_isSaving || isRateLimited) return;
    final current = _currentCtrl.text;
    final newPw = _newCtrl.text;
    final confirm = _confirmCtrl.text;

    if (current.isEmpty) {
      _showError('Current Password is required.');
      return;
    }
    if (newPw.isEmpty) {
      _showError('New Password is required.');
      return;
    }
    final passwordError = newPasswordError(newPw);
    if (passwordError != null) {
      _showError(passwordError);
      return;
    }
    if (confirm.isEmpty) {
      _showError('Please confirm your new password.');
      return;
    }
    if (newPw != confirm) {
      _showError('Passwords do not match.');
      return;
    }

    setState(() => _isSaving = true);
    try {
      await AuthScope.of(
        context,
      ).changePassword(currentPassword: current, newPassword: newPw);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          builder: (_) => const LoginScreen(
            initialMessage:
                'Password updated. Please log in with your new password.',
          ),
        ),
        (_) => false,
      );
    } catch (error) {
      if (mounted) _showError(handleFormError(error));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _onForgotPassword() {
    if (_isSaving) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ForgotPasswordScreen()),
    );
  }

  Future<void> _logout() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await AuthScope.of(context).logout();
    } catch (_) {
      // Local tokens are cleared by AuthService even when revocation is offline.
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: GoogleFonts.poppins(fontSize: 13, color: Colors.white),
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const GradBackAppBar(title: 'Change Password'),
      body: Column(
        children: [
          Expanded(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: _slideAnim,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // ── White card, like Log In ────────────────
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                        decoration: AppTheme.card(radius: 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.lock_outline_rounded,
                                    color: AppColors.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Update your password',
                                        style: GoogleFonts.poppins(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        '8+ characters, with A-Z, a-z and 0-9.',
                                        style: GoogleFonts.poppins(
                                          fontSize: 12,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),
                            // Current password
                            PasswordField(
                              controller: _currentCtrl,
                              label: 'Current password',
                              hint: 'Enter current password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 16),

                            // New password
                            PasswordField(
                              controller: _newCtrl,
                              label: 'New password',
                              hint: 'Enter new password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 16),

                            // Confirm password
                            PasswordField(
                              controller: _confirmCtrl,
                              label: 'Confirm Password',
                              hint: 'Re-enter new password',
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _onSave(),
                            ),

                            const SizedBox(height: 10),
                            // Forgot password link
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _onForgotPassword,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Forgot your password?',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            PrimaryButton(
                              label: 'Save Password',
                              isLoading: _isSaving,
                              onPressed: () {
                                if (!isRateLimited) _onSave();
                              },
                              height: 52,
                            ),
                          ],
                        ),
                      ),
                      AuthRetryNotice(seconds: retrySeconds),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Log out button — pinned above bottom nav ───────────
          if (MediaQuery.viewInsetsOf(context).bottom == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: _OutlineLogoutButton(onTap: _logout),
            ),
        ],
      ),
    );
  }
}

// ─── Outline logout button (reused on Change Password screen) ─────────────────
class _OutlineLogoutButton extends StatelessWidget {
  const _OutlineLogoutButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
        icon: const Icon(Icons.logout_rounded, size: 18),
        label: Text(
          'Log out',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.danger,
          ),
        ),
      ),
    );
  }
}
