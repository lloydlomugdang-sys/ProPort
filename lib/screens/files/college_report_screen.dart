import 'package:flutter/material.dart';
import '../../widgets/grad_loader.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../constants/app_theme.dart';
import '../../services/college_report_models.dart';
import '../../services/college_report_scope.dart';
import '../../services/college_report_service.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/unsaved_changes_guard.dart';
import '../../widgets/primary_button.dart';
import '../main_screen.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/motion.dart';

class CollegeReportScreen extends StatefulWidget {
  const CollegeReportScreen({super.key});
  @override
  State<CollegeReportScreen> createState() => _CollegeReportScreenState();
}

class _CollegeReportScreenState extends State<CollegeReportScreen> {
  bool _introOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = CollegeReportScope.of(context);
    if (!service.loaded && !service.isLoading && service.errorMessage == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) service.load();
      });
    }
  }

  Future<void> _save(CollegeReportService service) async {
    final saved = await service.save();
    if (!mounted || !saved) return;
    ScaffoldMessenger.of(context).showSnackBar(
      AppToast.build(
        message: 'College Report saved.',
        kind: AppToastKind.success,
      ),
    );
  }

  Widget _buildIntro(CollegeReportService service) {
    final template = service.template!;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      decoration: AppTheme.card(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(template.title, style: AppTextStyles.h3),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.goldSoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'All answers optional',
                  style: AppTextStyles.labelSmall.copyWith(
                    color: AppColors.goldText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Best completed near the end of your program, especially 4th year / 2nd semester. You can start earlier and save optional responses at any time.',
            style: AppTextStyles.bodySmall,
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Motion.enter,
            alignment: Alignment.topCenter,
            child: !_introOpen
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          template.instructions,
                          style: AppTextStyles.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'All responses are optional. Tap a selected choice again to leave it unanswered. Only saved responses appear in a newly generated portfolio.',
                          style: AppTextStyles.bodySmall,
                        ),
                      ],
                    ),
                  ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 36),
              ),
              onPressed: () => setState(() => _introOpen = !_introOpen),
              child: Text(_introOpen ? 'Show less' : 'Read more'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = CollegeReportScope.of(context);
    return UnsavedChangesGuard(
      hasChanges: () => service.dirty && !service.isSaving,
      title: 'Leave without saving?',
      message:
          'Your changes stay as a draft on this device, but they will not appear in your portfolio until you tap Save Responses.',
      leaveLabel: 'Leave',
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: const GradBackAppBar(title: 'College Report'),
        bottomNavigationBar: service.loaded
            ? BottomActionBar(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PrimaryButton(
                      label: 'Save Responses',
                      icon: Icons.save_outlined,
                      onPressed: () => _save(service),
                      isLoading: service.isSaving,
                    ),
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed: service.isSaving
                          ? null
                          : () => MainScreen.returnToDashboard(context),
                      icon: const Icon(Icons.dashboard_rounded),
                      label: const Text('Back to Dashboard'),
                    ),
                  ],
                ),
              )
            : null,
        body: !service.loaded
            ? Center(
                child: service.errorMessage == null
                    ? const GradLoader(semanticsLabel: 'Loading College Report')
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(service.errorMessage!),
                          ),
                          TextButton(
                            onPressed: () => service.load(force: true),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildIntro(service),
                    const SizedBox(height: 12),
                    if (service.hasLegacyReport)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'Your earlier six-question report is retained separately. Please complete this official questionnaire; old answers have not been mapped.',
                        ),
                      ),
                    if (service.isLoading) const LinearProgressIndicator(),
                    if (service.draftWarning != null)
                      Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(service.draftWarning!),
                      ),
                    const SizedBox(height: 4),
                    for (final section in service.template!.sections)
                      _ReportSection(
                        key: ValueKey('${service.draftRevision}-${section.id}'),
                        section: section,
                        service: service,
                      ),
                    const SizedBox(height: 10),
                    Text(
                      'Student-written essay / objectives (optional)',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text(
                      'Write your own reflection or objectives. GradPort does not generate answers or an essay for you.',
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      key: ValueKey('essay-${service.draftRevision}'),
                      initialValue: service.essay,
                      enabled: !service.isSaving,
                      minLines: 4,
                      maxLines: 12,
                      maxLength: 10000,
                      decoration: const InputDecoration(
                        labelText: 'Your essay / objectives',
                        alignLabelWithHint: true,
                      ),
                      onChanged: service.setEssay,
                    ),
                    if (service.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          service.errorMessage!,
                          style: TextStyle(color: AppColors.danger),
                        ),
                      ),
                    Text(
                      service.dirty
                          ? 'Unsaved changes'
                          : service.saved == null
                          ? 'Not saved yet'
                          : 'Saved to your account',
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
      ),
    );
  }
}

class _ReportSection extends StatelessWidget {
  const _ReportSection({
    super.key,
    required this.section,
    required this.service,
  });
  final CollegeReportSection section;
  final CollegeReportService service;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: AppTheme.card(radius: 14),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey(section.id),
      maintainState: true,
      shape: const Border(),
      collapsedShape: const Border(),
      backgroundColor: AppColors.surface,
      collapsedBackgroundColor: AppColors.surface,
      tilePadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      leading: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          section.label.replaceAll('.', '').trim(),
          style: AppTextStyles.labelSmall.copyWith(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
          ),
        ),
      ),
      title: Text(
        section.prompt,
        style: AppTextStyles.bodySmall.copyWith(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w500,
        ),
      ),
      childrenPadding: const EdgeInsets.all(16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section.note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(section.note!),
          ),
        for (final question in section.questions)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (question.label.isNotEmpty ||
                    question.text != section.prompt)
                  Text(
                    '${question.label} ${question.text}'.trim(),
                    style: AppTextStyles.bodySmall,
                  ),
                const SizedBox(height: 8),
                if (section.responseType == 'text')
                  TextFormField(
                    key: ValueKey(question.key),
                    initialValue:
                        service.answers[question.key] as String? ?? '',
                    enabled: !service.isSaving,
                    minLines: 2,
                    maxLines: 6,
                    maxLength: 5000,
                    decoration: const InputDecoration(
                      labelText: 'Your response (optional)',
                    ),
                    onChanged: (value) => service.answer(question.key, value),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final option in section.options)
                        ChoiceChip(
                          key: ValueKey('${question.key}-${option.value}'),
                          label: Text(option.label),
                          selected:
                              service.answers[question.key] == option.value,
                          onSelected: service.isSaving
                              ? null
                              : (selected) => service.answer(
                                  question.key,
                                  selected ? option.value : null,
                                ),
                        ),
                    ],
                  ),
                if (service.answers[question.key] == null)
                  Text(
                    'Unanswered',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}
