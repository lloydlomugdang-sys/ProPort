import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../auth/widgets/auth_form_feedback.dart';
import '../../services/auth_scope.dart';
import '../../services/auth_service.dart';
import '../../constants/app_theme.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/motion.dart';
import '../../widgets/navy_header_page.dart';
import 'edit_profile_screen.dart';
import 'models/user_profile_model.dart';
import 'widgets/avatar_action_sheet.dart';
import 'widgets/profile_avatar.dart';
import 'widgets/profile_info_row.dart';
import '../../widgets/app_toast.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _loadStarted = false;
  bool _isLoading = true;
  bool _isAvatarLoading = false;
  String? _errorMessage;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadStarted) return;
    _loadStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadProfile());
  }

  Future<void> _loadProfile() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await AuthScope.of(context).fetchCurrentUser();
      if (!mounted) return;
      setState(() => _isLoading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = _safeErrorMessage(error);
      });
    }
  }

  Future<void> _onEditTap(UserProfile profile) async {
    await Navigator.push<void>(
      context,
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (_, _, _) => EditProfileScreen(profile: profile),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: SlideTransition(
            position:
                Tween<Offset>(
                  begin: const Offset(0.04, 0),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
                ),
            child: child,
          ),
        ),
      ),
    );
  }

  String _safeErrorMessage(Object error) {
    return authFormError(error);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final user = auth.user;
    final profile = user == null ? null : UserProfile.fromAuthUser(user);
    final ready = !_isLoading && _errorMessage == null && profile != null;

    return NavyHeaderPage(
      title: 'Profile',
      actions: [
        IconButton(
          icon: const Icon(
            Icons.edit_outlined,
            color: AppColors.primary,
            size: 20,
          ),
          style: IconButton.styleFrom(backgroundColor: Colors.white),
          onPressed: profile == null || _isLoading
              ? null
              : () => _onEditTap(profile),
          tooltip: 'Edit profile',
        ),
      ],
      expanded: ready
          ? _buildHeaderProfile(profile, auth)
          : (_isLoading ? const _HeaderSkeleton() : null),
      expandedHeight: ready || _isLoading ? 160 : null,
      fullBody: ready ? null : _buildState(),
      child: ready ? _buildDetails(profile) : null,
    );
  }

  Widget _buildHeaderProfile(UserProfile profile, AuthService auth) {
    return Column(
      children: [
        FadeSlideIn(
          offset: Offset.zero,
          scaleFrom: 0.85,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: const BoxDecoration(
              color: AppColors.gold,
              shape: BoxShape.circle,
            ),
            child: ProfileAvatar(
              size: 92,
              avatarBytes: auth.avatarBytes,
              initials: profile.initials,
              showEditBadge: true,
              isLoading: _isAvatarLoading,
              onTap: () => _handleAvatarTap(auth),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          profile.fullName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1.25,
          ),
        ),
      ],
    );
  }

  Future<void> _handleAvatarTap(AuthService auth) async {
    await showAvatarActionSheet(
      context: context,
      authService: auth,
      onLoadingChanged: (loading) {
        if (mounted) setState(() => _isAvatarLoading = loading);
      },
      onFeedback: (message, {bool isError = false}) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          AppToast.build(
            message: message,
            kind: isError ? AppToastKind.error : AppToastKind.success,
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
  }

  Widget _buildState() {
    if (_isLoading) return const ProfileDetailsSkeleton();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _errorMessage ?? 'Unable to load your profile.',
              style: AppTextStyles.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _loadProfile,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetails(UserProfile profile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(
          delay: const Duration(milliseconds: 80),
          child: _group('Academic', [
            ProfileInfoRow(
              icon: Icons.school_outlined,
              label: 'Program',
              value: profile.program.trim().isEmpty
                  ? 'Program not set'
                  : profile.program,
            ),
            ProfileInfoRow(
              icon: Icons.calendar_today_outlined,
              label: 'Year level',
              value: profile.yearLevel.trim().isEmpty
                  ? 'Year level not set'
                  : profile.yearLevel,
            ),
            ProfileInfoRow(
              icon: Icons.account_balance_outlined,
              label: 'School',
              value: profile.school.trim().isEmpty
                  ? 'School not set'
                  : profile.school,
              isLast: true,
              isLocked: true,
            ),
          ]),
        ),
        const SizedBox(height: 18),
        FadeSlideIn(
          delay: const Duration(milliseconds: 160),
          child: _group('Account', [
            ProfileInfoRow(
              icon: Icons.email_outlined,
              label: 'Email',
              value: profile.email,
              isLast: true,
            ),
          ]),
        ),
      ],
    );
  }

  Widget _group(String title, List<Widget> rows) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.textMuted,
            ),
          ),
        ),
        Container(
          decoration: AppTheme.card(radius: 16),
          child: Column(children: rows),
        ),
      ],
    );
  }
}

/// Avatar and name placeholders in the navy header while the profile loads.
class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton();

  @override
  Widget build(BuildContext context) {
    final fill = Colors.white.withValues(alpha: 0.14);
    return Column(
      children: [
        Container(
          width: 98,
          height: 98,
          decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
        ),
        const SizedBox(height: 14),
        Container(
          width: 150,
          height: 18,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ],
    );
  }
}
