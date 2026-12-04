import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/category_icons.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../constants/app_theme.dart';
import '../../services/auth_models.dart';
import '../../services/auth_scope.dart';
import '../../services/document_models.dart';
import '../../services/document_scope.dart';
import '../../services/document_service.dart';
import '../../services/college_report_scope.dart';
import '../../widgets/app_skeleton.dart';
import '../../widgets/section_header.dart';
import '../../widgets/tracker_row.dart';
import '../../widgets/stat_card.dart';
import '../../widgets/motion.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/pull_refresh_indicator.dart';
import '../../widgets/tab_reselect.dart';
import '../../widgets/count_up_text.dart';
import '../portfolio/portfolio_list_screen.dart';
import '../portfolio/portfolio_info_screen.dart';
import '../files/files_screen.dart';
import '../files/document_ocr_screen.dart';
import '../files/document_pdf_screen.dart';
import '../../utils/display_format.dart';
import '../profile/widgets/profile_avatar.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _documentLoadRequested = false;

  /// Drives the iOS-style header: the large header moves and fades as the
  /// page scrolls, and a compact navy bar takes over at the top.
  final ScrollController _scroll = ScrollController();

  /// Scroll distance over which the compact bar fades in.
  static const double _collapseStart = 96;
  static const double _collapseEnd = 150;

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  @override
  void initState() {
    super.initState();
    TabReselect.signal.addListener(_onTabReselected);
  }

  void _onTabReselected() {
    if (TabReselect.signal.value.$1 == 0 && mounted) {
      TabReselect.scrollToTop(context, _scroll);
    }
  }

  @override
  void dispose() {
    TabReselect.signal.removeListener(_onTabReselected);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_documentLoadRequested) return;
    _documentLoadRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      DocumentScope.of(context).load().catchError((_) {});
      CollegeReportScope.maybeOf(context)?.load();
    });
  }

  // ── Navigate to the Generate Portfolio workflow ───────────────────────────
  void _onGeneratePortfolio({bool showHistory = false}) {
    Navigator.push(
      context,
      AppRoute.fade(
        showHistory ? const PortfolioListScreen() : const PortfolioInfoScreen(),
        settings: RouteSettings(
          name: showHistory
              ? PortfolioListScreen.routeName
              : '/generate-portfolio',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final currentUser = auth.user;
    final documents = DocumentScope.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        // Entrance animations sit inside the scroll view so it always fills
        // the body height and can scroll freely on small screens.
        body: Stack(
          children: [
            _buildOverscrollFill(),
            CustomScrollView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                NavyPullRefresh(onRefresh: _refresh),
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 110),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Repaint boundaries keep each scroll frame cheap: only the
                        // header repaints, the cards below just move.
                        RepaintBoundary(
                          child: FadeSlideIn(
                            offset: const Offset(0, -12),
                            child: AnimatedBuilder(
                              animation: _scroll,
                              builder: (context, _) => _buildHero(
                                currentUser,
                                auth.avatarBytes,
                                _offset,
                              ),
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: Transform.translate(
                            offset: const Offset(0, -40),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: FadeSlideIn(
                                delay: const Duration(milliseconds: 120),
                                offset: const Offset(0, 24),
                                child: _buildActionsCard(),
                              ),
                            ),
                          ),
                        ),
                        RepaintBoundary(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!documents.hasLoadedDocuments)
                                  FadeSlideIn(
                                    delay: const Duration(milliseconds: 200),
                                    child: documents.isLoading
                                        ? const DashboardFilesSkeleton(
                                            key: Key(
                                              'dashboard-files-skeleton',
                                            ),
                                          )
                                        : _DocumentMetricsState(
                                            message: documents.errorMessage,
                                            onRetry: () => documents
                                                .load(force: true)
                                                .catchError((_) {}),
                                          ),
                                  )
                                else ...[
                                  FadeSlideIn(
                                    delay: const Duration(milliseconds: 200),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const SectionHeader(
                                          title: 'Your Files',
                                        ),
                                        const SizedBox(height: 10),
                                        PressableScale(
                                          child: StatCard(
                                            label: 'Total Files',
                                            value: documents.summary.totalCount
                                                .toString(),
                                            icon: Icons.folder_copy_rounded,
                                            onTap: () =>
                                                _openCategory('All Files'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  FadeSlideIn(
                                    delay: const Duration(milliseconds: 260),
                                    child: _buildUploadedFiles(
                                      documents.summary,
                                    ),
                                  ),
                                  if (documents.documents.isNotEmpty) ...[
                                    const SizedBox(height: 24),
                                    FadeSlideIn(
                                      delay: const Duration(milliseconds: 300),
                                      child: _buildRecentFiles(documents),
                                    ),
                                  ],
                                  const SizedBox(height: 24),
                                  FadeSlideIn(
                                    delay: const Duration(milliseconds: 340),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const SectionHeader(
                                          title: 'Portfolio Tracker',
                                        ),
                                        const SizedBox(height: 10),
                                        _buildPortfolioTracker(
                                          documents.summary,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            _buildCompactBar(currentUser, auth.avatarBytes),
          ],
        ),
      ),
    );
  }

  /// Pull down on the Dashboard to reload files, the report and the profile.
  Future<void> _refresh() async {
    final documents = DocumentScope.of(context);
    final report = CollegeReportScope.maybeOf(context);
    final auth = AuthScope.of(context);
    await Future.wait<void>([
      documents.load(force: true).catchError((_) {}),
      if (report != null)
        Future<void>(() => report.load(force: true)).catchError((_) {}),
      auth.fetchCurrentUser().then((_) {}).catchError((_) {}),
    ]);
  }

  /// The 3 newest files, newest first, so students can reopen what they
  /// just added without going through Files.
  Widget _buildRecentFiles(DocumentService documents) {
    final recent = [...documents.documents]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final names = {for (final c in documents.categories) c.key: c.name};
    final rows = recent.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'Recently added'),
        const SizedBox(height: 10),
        Container(
          decoration: AppTheme.card(radius: 16),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 64, color: AppColors.divider),
                  _recentRow(rows[i], names[rows[i].categoryKey]),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _recentRow(DocumentRecord document, String? categoryName) {
    final isPdf = document.fileKind == 'pdf';
    return Builder(
      builder: (rowContext) => InkWell(
        onTap: () => Navigator.push(
          context,
          AppRoute.grow<void>(
            from: rowContext,
            isPdf
                ? DocumentPdfScreen(document: document)
                : DocumentOcrScreen(document: document),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      document.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        ?categoryName,
                        formatShortDate(document.createdAt),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySmall.copyWith(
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
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning,';
    if (hour < 18) return 'Good afternoon,';
    return 'Good evening,';
  }

  /// Navy area behind the header that grows when the page is pulled down,
  /// so the bounce shows navy instead of a gap above the header.
  Widget _buildOverscrollFill() {
    return AnimatedBuilder(
      animation: _scroll,
      builder: (context, _) {
        final pull = (-_offset).clamp(0.0, double.infinity);
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: pull + 120,
          child: ColoredBox(color: AppColors.primaryDark),
        );
      },
    );
  }

  /// Compact bar pinned at the top once the large header scrolls away.
  /// Tapping it scrolls back to the top, like an iOS navigation bar.
  Widget _buildCompactBar(AuthUser? user, Uint8List? avatarBytes) {
    final top = MediaQuery.paddingOf(context).top;
    return AnimatedBuilder(
      animation: _scroll,
      builder: (context, _) {
        final t = ((_offset - _collapseStart) / (_collapseEnd - _collapseStart))
            .clamp(0.0, 1.0);
        final name = user == null
            ? ''
            : '${user.firstName} ${user.lastName}'.trim();
        return Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Offstage(
            offstage: t == 0,
            child: Opacity(
              opacity: t,
              child: GestureDetector(
                onTap: () => _scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 450),
                  curve: Motion.enter,
                ),
                child: Container(
                  height: top + 56,
                  padding: EdgeInsets.fromLTRB(16, top, 16, 0),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: AppColors.heroGradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primaryDark.withValues(
                          alpha: 0.25 * t,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - t)),
                    child: Row(
                      children: [
                        ProfileAvatar(
                          size: 32,
                          avatarBytes: avatarBytes,
                          initials: user?.initials,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            name.isEmpty ? 'Dashboard' : name,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_up_rounded,
                          color: AppColors.onHeroMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHero(AuthUser? user, Uint8List? avatarBytes, double offset) {
    final top = MediaQuery.paddingOf(context).top;
    // Scrolling up: content drifts slower than the page and fades out.
    // Pulling down: content grows slightly, like an iOS large title.
    final up = offset.clamp(0.0, 200.0);
    final pull = (-offset).clamp(0.0, 200.0);
    final fade = (1 - up / 110).clamp(0.0, 1.0);
    final scale = 1 + pull / 900;
    return Container(
      padding: EdgeInsets.fromLTRB(20, top + 14, 20, 64),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: AppColors.heroGradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Opacity(
        opacity: fade,
        child: Transform.translate(
          offset: Offset(0, up * 0.3),
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Dashboard',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: AppColors.onHeroMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                InkWell(
                  key: const Key('dashboard-profile-card'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ProfileScreen(),
                    ),
                  ),
                  child: _buildUserCard(user, avatarBytes),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUserCard(AuthUser? user, [Uint8List? avatarBytes]) {
    final fullName = user == null
        ? null
        : '${user.firstName} ${user.lastName}'.trim();
    final program = user?.program.trim();
    final yearLevel = user?.yearLevel.trim();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: user == null
              ? Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Loading profile...',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.onHeroMuted,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _greeting,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: AppColors.onHeroMuted,
                      ),
                    ),
                    Text(
                      fullName!.isEmpty ? 'Name not provided' : fullName,
                      style: GoogleFonts.poppins(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      program!.isEmpty ? 'Program not set' : program,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _HeroChip(
                          label: yearLevel!.isEmpty
                              ? 'Year level not set'
                              : yearLevel,
                          gold: yearLevel.isNotEmpty,
                        ),
                        _HeroChip(
                          icon: Icons.school_outlined,
                          label: user.school.trim().isEmpty
                              ? 'School not set'
                              : user.school.trim(),
                          trailing: user.school.trim().isEmpty
                              ? null
                              : const Tooltip(
                                  message: 'School is fixed for this account',
                                  child: Icon(
                                    Icons.lock_outline_rounded,
                                    size: 12,
                                    color: AppColors.onHeroMuted,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(width: 14),
        FadeSlideIn(
          delay: const Duration(milliseconds: 140),
          offset: Offset.zero,
          scaleFrom: 0.8,
          child: Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              color: AppColors.gold,
              shape: BoxShape.circle,
            ),
            child: ProfileAvatar(
              size: 60,
              avatarBytes: avatarBytes,
              initials: user?.initials,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.goldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.auto_stories_outlined,
                  size: 20,
                  color: AppColors.goldText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your portfolio', style: AppTextStyles.h4),
                    Text(
                      'Create a PDF or Word portfolio from your files.',
                      style: AppTextStyles.labelMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Generate Portfolio',
            icon: Icons.auto_awesome_rounded,
            onPressed: _onGeneratePortfolio,
            height: 50,
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () => _onGeneratePortfolio(showHistory: true),
              icon: const Icon(Icons.history_edu_outlined, size: 20),
              label: const Text('My Portfolios'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPortfolioTracker(DocumentSummary summary) {
    final report = CollegeReportScope.maybeOf(context);
    final trackerItems = [
      _TrackerItem(
        icon: categoryIcon('curriculum-vitae'),
        'Curriculum Vitae',
        _trackerStatus(summary.categoryCount('curriculum-vitae')),
        summary.folderCount('curriculum-vitae', 'curriculum-vitae') == 0
            ? 'Add your curriculum vitae evidence.'
            : 'Evidence recorded; review it before export.',
      ),
      _TrackerItem(
        icon: categoryIcon('scholastic-record'),
        'Scholastic Record',
        _trackerStatus(summary.categoryCount('scholastic-record')),
        [
          if (summary.creativeTitleCount == 0) 'Missing: Creative Title',
          if (summary.folderCount(
                'scholastic-record',
                'unofficial-tor-with-reflections',
              ) ==
              0)
            'Missing: TOR record',
          ...?summary.scholasticCoverage?.reasons,
          if (summary.scholasticCoverage == null)
            'Year / semester coverage needs review.',
        ].join('\n'),
      ),
      _TrackerItem(
        icon: categoryIcon('college-report'),
        'College Report',
        TrackerStatus.none,
        report?.dirty == true
            ? 'Unsaved changes. Use Save Responses to update your exported questionnaire.'
            : report?.saved != null
            ? 'Saved questionnaire responses will be included in export. All answers are optional.'
            : 'Optional questionnaire: use Save Responses to include answers in export.',
        statusText: report?.saved != null
            ? 'Saved responses'
            : report == null || !report.loaded
            ? report?.errorMessage != null
                  ? 'Unavailable'
                  : 'Loading...'
            : 'Not started',
      ),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: AppTheme.card(),
      child: Column(
        children: trackerItems.asMap().entries.map((entry) {
          final idx = entry.key;
          final item = entry.value;
          return Column(
            children: [
              TrackerRow(
                label: item.label,
                status: item.status,
                reason: item.reason,
                statusText: item.statusText,
                icon: item.icon,
                onTap: () => _openCategory(item.label),
              ),
              if (idx < trackerItems.length - 1)
                const Divider(height: 1, indent: 50),
            ],
          );
        }).toList(),
      ),
    );
  }

  TrackerStatus _trackerStatus(int count) =>
      count == 0 ? TrackerStatus.none : TrackerStatus.incomplete;

  Widget _buildUploadedFiles(DocumentSummary summary) {
    final items = [
      _FileCountItem(
        'Creative Titles',
        summary.creativeTitleCount,
        categoryIcon('creative-title'),
      ),
      _FileCountItem(
        'Certificates',
        summary.categoryCount('certificates'),
        categoryIcon('certificates'),
      ),
      _FileCountItem(
        'Accomplishments',
        summary.categoryCount('accomplishments'),
        categoryIcon('accomplishments'),
      ),
      _FileCountItem(
        'Other Achievements',
        summary.categoryCount('other-achievements'),
        categoryIcon('other-achievements'),
      ),
    ];
    Widget tile(_FileCountItem item) => Expanded(
      child: PressableScale(
        child: Builder(
          builder: (tileContext) => _FileTile(
            item: item,
            onTap: () => _openCategory(item.label, tileContext),
          ),
        ),
      ),
    );
    return Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(items[0]),
              const SizedBox(width: 10),
              tile(items[1]),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(items[2]),
              const SizedBox(width: 10),
              tile(items[3]),
            ],
          ),
        ),
      ],
    );
  }

  void _openCategory(String label, [BuildContext? tileContext]) {
    const categories = {
      'Curriculum Vitae': 'curriculum-vitae',
      'Scholastic Record': 'scholastic-record',
      'Certificates': 'certificates',
      'Accomplishments': 'accomplishments',
      'Other Achievements': 'other-achievements',
      'College Report': 'college-report',
    };
    Navigator.of(context).push(
      AppRoute.grow<void>(
        FilesScreen(
          initialCategoryKey: categories[label],
          initialFolderKey: label == 'Creative Titles'
              ? 'creative-title'
              : null,
        ),
        from: tileContext ?? context,
      ),
    );
  }
}

class _TrackerItem {
  const _TrackerItem(
    this.label,
    this.status,
    this.reason, {
    this.statusText,
    required this.icon,
  });
  final IconData icon;
  final String label;
  final TrackerStatus status;
  final String reason;
  final String? statusText;
}

class _FileCountItem {
  const _FileCountItem(this.label, this.count, this.icon);
  final String label;
  final int count;
  final IconData icon;
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.item, required this.onTap});

  final _FileCountItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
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
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(item.icon, size: 19, color: AppColors.primary),
                  ),
                  const Spacer(),
                  CountUpText(
                    item.count,
                    style: AppTextStyles.h2.copyWith(color: AppColors.primary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(item.label, style: AppTextStyles.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({
    required this.label,
    this.icon,
    this.trailing,
    this.gold = false,
  });

  final String label;
  final IconData? icon;
  final Widget? trailing;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final fg = gold ? AppColors.textPrimary : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: gold ? AppColors.gold : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 4), trailing!],
        ],
      ),
    );
  }
}

class _DocumentMetricsState extends StatelessWidget {
  const _DocumentMetricsState({required this.message, required this.onRetry});

  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: AppTheme.card(),
      child: Column(
        children: [
          Icon(Icons.cloud_off_outlined, color: AppColors.textMuted, size: 30),
          const SizedBox(height: 10),
          Text(
            message ?? 'Document totals are unavailable.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall,
          ),
          TextButton(onPressed: onRetry, child: const Text('Try Again')),
        ],
      ),
    );
  }
}
