import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../constants/app_theme.dart';
import '../../services/form_validation.dart';
import '../../utils/haptics.dart';
import '../../services/api_client.dart';
import '../../services/college_report_models.dart';
import '../../services/college_report_scope.dart';
import '../../services/portfolio_scope.dart';
import '../../services/portfolio_template.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/motion.dart';
import '../../widgets/unsaved_changes_guard.dart';
import '../../widgets/primary_button.dart';
import 'customize_college_report_screen.dart';
import 'models/portfolio_models.dart';
import '../../widgets/app_toast.dart';

class _EditableField {
  _EditableField(this.key, this.defaultLabel, String label, this.enabled)
    : labelController = TextEditingController(text: label);

  final String key;
  final String defaultLabel;
  final TextEditingController labelController;
  bool enabled;
}

class _EditableSection {
  _EditableSection({
    required this.key,
    required this.defaultLabel,
    required String initialLabel,
    required this.enabled,
    required this.generateCreativeTitle,
    required String initialCreativeTitle,
  }) : labelController = TextEditingController(text: initialLabel),
       creativeTitleController = TextEditingController(
         text: initialCreativeTitle,
       );

  final String key;
  final String defaultLabel;
  final TextEditingController labelController;
  bool enabled;
  bool generateCreativeTitle;
  final TextEditingController creativeTitleController;

  void dispose() {
    labelController.dispose();
    creativeTitleController.dispose();
  }
}

/// Screen allowing students to customize their portfolio template:
/// section order, section enabled/disabled, section display label,
/// Creative Title per section, Table of Contents, the title page, font and
/// spacing, College Report questions, and Reset to Default.
class CustomizePortfolioFormatScreen extends StatefulWidget {
  const CustomizePortfolioFormatScreen({
    super.key,
    required this.portfolio,
    this.baseTemplate,
  });

  final PortfolioRecord portfolio;
  final PortfolioTemplate? baseTemplate;

  @override
  State<CustomizePortfolioFormatScreen> createState() =>
      _CustomizePortfolioFormatScreenState();
}

class _CustomizePortfolioFormatScreenState
    extends State<CustomizePortfolioFormatScreen> {
  PortfolioTemplate? _baseTemplate;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  bool _includeTableOfContents = true;
  bool _includeSectionHeaders = true;
  String? _initialSnapshot;

  /// A compact fingerprint of every editable value, used to detect edits.
  String _snapshot() => [
    _includeTableOfContents,
    _includeSectionHeaders,
    for (final s in _sections)
      '${s.key}|${s.enabled}|${s.generateCreativeTitle}|'
          '${s.labelController.text}|${s.creativeTitleController.text}',
    _titleController.text,
    _subtitleController.text,
    _institutionController.text,
    _showProgram,
    _showSeal,
    for (final f in _fields) '${f.key}|${f.enabled}|${f.labelController.text}',
    _fontFamily,
    _fontSize,
    _lineSpacing,
    _collegeReport.toJson(),
  ].join('|');
  List<_EditableSection> _sections = [];

  // Title page
  final _titleController = TextEditingController();
  final _subtitleController = TextEditingController();
  final _institutionController = TextEditingController();
  bool _showProgram = true;
  bool _showSeal = true;
  List<_EditableField> _fields = [];

  // Font and spacing
  String _fontFamily = TypographyFormat.defaults.fontFamily;
  int _fontSize = TypographyFormat.defaults.fontSize;
  String _lineSpacing = TypographyFormat.defaults.lineSpacing;

  CollegeReportFormat _collegeReport = const CollegeReportFormat();
  bool _openingCollegeReport = false;
  bool _bannerOpen = false;
  final Set<String> _expandedSections = {};

  @override
  void initState() {
    super.initState();
    if (widget.baseTemplate != null) {
      _baseTemplate = widget.baseTemplate;
      _initFromTemplate(widget.baseTemplate!);
      _loading = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_baseTemplate == null) {
      _loadTemplate();
    }
  }

  Future<void> _loadTemplate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final portfolioService = PortfolioScope.maybeOf(context);
      if (portfolioService == null) throw const FormatException();
      final template = await portfolioService.loadTemplate();
      if (!mounted) return;
      _baseTemplate = template;
      _initFromTemplate(template);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Unable to load portfolio template. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _initFromTemplate(PortfolioTemplate base) {
    for (final s in _sections) {
      s.dispose();
    }
    final overrides = widget.portfolio.info.templateOverrides;
    _includeTableOfContents =
        overrides?.includeTableOfContents ?? base.includeTableOfContents;
    _includeSectionHeaders =
        overrides?.includeSectionHeaders ?? base.includeSectionHeaders;

    final effective = base.withOverrides(overrides);
    final creativeTitles = widget.portfolio.info.creativeTitles;

    final title = effective.titlePage;
    _titleController.text = title.title;
    _subtitleController.text = title.subtitle;
    _institutionController.text = title.institution;
    _showProgram = title.showProgram;
    _showSeal = title.showSeal;
    for (final f in _fields) {
      f.labelController.dispose();
    }
    final defaultLabels = {
      for (final f in base.titlePage.fields) f.key: f.label,
    };
    _fields = title.fields
        .map(
          (f) => _EditableField(
            f.key,
            defaultLabels[f.key] ?? f.label,
            f.label,
            f.enabled,
          ),
        )
        .toList();
    _fontFamily = effective.typography.fontFamily;
    _fontSize = effective.typography.fontSize;
    _lineSpacing = effective.typography.lineSpacing;
    _collegeReport = overrides?.collegeReport ?? const CollegeReportFormat();

    _sections = effective.sections.map((sec) {
      final baseSec = base.section(sec.key);
      return _EditableSection(
        key: sec.key,
        defaultLabel: baseSec?.label ?? sec.label,
        initialLabel: sec.label,
        enabled: sec.enabled,
        generateCreativeTitle: sec.generateCreativeTitle,
        initialCreativeTitle: creativeTitles[sec.key] ?? '',
      );
    }).toList();
    _initialSnapshot = _snapshot();
  }

  @override
  void dispose() {
    for (final s in _sections) {
      s.dispose();
    }
    for (final f in _fields) {
      f.labelController.dispose();
    }
    _titleController.dispose();
    _subtitleController.dispose();
    _institutionController.dispose();
    super.dispose();
  }

  void _moveField(int index, int delta) {
    final newIndex = index + delta;
    if (newIndex < 0 || newIndex >= _fields.length) return;
    setState(() => _fields.insert(newIndex, _fields.removeAt(index)));
  }

  TitlePageFormat _editedTitlePage() {
    final defaults = _baseTemplate?.titlePage ?? TitlePageFormat.defaults;
    String orDefault(TextEditingController c, String fallback) =>
        c.text.trim().isEmpty ? fallback : c.text.trim();
    return TitlePageFormat(
      title: orDefault(_titleController, defaults.title),
      // An empty subtitle deliberately removes that line.
      subtitle: _subtitleController.text.trim(),
      institution: orDefault(_institutionController, defaults.institution),
      showProgram: _showProgram,
      showSeal: _showSeal,
      fields: [
        for (var i = 0; i < _fields.length; i++)
          TitlePageField(
            key: _fields[i].key,
            label: orDefault(
              _fields[i].labelController,
              _fields[i].defaultLabel,
            ),
            order: i,
            enabled: _fields[i].enabled,
          ),
      ],
    );
  }

  Future<void> _openCollegeReport() async {
    if (_openingCollegeReport) return;
    final reports = CollegeReportScope.maybeOf(context);
    setState(() => _openingCollegeReport = true);
    CollegeReportTemplate? template = reports?.template;
    try {
      if (template == null && reports != null) {
        await reports.load();
        template = reports.template;
      }
    } finally {
      if (mounted) setState(() => _openingCollegeReport = false);
    }
    if (!mounted) return;
    if (template == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message:
              'College Report questions could not be loaded. Please try again.',
          kind: AppToastKind.error,
        ),
      );
      return;
    }
    final result = await Navigator.push<CollegeReportFormat>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomizeCollegeReportScreen(
          template: template!,
          initial: _collegeReport,
        ),
      ),
    );
    if (result != null && mounted) setState(() => _collegeReport = result);
  }

  void _moveSection(int index, int delta) {
    final newIndex = index + delta;
    if (newIndex < 0 || newIndex >= _sections.length) return;
    setState(() {
      final item = _sections.removeAt(index);
      _sections.insert(newIndex, item);
    });
  }

  /// The first piece of wording that can't be saved, and the section row to
  /// open so the student sees it.
  ({String message, String? sectionKey})? _wordingProblem() {
    for (final (controller, label) in [
      (_titleController, 'Title'),
      (_subtitleController, 'Subtitle'),
      (_institutionController, 'School name'),
    ]) {
      final error = displayTextError(controller.text, label);
      if (error != null) return (message: error, sectionKey: null);
    }
    for (final field in _fields.where((f) => f.enabled)) {
      final error = displayTextError(
        field.labelController.text,
        '${field.defaultLabel} label',
      );
      if (error != null) return (message: error, sectionKey: null);
    }
    for (final section in _sections.where((s) => s.enabled)) {
      final error =
          displayTextError(
            section.labelController.text,
            '${section.defaultLabel} label',
          ) ??
          (section.generateCreativeTitle
              ? displayTextError(
                  section.creativeTitleController.text,
                  '${section.defaultLabel} creative title',
                )
              : null);
      if (error != null) return (message: error, sectionKey: section.key);
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    final problem = _wordingProblem();
    if (problem != null) {
      AppHaptics.error();
      setState(() {
        _error = problem.message;
        if (problem.sectionKey case final String key) {
          _expandedSections.add(key);
        }
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final sectionOverrides = <PortfolioSectionOverride>[];
      final creativeTitles = <String, String>{};

      for (var i = 0; i < _sections.length; i++) {
        final s = _sections[i];
        final trimmedLabel = s.labelController.text.trim();
        final trimmedCreative = s.creativeTitleController.text.trim();

        sectionOverrides.add(
          PortfolioSectionOverride(
            key: s.key,
            order: i,
            label: trimmedLabel.isNotEmpty ? trimmedLabel : s.defaultLabel,
            enabled: s.enabled,
            generateCreativeTitle: s.generateCreativeTitle,
          ),
        );

        if (s.enabled &&
            s.generateCreativeTitle &&
            trimmedCreative.isNotEmpty) {
          creativeTitles[s.key] = trimmedCreative;
        }
      }

      final overrides = PortfolioTemplateOverride(
        designVersion: _baseTemplate?.designVersion,
        includeTableOfContents: _includeTableOfContents,
        includeSectionHeaders: _includeSectionHeaders,
        sections: sectionOverrides,
        titlePage: _editedTitlePage(),
        typography: TypographyFormat(
          fontFamily: _fontFamily,
          fontSize: _fontSize,
          lineSpacing: _lineSpacing,
        ),
        collegeReport: _collegeReport,
      );

      final service = PortfolioScope.of(context);
      final updated = await service.saveCustomization(
        widget.portfolio.id,
        templateOverrides: overrides,
        creativeTitles: creativeTitles,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message: 'Portfolio format saved successfully.',
          kind: AppToastKind.success,
        ),
      );
      Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Failed to save format customization. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _confirmReset() async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('confirm-reset-dialog'),
        title: const Text('Reset to Default Template?'),
        content: const Text(
          'This will restore the standard section order, labels, title page, font, College Report questions and other settings of the default template. Your uploaded documents and responses will NOT be deleted.',
        ),
        actions: [
          TextButton(
            key: const Key('confirm-reset-cancel-btn'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-reset-btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'Reset to Default',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final service = PortfolioScope.of(context);
      final updated = await service.saveCustomization(
        widget.portfolio.id,
        resetTemplateOverrides: true,
        creativeTitles: const {},
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        AppToast.build(
          message: 'Portfolio format reset to default template.',
          kind: AppToastKind.success,
        ),
      );
      Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Failed to reset template. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      hasChanges: () =>
          !_saving &&
          _initialSnapshot != null &&
          _snapshot() != _initialSnapshot,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: GradBackAppBar(title: 'Customize Format'),
        bottomNavigationBar: _loading
            ? null
            : BottomActionBar(
                child: PrimaryButton(
                  key: const Key('save-customization-btn'),
                  label: _saving ? 'Saving...' : 'Save Customization',
                  isLoading: _saving,
                  onPressed: () {
                    if (!_saving) _save();
                  },
                  height: 50,
                ),
              ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ── Informative Banner ────────────────────────────────
                          _buildBanner(),
                          const SizedBox(height: 16),

                          // ── Error Banner ──────────────────────────────────────
                          if (_error != null) ...[
                            Container(
                              key: const Key('customize-format-error'),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.danger.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.danger.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.error_outline,
                                    color: AppColors.danger,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _error!,
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: AppColors.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // ── Settings group ─────────────────────────────────
                          _buildSettingsGroup(),
                          const SizedBox(height: 20),

                          // ── Sections ───────────────────────────────────────
                          _buildSectionsHeader(),
                          const SizedBox(height: 8),
                          Container(
                            decoration: AppTheme.card(radius: 16),
                            clipBehavior: Clip.antiAlias,
                            child: Material(
                              color: Colors.transparent,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (
                                    var i = 0;
                                    i < _sections.length;
                                    i++
                                  ) ...[
                                    if (i > 0)
                                      Container(
                                        height: 1,
                                        color: AppColors.divider,
                                      ),
                                    _buildSectionItem(i, _sections[i]),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),

                          OutlinedButton.icon(
                            key: const Key('reset-customization-btn'),
                            icon: const Icon(Icons.restore, size: 18),
                            label: const Text('Reset to Default Template'),
                            onPressed: _saving ? null : _confirmReset,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.danger,
                              side: BorderSide(
                                color: AppColors.danger.withValues(alpha: 0.5),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildBanner() {
    return Material(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _bannerOpen = !_bannerOpen),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AnimatedSize(
                  duration: Motion.fast,
                  alignment: Alignment.topCenter,
                  child: Text(
                    'Customize section order, labels, and titles, plus the title page, font and College Report questions for this portfolio. Use this when your dean or adviser prescribes a different format. Changing the format does not delete uploaded documents or answers.',
                    maxLines: _bannerOpen ? null : 2,
                    overflow: _bannerOpen
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
              AnimatedRotation(
                turns: _bannerOpen ? 0.5 : 0,
                duration: Motion.fast,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsGroup() {
    Widget line() => Container(height: 1, color: AppColors.divider);
    return Container(
      decoration: AppTheme.card(radius: 16),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTocCard(),
            line(),
            _buildSectionHeadersCard(),
            line(),
            _buildTitlePageCard(),
            line(),
            _buildTypographyCard(),
            line(),
            _buildCollegeReportCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required Key key,
    required String title,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: key,
            value: value,
            activeTrackColor: AppColors.primaryFill,
            onChanged: _saving ? null : (val) => setState(() => onChanged(val)),
          ),
        ],
      ),
    );
  }

  Widget _buildTocCard() => _buildToggleRow(
    key: const Key('toc-toggle'),
    title: 'Table of Contents',
    description: 'Include a Table of Contents page in the compiled document.',
    value: _includeTableOfContents,
    onChanged: (val) => _includeTableOfContents = val,
  );

  Widget _buildSectionHeadersCard() => _buildToggleRow(
    key: const Key('section-headers-toggle'),
    title: 'Chapter Pages',
    description:
        'Open each section (CV, Certificates, ...) and its folders with a cover page.',
    value: _includeSectionHeaders,
    onChanged: (val) => _includeSectionHeaders = val,
  );

  Widget _buildSectionsHeader() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        Text(
          'Portfolio Sections',
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        Text(
          '${_sections.where((s) => s.enabled).length} of ${_sections.length} on · tap a section to rename',
          style: AppTextStyles.labelSmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionItem(int index, _EditableSection section) {
    final isFirst = index == 0;
    final isLast = index == _sections.length - 1;
    final open = _expandedSections.contains(section.key);
    final label = section.labelController.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: Key('section-row-${section.key}'),
          onTap: () => setState(() {
            if (!_expandedSections.remove(section.key)) {
              _expandedSections.add(section.key);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: section.enabled
                        ? AppColors.primarySoft
                        : AppColors.background,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: section.enabled
                          ? AppColors.primary
                          : AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.isEmpty ? section.defaultLabel : label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: section.enabled
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                      if (section.enabled && section.generateCreativeTitle)
                        Text(
                          'Creative title page on',
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('move-up-section-${section.key}'),
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  tooltip: 'Move Up',
                  // 40x44 keeps the row compact while staying easy to tap.
                  style: IconButton.styleFrom(
                    minimumSize: const Size(40, 44),
                    fixedSize: const Size(40, 44),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: (!isFirst && !_saving)
                      ? () => _moveSection(index, -1)
                      : null,
                ),
                IconButton(
                  key: Key('move-down-section-${section.key}'),
                  icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                  tooltip: 'Move Down',
                  // 40x44 keeps the row compact while staying easy to tap.
                  style: IconButton.styleFrom(
                    minimumSize: const Size(40, 44),
                    fixedSize: const Size(40, 44),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: (!isLast && !_saving)
                      ? () => _moveSection(index, 1)
                      : null,
                ),
                Switch(
                  key: Key('enable-toggle-section-${section.key}'),
                  value: section.enabled,
                  activeTrackColor: AppColors.primaryFill,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: _saving
                      ? null
                      : (val) {
                          setState(() => section.enabled = val);
                        },
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Motion.enter,
          alignment: Alignment.topCenter,
          child: !open
              ? const SizedBox(width: double.infinity)
              : Container(
                  color: AppColors.background.withValues(alpha: 0.6),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        key: Key('label-input-section-${section.key}'),
                        controller: section.labelController,
                        enabled: section.enabled && !_saving,
                        maxLength: 120,
                        onChanged: (_) => setState(() {}),
                        decoration: _input(
                          'Display Label',
                          hint: section.defaultLabel,
                          error: section.enabled
                              ? displayTextError(
                                  section.labelController.text,
                                  'Label',
                                )
                              : null,
                        ),
                        style: GoogleFonts.poppins(fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Section Creative Title Page',
                              style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: section.enabled
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary,
                              ),
                            ),
                          ),
                          Switch(
                            key: Key(
                              'creative-title-toggle-section-${section.key}',
                            ),
                            value: section.generateCreativeTitle,
                            activeTrackColor: AppColors.primaryFill,
                            onChanged: (section.enabled && !_saving)
                                ? (val) {
                                    setState(
                                      () => section.generateCreativeTitle = val,
                                    );
                                  }
                                : null,
                          ),
                        ],
                      ),
                      if (section.enabled && section.generateCreativeTitle) ...[
                        const SizedBox(height: 4),
                        TextField(
                          key: Key(
                            'creative-title-input-section-${section.key}',
                          ),
                          controller: section.creativeTitleController,
                          enabled: !_saving,
                          maxLength: 200,
                          onChanged: (_) => setState(() {}),
                          decoration: _input(
                            'Creative Title Text',
                            hint:
                                'e.g. MY ${section.defaultLabel.toUpperCase()}',
                            error: displayTextError(
                              section.creativeTitleController.text,
                              'Creative title',
                            ),
                          ),
                          style: GoogleFonts.poppins(fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _card({
    required Key key,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Material(
      color: Colors.transparent,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: key,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            subtitle,
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          children: children,
        ),
      ),
    );
  }

  InputDecoration _input(
    String label, {
    String? hint,
    String? helper,
    String? error,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    errorText: error,
    errorMaxLines: 2,
    counterText: '',
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );

  Widget _switchRow(Key key, String label, bool value, ValueChanged<bool> on) {
    return Row(
      children: [
        Expanded(child: Text(label, style: GoogleFonts.poppins(fontSize: 13))),
        Switch(
          key: key,
          value: value,
          activeTrackColor: AppColors.primaryFill,
          onChanged: _saving
              ? null
              : (v) {
                  AppHaptics.selection();
                  setState(() => on(v));
                },
        ),
      ],
    );
  }

  Widget _buildTitlePageCard() {
    final defaults = _baseTemplate?.titlePage ?? TitlePageFormat.defaults;
    return _card(
      key: const Key('title-page-card'),
      title: 'Title Page',
      subtitle: 'Title, header, seal and which details appear.',
      children: [
        // Room for the first field's floating label.
        const SizedBox(height: 6),
        TextField(
          key: const Key('title-page-title-input'),
          controller: _titleController,
          enabled: !_saving,
          maxLength: 120,
          onChanged: (_) => setState(() {}),
          decoration: _input(
            'Title',
            hint: defaults.title,
            error: displayTextError(_titleController.text, 'Title'),
          ),
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('title-page-subtitle-input'),
          controller: _subtitleController,
          enabled: !_saving,
          maxLength: 120,
          onChanged: (_) => setState(() {}),
          decoration: _input(
            'Subtitle',
            hint: 'Optional',
            helper: 'Leave blank to remove the subtitle.',
            error: displayTextError(_subtitleController.text, 'Subtitle'),
          ),
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('title-page-institution-input'),
          controller: _institutionController,
          enabled: !_saving,
          maxLength: 120,
          onChanged: (_) => setState(() {}),
          decoration: _input(
            'Header (school name)',
            hint: defaults.institution,
            error: displayTextError(_institutionController.text, 'School name'),
          ),
          style: GoogleFonts.poppins(fontSize: 13),
        ),
        const SizedBox(height: 4),
        _switchRow(
          const Key('title-page-seal-toggle'),
          'Show university seal',
          _showSeal,
          (v) => _showSeal = v,
        ),
        _switchRow(
          const Key('title-page-program-toggle'),
          'Show program from your profile',
          _showProgram,
          (v) => _showProgram = v,
        ),
        const SizedBox(height: 8),
        Text(
          'Details',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'The page shows your details without labels. Change a label to print it above that detail.',
          style: AppTextStyles.labelSmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < _fields.length; i++) _buildFieldRow(i),
      ],
    );
  }

  Widget _buildFieldRow(int index) {
    final field = _fields[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: Key('title-field-label-${field.key}'),
              controller: field.labelController,
              enabled: field.enabled && !_saving,
              maxLength: 80,
              // Long labels such as "Semester & Academic Year" wrap instead
              // of being cut off beside the arrows and switch.
              minLines: 1,
              maxLines: 3,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.deny(RegExp(r'[\r\n]')),
              ],
              onChanged: (_) => setState(() {}),
              decoration: _input(
                'Label',
                hint: field.defaultLabel,
                error: field.enabled
                    ? displayTextError(field.labelController.text, 'Label')
                    : null,
              ),
              style: GoogleFonts.poppins(fontSize: 13),
            ),
          ),
          IconButton(
            key: Key('move-up-title-field-${field.key}'),
            icon: const Icon(Icons.arrow_upward, size: 18),
            tooltip: 'Move Up',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
            padding: EdgeInsets.zero,
            onPressed: index > 0 && !_saving
                ? () => _moveField(index, -1)
                : null,
          ),
          IconButton(
            key: Key('move-down-title-field-${field.key}'),
            icon: const Icon(Icons.arrow_downward, size: 18),
            tooltip: 'Move Down',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
            padding: EdgeInsets.zero,
            onPressed: index < _fields.length - 1 && !_saving
                ? () => _moveField(index, 1)
                : null,
          ),
          Switch(
            key: Key('title-field-toggle-${field.key}'),
            value: field.enabled,
            activeTrackColor: AppColors.primaryFill,
            onChanged: _saving
                ? null
                : (v) => setState(() => field.enabled = v),
          ),
        ],
      ),
    );
  }

  Widget _buildTypographyCard() {
    return _card(
      key: const Key('typography-card'),
      title: 'Font & Spacing',
      subtitle:
          '${TypographyFormat.fontFamilies[_fontFamily]}, $_fontSize pt, '
          '${TypographyFormat.lineSpacings[_lineSpacing]}',
      children: [
        DropdownButtonFormField<String>(
          key: const Key('font-family-select'),
          initialValue: _fontFamily,
          isExpanded: true,
          decoration: _input('Font'),
          items: [
            for (final e in TypographyFormat.fontFamilies.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: _saving
              ? null
              : (v) => setState(() => _fontFamily = v ?? _fontFamily),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: const Key('font-size-select'),
          initialValue: _fontSize,
          isExpanded: true,
          decoration: _input('Font size'),
          items: [
            for (final size in TypographyFormat.fontSizes)
              DropdownMenuItem(value: size, child: Text('$size pt')),
          ],
          onChanged: _saving
              ? null
              : (v) => setState(() => _fontSize = v ?? _fontSize),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const Key('line-spacing-select'),
          initialValue: _lineSpacing,
          isExpanded: true,
          decoration: _input('Line spacing'),
          items: [
            for (final e in TypographyFormat.lineSpacings.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: _saving
              ? null
              : (v) => setState(() => _lineSpacing = v ?? _lineSpacing),
        ),
      ],
    );
  }

  Widget _buildCollegeReportCard() {
    final hidden =
        _collegeReport.hiddenSections.length +
        _collegeReport.hiddenQuestions.length;
    final reworded =
        _collegeReport.sectionPrompts.length +
        _collegeReport.questionTexts.length;
    final summary = _collegeReport.isEmpty
        ? 'All questions shown with the official wording.'
        : '$hidden hidden, $reworded reworded.';
    return Material(
      color: Colors.transparent,
      child: ListTile(
        key: const Key('college-report-format-tile'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        title: Text(
          'College Report Questions',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        subtitle: Text(
          summary,
          style: AppTextStyles.labelSmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        trailing: _openingCollegeReport
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        onTap: _saving ? null : _openCollegeReport,
      ),
    );
  }
}
