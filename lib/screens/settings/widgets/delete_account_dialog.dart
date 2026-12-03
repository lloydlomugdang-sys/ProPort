import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../constants/app_colors.dart';
import '../../../services/auth_scope.dart';
import '../../../services/college_report_scope.dart';
import '../../auth/widgets/auth_form_feedback.dart';
import '../../../widgets/motion.dart';

/// Confirms permanent account deletion with the student's password.
///
/// Returns true once the server has deleted the account and the local
/// session is cleared; the caller then leaves for the login screen.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key});

  static Future<bool> show(BuildContext context) async =>
      await showAppDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const DeleteAccountDialog(),
      ) ==
      true;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _passwordCtrl = TextEditingController();
  bool _hidden = true;
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final password = _passwordCtrl.text;
    if (password.isEmpty) {
      setState(() => _error = 'Enter your password to confirm.');
      return;
    }
    final auth = AuthScope.of(context);
    final report = CollegeReportScope.maybeOf(context);
    final ownerId = auth.user?.id;
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await auth.deleteAccount(password: password);
      if (ownerId != null) await report?.discardDraftFor(ownerId);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = authFormError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final body = GoogleFonts.poppins(
      fontSize: 13.5,
      color: AppColors.textSecondary,
      height: 1.5,
    );
    return PopScope(
      canPop: !_deleting,
      child: AlertDialog(
        key: const Key('delete-account-dialog'),
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete your account?',
          style: GoogleFonts.poppins(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.danger,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This permanently deletes your profile, uploaded files, '
                'portfolios and College Report answers. It cannot be undone.',
                style: body,
              ),
              const SizedBox(height: 6),
              Text(
                'Save any portfolio you want to keep before continuing.',
                style: body,
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('delete-account-password'),
                controller: _passwordCtrl,
                obscureText: _hidden,
                enabled: !_deleting,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _delete(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: 'Password',
                  errorText: _error,
                  errorMaxLines: 3,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    icon: Icon(
                      _hidden
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () => setState(() => _hidden = !_hidden),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const Key('delete-account-cancel'),
            onPressed: _deleting ? null : () => Navigator.pop(context, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.poppins(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            key: const Key('delete-account-confirm'),
            onPressed: _deleting ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: _deleting
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.danger,
                    ),
                  )
                : Text(
                    'Delete Permanently',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
