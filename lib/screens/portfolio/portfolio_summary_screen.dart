// LOCATION: lib/screens/portfolio/portfolio_summary_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/category_icons.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_theme.dart';
import '../../services/portfolio_template.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/motion.dart';
import '../../widgets/primary_button.dart';
import 'assessment_list_screen.dart';
import 'models/assessment_list.dart';
import 'models/portfolio_models.dart';
import 'portfolio_export_screen.dart';
import 'widgets/section_counter_row.dart';
import 'widgets/step_indicator.dart';
import 'widgets/portfolio_documents_builder.dart';
import 'widgets/portfolio_creative_titles.dart';
import 'customize_portfolio_format_screen.dart';

/// Screen 2 of 3 — Portfolio Summary.
/// Displays total items and a breakdown of sections included.
/// Uses the authenticated user's current document counts.
class PortfolioSummaryScreen extends StatefulWidget {
  const PortfolioSummaryScreen({super.key, required this.portfolio});

  final PortfolioRecord portfolio;

  @override
  State<PortfolioSummaryScreen> createState() => _PortfolioSummaryScreenState();
}

class _PortfolioSummaryScreenState extends State<PortfolioSummaryScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;
  late PortfolioRecord _portfolio;

  @override
  void initState() {
    super.initState();
    _portfolio = widget.portfolio;
    _entranceCtrl = AnimationController(vsync: this, duration: Motion.medium);
    _fadeAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
    _slideAnim = Tween<Offset>(begin: const Offset(0.04, 0), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _entranceCtrl,
            curve: const Interval(0.0, 1.0, curve: Motion.enter),
          ),
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _entranceCtrl.forward();
    });
  }

  bool _isNavigating = false;
  bool _countsReady = false;

  @override
  void dispose() {
    _entranceCtrl.dispose();
    super.dispose();
  }

  void _onNext() async {
    if (_isNavigating) return;
    _isNavigating = true;
    try {
      await Navigator.push(
        context,
        AppRoute.step(PortfolioExportScreen(portfolioInfo: _portfolio.info)),
      );
    } finally {
      if (mounted) _isNavigating = false;
    }
  }

  Future<void> _openCustomize(PortfolioTemplate template) async {
    final saved = await Navigator.push<PortfolioRecord>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomizePortfolioFormatScreen(
          portfolio: _portfolio,
          baseTemplate: template,
        ),
      ),
    );
    if (mounted && saved != null) setState(() => _portfolio = saved);
  }

  Future<void> _openAssessmentList() async {
    final saved = await Navigator.push<PortfolioRecord>(
      context,
      AppRoute.fade(AssessmentListScreen(portfolio: _portfolio)),
    );
    if (!mounted || saved == null) return;
    setState(() => _portfolio = saved);
    AppToast.show(
      context,
      'Assessment list saved.',
      kind: AppToastKind.success,
    );
  }

  Future<void> _openCreativeTitles(PortfolioTemplate template) async {
    final saved = await showAppDialog<PortfolioRecord>(
      context: context,
      builder: (_) => PortfolioCreativeTitlesDialog(
        portfolio: _portfolio,
        template: template,
      ),
    );
    if (mounted && saved != null) setState(() => _portfolio = saved);
  }

  @override
  Widget build(BuildContext context) {
    final course = _portfolio.info.course.trim();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        // Next appears once the real counts are loaded.
        bottomNavigationBar: _countsReady
            ? BottomActionBar(
                child: PrimaryButton(
                  label: 'Next',
                  onPressed: _onNext,
                  height: 52,
                ),
              )
            : null,
        body: Column(
          children: [
            PortfolioStepHeader(
              step: 2,
              title: 'Portfolio Summary',
              subtitle: course.isEmpty ? null : course,
              onBack: () => Navigator.pop(context),
            ),
            Expanded(
              child: FadeTransition(
                opacity: _fadeAnim,
                child: SlideTransition(
                  position: _slideAnim,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                    child: PortfolioDocumentsBuilder(
                      overrides: _portfolio.info.templateOverrides,
                      builder: (documents, template) {
                        final summary = PortfolioSummary.fromDocumentSummary(
                          documents.summary,
                          template,
                        );
                        if (!_countsReady) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) setState(() => _countsReady = true);
                          });
                        }
                        final hasCreativeTitles = template.enabledSections.any(
                          (s) => s.generateCreativeTitle,
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSummaryCard(summary),
                            const SizedBox(height: 14),
                            _buildSectionsCard(summary),
                            const SizedBox(height: 14),
                            // Printed inside Accomplishments, so it is only
                            // offered while that section is in the format.
                            if (template.section('accomplishments')?.enabled ==
                                true) ...[
                              _AssessmentListTile(
                                list: _portfolio.info.assessmentList,
                                onTap: _openAssessmentList,
                              ),
                              const SizedBox(height: 10),
                            ],
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: _ToolTile(
                                      key: const Key(
                                        'customize-portfolio-format-button',
                                      ),
                                      icon: Icons.tune_rounded,
                                      label: 'Customize Portfolio Format',
                                      gold: true,
                                      onTap: () => _openCustomize(template),
                                    ),
                                  ),
                                  if (hasCreativeTitles) ...[
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: _ToolTile(
                                        icon: categoryIcon('creative-title'),
                                        label: 'Edit Section Creative Titles',
                                        onTap: () =>
                                            _openCreativeTitles(template),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Total items and schedule ──────────────────────────────────────────────
  Widget _buildSummaryCard(PortfolioSummary summary) {
    final schedule = _portfolio.info.formattedSchedule;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: AppTheme.card(radius: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total Items',
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (schedule.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 15,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          schedule,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              summary.totalItems.toString(),
              key: const Key('portfolio-total-items'),
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Sections Included card ────────────────────────────────────────────────
  Widget _buildSectionsCard(PortfolioSummary summary) {
    return Container(
      decoration: AppTheme.card(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              'Sections Included',
              style: GoogleFonts.poppins(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          Container(height: 1, color: AppColors.divider),
          ...summary.sections.asMap().entries.map((entry) {
            final isLast = entry.key == summary.sections.length - 1;
            return SectionCounterRow(
              key: ValueKey('section-${entry.value.name}'),
              name: entry.value.name,
              count: entry.value.count,
              isLast: isLast,
            );
          }),
        ],
      ),
    );
  }
}

/// Opens the Assessment List and shows how much of it is filled in.
class _AssessmentListTile extends StatelessWidget {
  const _AssessmentListTile({required this.list, required this.onTap});

  final List<AssessmentYear> list;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressableScale(
    child: Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const Key('assessment-list-button'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(14),
          decoration: AppTheme.card(radius: 16),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.checklist_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Assessment List',
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    Text(
                      list.isEmpty
                          ? 'List your assessments by year level and course'
                          : list.totalsLabel,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Tile for the format tools under the section list.
class _ToolTile extends StatelessWidget {
  const _ToolTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.gold = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: AppTheme.card(radius: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: gold ? AppColors.goldSoft : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: gold ? AppColors.goldText : AppColors.primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
