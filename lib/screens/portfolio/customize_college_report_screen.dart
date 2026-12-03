import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../services/form_validation.dart';
import '../../services/college_report_models.dart';
import '../../services/portfolio_template.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/motion.dart';

/// Lets a student hide or reword College Report sections and questions for
/// one portfolio's export. Returns the edited [CollegeReportFormat] on "Done";
/// the questionnaire and saved answers are not changed.
class CustomizeCollegeReportScreen extends StatefulWidget {
  const CustomizeCollegeReportScreen({
    super.key,
    required this.template,
    required this.initial,
  });

  final CollegeReportTemplate template;
  final CollegeReportFormat initial;

  @override
  State<CustomizeCollegeReportScreen> createState() =>
      _CustomizeCollegeReportScreenState();
}

class _CustomizeCollegeReportScreenState
    extends State<CustomizeCollegeReportScreen> {
  late final Set<String> _hiddenSections = {...widget.initial.hiddenSections};
  late final Map<String, String> _prompts = {...widget.initial.sectionPrompts};
  late final Set<String> _hiddenQuestions = {...widget.initial.hiddenQuestions};
  late final Map<String, String> _texts = {...widget.initial.questionTexts};

  CollegeReportFormat get _result => CollegeReportFormat(
    hiddenSections: _hiddenSections,
    sectionPrompts: _prompts,
    hiddenQuestions: _hiddenQuestions,
    questionTexts: _texts,
  );

  /// Opens a reword dialog. Returns the new text, '' to restore the original,
  /// or null when cancelled.
  Future<String?> _reword(String title, String original, String? current) =>
      showAppDialog<String>(
        context: context,
        builder: (_) =>
            _RewordDialog(title: title, initial: current ?? original),
      );

  Future<void> _editPrompt(CollegeReportSection section) async {
    final value = await _reword(
      'Reword section ${section.label}',
      section.prompt,
      _prompts[section.id],
    );
    if (value == null || !mounted) return;
    setState(() {
      if (value.isEmpty || value == section.prompt) {
        _prompts.remove(section.id);
      } else {
        _prompts[section.id] = value;
      }
    });
  }

  Future<void> _editQuestion(CollegeReportQuestion question) async {
    final value = await _reword(
      'Reword question ${question.label}'.trim(),
      question.text,
      _texts[question.key],
    );
    if (value == null || !mounted) return;
    setState(() {
      if (value.isEmpty || value == question.text) {
        _texts.remove(question.key);
      } else {
        _texts[question.key] = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sections = widget.template.sections;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: GradBackAppBar(title: 'College Report Questions'),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                itemCount: sections.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) return _banner();
                  return _sectionCard(sections[index - 1]);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: PrimaryButton(
                key: const Key('college-report-format-done-btn'),
                label: 'Done',
                onPressed: () => Navigator.pop(context, _result),
                height: 50,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Text(
      'Hide or reword questions for this portfolio\'s export only. '
      'The questionnaire you answer and your saved answers stay the same.',
      style: AppTextStyles.bodySmall.copyWith(
        color: AppColors.textSecondary,
        height: 1.4,
      ),
    ),
  );

  Widget _sectionCard(CollegeReportSection section) {
    final shown = !_hiddenSections.contains(section.id);
    final prompt = _prompts[section.id] ?? section.prompt;
    // Prompt-only items (like the 1–7 rating) repeat the prompt as their text.
    final questions = section.questions
        .where((q) => q.label.isNotEmpty || q.text != section.prompt)
        .toList();
    return Container(
      key: Key('college-report-section-${section.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    '${section.label} $prompt',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: shown
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
                IconButton(
                  key: Key('reword-section-${section.id}'),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Reword section',
                  onPressed: shown ? () => _editPrompt(section) : null,
                ),
                Switch(
                  key: Key('show-section-${section.id}'),
                  value: shown,
                  activeTrackColor: AppColors.primaryFill,
                  onChanged: (value) => setState(() {
                    value
                        ? _hiddenSections.remove(section.id)
                        : _hiddenSections.add(section.id);
                  }),
                ),
              ],
            ),
          ),
          if (_prompts.containsKey(section.id)) _editedChip(),
          if (shown)
            for (final q in questions) _questionRow(q),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _editedChip() => Padding(
    padding: const EdgeInsets.only(left: 14, bottom: 4),
    child: Text(
      'Reworded',
      style: AppTextStyles.labelSmall.copyWith(color: AppColors.primary),
    ),
  );

  Widget _questionRow(CollegeReportQuestion question) {
    final shown = !_hiddenQuestions.contains(question.key);
    final edited = _texts.containsKey(question.key);
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            key: Key('show-question-${question.key}'),
            value: shown,
            activeColor: AppColors.primaryFill,
            onChanged: (value) => setState(() {
              value == true
                  ? _hiddenQuestions.remove(question.key)
                  : _hiddenQuestions.add(question.key);
            }),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${question.label} ${_texts[question.key] ?? question.text}'
                        .trim() +
                    (edited ? '  (reworded)' : ''),
                style: AppTextStyles.bodySmall.copyWith(
                  color: shown
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  decoration: shown ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
          ),
          IconButton(
            key: Key('reword-question-${question.key}'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            tooltip: 'Reword question',
            onPressed: shown ? () => _editQuestion(question) : null,
          ),
        ],
      ),
    );
  }
}

/// Owns its controller so it outlives the dialog's closing animation.
class _RewordDialog extends StatefulWidget {
  const _RewordDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_RewordDialog> createState() => _RewordDialogState();
}

class _RewordDialogState extends State<_RewordDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  String? get _error => displayTextError(_controller.text, 'The wording');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('reword-dialog'),
      title: Text(widget.title),
      content: TextField(
        key: const Key('reword-input'),
        controller: _controller,
        maxLength: 500,
        minLines: 2,
        maxLines: 6,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          errorText: _error,
          errorMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Use original'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('reword-save-btn'),
          onPressed: _error != null
              ? null
              : () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
