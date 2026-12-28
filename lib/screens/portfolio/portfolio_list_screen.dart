import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../constants/app_theme.dart';
import '../../utils/display_format.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/motion.dart';
import '../../services/api_client.dart';
import '../../services/portfolio_scope.dart';
import '../../services/portfolio_service.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/primary_button.dart';
import 'models/portfolio_models.dart';
import 'assessment_list_screen.dart';
import 'portfolio_info_screen.dart';
import 'portfolio_preview_screen.dart';
import '../../widgets/app_toast.dart';
import '../../utils/haptics.dart';

class PortfolioListScreen extends StatefulWidget {
  const PortfolioListScreen({super.key});

  static const routeName = '/my-portfolios';

  static void returnToList(BuildContext context) {
    final navigator = Navigator.of(context);
    var foundList = false;
    navigator.popUntil((route) {
      foundList = route.settings.name == routeName;
      return foundList || route.isFirst;
    });
    // The Generate action can now start directly from Home, without a list
    // underneath it. Open the same history screen after closing that flow.
    if (!foundList) {
      navigator.push<void>(
        MaterialPageRoute(
          settings: const RouteSettings(name: routeName),
          builder: (_) => const PortfolioListScreen(),
        ),
      );
    }
  }

  @override
  State<PortfolioListScreen> createState() => _PortfolioListScreenState();
}

class _PortfolioListScreenState extends State<PortfolioListScreen> {
  // Each portfolio card plays its entrance once.
  final _entrances = EntranceMemory();
  bool _loadStarted = false;
  String? _errorMessage;
  String? _openingId;
  String? _deletingId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadStarted) return;
    _loadStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    setState(() => _errorMessage = null);
    try {
      await PortfolioScope.of(context).loadPortfolios(force: force);
    } on ApiException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'Unable to load portfolios. Please try again.',
        );
      }
    }
  }

  Future<void> _create() async {
    await Navigator.push<Object?>(
      context,
      MaterialPageRoute(builder: (_) => const PortfolioInfoScreen()),
    );
  }

  Future<void> _view(PortfolioRecord portfolio) async {
    if (_openingId != null) return;
    setState(() => _openingId = portfolio.id);
    try {
      final loaded = await PortfolioScope.of(
        context,
      ).getPortfolio(portfolio.id);
      if (!mounted) return;
      final exporter = PortfolioScope.exporterOf(context);
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => PortfolioPreviewScreen(
            portfolioInfo: loaded.info,
            exporter: exporter,
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, isError: true);
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Unable to open the portfolio. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _openingId = null);
    }
  }

  Future<void> _edit(PortfolioRecord portfolio) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PortfolioInfoScreen(portfolio: portfolio),
      ),
    );
    if (saved == true && mounted) {
      _showMessage('Portfolio updated successfully.');
    }
  }

  Future<void> _editAssessments(PortfolioRecord portfolio) async {
    final saved = await Navigator.push<PortfolioRecord>(
      context,
      AppRoute.fade(AssessmentListScreen(portfolio: portfolio)),
    );
    if (saved != null && mounted) _showMessage('Assessment list saved.');
  }

  Future<void> _delete(PortfolioRecord portfolio) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Delete Portfolio', style: AppTextStyles.h3),
        content: Text(
          'Delete this portfolio? This action cannot be undone.',
          style: AppTextStyles.bodySmall,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              'Delete',
              style: AppTextStyles.labelLarge.copyWith(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    AppHaptics.destructive();

    setState(() => _deletingId = portfolio.id);
    try {
      await PortfolioScope.of(context).deletePortfolio(portfolio.id);
      if (mounted) _showMessage('Portfolio deleted successfully.');
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, isError: true);
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Unable to delete the portfolio. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _deletingId = null);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        AppToast.build(
          message: message,
          kind: isError ? AppToastKind.error : AppToastKind.success,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final service = PortfolioScope.of(context);
    final portfolios = service.portfolios;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const GradBackAppBar(title: 'My Portfolios'),
      body: Column(
        children: [
          Expanded(child: _buildContent(service, portfolios)),
          if (portfolios.isNotEmpty)
            BottomActionBar(
              child: PrimaryButton(
                label: 'Create Portfolio',
                icon: Icons.add_rounded,
                onPressed: _create,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(
    PortfolioService service,
    List<PortfolioRecord> portfolios,
  ) {
    if (service.isLoading && !service.hasLoaded) {
      return const PortfolioListSkeleton(key: Key('portfolio-loading'));
    }

    if (_errorMessage != null && portfolios.isEmpty) {
      return Center(
        key: const Key('portfolio-error'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                size: 48,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall,
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => _load(force: true),
                child: const Text('Try Again'),
              ),
            ],
          ),
        ),
      );
    }

    if (portfolios.isEmpty) {
      return EmptyState(
        key: const Key('portfolio-empty'),
        message: 'No portfolios yet.',
        subtitle: 'Create one to save your portfolio title-page information.',
        icon: Icons.description_outlined,
        actionLabel: 'Create Portfolio',
        onAction: _create,
      );
    }

    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      color: AppColors.primary,
      child: ListView.separated(
        key: const Key('portfolio-list'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        itemCount: portfolios.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, index) => FadeSlideIn(
          animate: index < 6 && _entrances.firstTime(portfolios[index].id),
          delay: Motion.stagger(index, stepMs: 50),
          child: _PortfolioCard(
            portfolio: portfolios[index],
            isOpening: _openingId == portfolios[index].id,
            isDeleting: _deletingId == portfolios[index].id,
            onView: () => _view(portfolios[index]),
            onEdit: () => _edit(portfolios[index]),
            onAssessments: () => _editAssessments(portfolios[index]),
            onDelete: () => _delete(portfolios[index]),
          ),
        ),
      ),
    );
  }
}

class _PortfolioCard extends StatelessWidget {
  const _PortfolioCard({
    required this.portfolio,
    required this.isOpening,
    required this.isDeleting,
    required this.onView,
    required this.onEdit,
    required this.onAssessments,
    required this.onDelete,
  });

  final PortfolioRecord portfolio;
  final bool isOpening;
  final bool isDeleting;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onAssessments;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final info = portfolio.info;
    final course = info.course.trim();
    final chips = [
      if (info.courseCode.trim().isNotEmpty) info.courseCode.trim(),
      if (info.yearAndSection.trim().isNotEmpty) info.yearAndSection.trim(),
      if (info.semesterAndYear.trim().isNotEmpty) info.semesterAndYear.trim(),
    ];
    final muted = GoogleFonts.poppins(
      fontSize: 12,
      color: AppColors.textSecondary,
    );

    return Container(
      key: Key('portfolio-${portfolio.id}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 10),
      decoration: AppTheme.card(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.goldSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.auto_stories_outlined,
                  color: AppColors.goldText,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      course.isEmpty ? 'Course not provided' : course,
                      style: GoogleFonts.poppins(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    if (info.instructorName.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(info.instructorName, style: muted),
                    ],
                    if (info.formattedSchedule.trim().isNotEmpty)
                      Text(info.formattedSchedule, style: muted),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                key: Key('menu-${portfolio.id}'),
                tooltip: 'More options',
                enabled: !isDeleting,
                icon: isDeleting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.more_vert_rounded, color: AppColors.textMuted),
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'assessments') onAssessments();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    key: Key('edit-${portfolio.id}'),
                    value: 'edit',
                    child: const _MenuRow(
                      icon: Icons.edit_outlined,
                      label: 'Edit details',
                    ),
                  ),
                  PopupMenuItem(
                    key: Key('assessments-${portfolio.id}'),
                    value: 'assessments',
                    child: const _MenuRow(
                      icon: Icons.checklist_rounded,
                      label: 'Assessment list',
                    ),
                  ),
                  PopupMenuItem(
                    key: Key('delete-${portfolio.id}'),
                    value: 'delete',
                    child: _MenuRow(
                      icon: Icons.delete_outline_rounded,
                      label: 'Delete',
                      color: AppColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (index, chip) in chips.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: index == 0 && info.courseCode.trim().isNotEmpty
                          ? AppColors.primarySoft
                          : AppColors.background,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      chip,
                      style: GoogleFonts.poppins(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: index == 0 && info.courseCode.trim().isNotEmpty
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Container(height: 1, color: AppColors.divider),
          Padding(
            padding: const EdgeInsets.only(top: 8, right: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Updated ${formatShortDate(portfolio.updatedAt.toLocal())}',
                    style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: Key('view-${portfolio.id}'),
                  onPressed: isOpening ? null : onView,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: isOpening
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('View'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? AppColors.textPrimary;
    return Row(
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 10),
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}
