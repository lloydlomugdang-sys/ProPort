import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import 'widgets/auth_card_page.dart';
import 'widgets/auth_form_feedback.dart';
import 'package:flutter/services.dart';
import '../../services/api_client.dart';
import '../../services/auth_models.dart';
import '../../services/auth_scope.dart';
import '../main_screen.dart';
import 'new_password_screen.dart';
import '../../widgets/app_toast.dart';

class VerificationCodeScreen extends StatefulWidget {
  final String email;
  final VerificationPurpose purpose;

  const VerificationCodeScreen({
    super.key,
    required this.email,
    required this.purpose,
  });

  @override
  State<VerificationCodeScreen> createState() => _VerificationCodeScreenState();
}

class _VerificationCodeScreenState extends State<VerificationCodeScreen>
    with AuthFormFeedback<VerificationCodeScreen> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());
  bool _isLoading = false;
  bool _isResending = false;
  int _resendSeconds = 60;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    // Repaint so the box being typed in is highlighted.
    for (final node in _focusNodes) {
      node.addListener(() {
        if (mounted) setState(() {});
      });
    }
    _startResendTimer();
  }

  void _startResendTimer() {
    _resendSeconds = 60;
    _resendTimer?.cancel();
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_resendSeconds > 0) {
          _resendSeconds--;
        } else {
          timer.cancel();
        }
      });
    });
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  String get _otpValue => _controllers.map((c) => c.text).join();

  bool get _isComplete => _otpValue.length == 6;

  void _onDigitChanged(int index, String value) {
    if (value.length > 1) {
      final digits = value.replaceAll(RegExp(r'\D'), '');
      if (digits.isEmpty) return;
      for (int i = 0; i < 6 && i < digits.length; i++) {
        _controllers[i].text = digits[i];
      }
      final nextFocus = (digits.length < 6) ? digits.length : 5;
      _focusNodes[nextFocus].requestFocus();
      setState(() {});
      return;
    }

    if (value.isNotEmpty) {
      _controllers[index].text = value;
      if (index < 5) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
      }
    }
    setState(() {});
  }

  KeyEventResult _onKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[index].text.isEmpty && index > 0) {
        _controllers[index - 1].clear();
        _focusNodes[index - 1].requestFocus();
        setState(() {});
      } else {
        _controllers[index].clear();
        setState(() {});
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _handleContinue() async {
    if (_isLoading || _isResending || isRateLimited) return;
    if (!_isComplete) {
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message: 'Please enter the 6-digit code',
          kind: AppToastKind.error,
        ),
      );
      return;
    }
    setState(() => _isLoading = true);
    try {
      if (widget.purpose == VerificationPurpose.emailVerification) {
        await AuthScope.of(
          context,
        ).verifyEmail(email: widget.email, code: _otpValue);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          AppToast.build(
            message: 'Email verified. Welcome to GradPort!',
            kind: AppToastKind.success,
          ),
        );
        Navigator.of(context).pushAndRemoveUntil(
          PageRouteBuilder(
            settings: const RouteSettings(name: MainScreen.routeName),
            pageBuilder: (_, animation, _) => const MainScreen(),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
            transitionDuration: const Duration(milliseconds: 350),
          ),
          (route) => false,
        );
      } else {
        final resetToken = await AuthScope.of(
          context,
        ).verifyPasswordReset(email: widget.email, code: _otpValue);
        if (!mounted) return;
        Navigator.of(context).push(
          PageRouteBuilder(
            pageBuilder: (_, animation, _) =>
                NewPasswordScreen(resetToken: resetToken),
            transitionsBuilder: (_, animation, _, child) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position:
                      Tween<Offset>(
                        begin: const Offset(1, 0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOut,
                        ),
                      ),
                  child: child,
                ),
              );
            },
            transitionDuration: const Duration(milliseconds: 350),
          ),
        );
      }
    } on ApiException catch (error) {
      if (mounted) _showError(handleFormError(error));
    } catch (_) {
      _showError('Unable to verify the code right now. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleResend() async {
    if (_resendSeconds > 0 || _isResending || _isLoading || isRateLimited) {
      return;
    }
    setState(() => _isResending = true);
    try {
      final auth = AuthScope.of(context);
      if (widget.purpose == VerificationPurpose.emailVerification) {
        await auth.resendEmailVerification(email: widget.email);
      } else {
        await auth.resendPasswordReset(email: widget.email);
      }
      if (!mounted) return;
      _startResendTimer();
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message: 'Code resent to ${widget.email}',
          kind: AppToastKind.success,
          duration: const Duration(seconds: 2),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) _showError(handleFormError(error));
    } catch (_) {
      _showError('Unable to resend the code right now. Please try again.');
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        AppToast.build(message: message, kind: AppToastKind.error),
      );
  }

  @override
  Widget build(BuildContext context) {
    return AuthCardPage(
      title: 'Verification Code',
      subtitle: 'We sent a 6-digit code to ${widget.email}.',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Enter the code',
            style: GoogleFonts.poppins(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),

          const SizedBox(height: 12),

          Row(
            children: [
              for (var i = 0; i < 6; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _buildOtpBox(i)),
              ],
            ],
          ),

          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isLoading || _isResending || isRateLimited
                  ? null
                  : _handleContinue,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      'Continue',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),

          AuthRetryNotice(seconds: retrySeconds),
          const SizedBox(height: 18),

          Center(
            child: GestureDetector(
              onTap: _resendSeconds == 0 ? _handleResend : null,
              child: Text(
                _resendSeconds > 0
                    ? 'Resend Code (${_resendSeconds}s)'
                    : 'Resend Code',
                style: GoogleFonts.poppins(
                  color: _resendSeconds > 0
                      ? AppColors.textMuted
                      : AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  decoration: _resendSeconds == 0
                      ? TextDecoration.underline
                      : TextDecoration.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtpBox(int index) {
    final isFilled = _controllers[index].text.isNotEmpty;
    final isFocused = _focusNodes[index].hasFocus;
    return SizedBox(
      height: 56,
      child: Focus(
        onKeyEvent: (_, event) => _onKeyEvent(index, event),
        child: TextFormField(
          controller: _controllers[index],
          focusNode: _focusNodes[index],
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 1,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: GoogleFonts.poppins(
            color: AppColors.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
          decoration: InputDecoration(
            counterText: '',
            filled: true,
            fillColor: isFocused ? AppColors.primarySoft : Colors.white,
            contentPadding: EdgeInsets.zero,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(
                color: AppColors.inputBorder,
                width: 1.5,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color: isFilled ? AppColors.primary : AppColors.inputBorder,
                width: isFilled ? 1.8 : 1.5,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          onChanged: (value) => _onDigitChanged(index, value),
        ),
      ),
    );
  }
}
