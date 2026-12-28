import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_text_styles.dart';
import '../../constants/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/form_validation.dart';
import '../../services/portfolio_scope.dart';
import '../../utils/haptics.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/motion.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/unsaved_changes_guard.dart';
import 'models/assessment_list.dart';
import 'models/portfolio_models.dart';

/// Lets a student list every assessment they took, grouped by year level and
/// course. The list is saved with the portfolio and printed at the start of
/// Assessments in the export. Pops the updated [PortfolioRecord] once saved.
class AssessmentListScreen extends StatefulWidget {
  const AssessmentListScreen({super.key, required this.portfolio});

  final PortfolioRecord portfolio;

  @override
  State<AssessmentListScreen> createState() => _AssessmentListScreenState();
}

/// One editable line: a course name or an assessment.
class _Line {
  _Line([String text = '']) : controller = TextEditingController(text: text);

  final TextEditingController controller;
  final FocusNode focus = FocusNode();
  final GlobalKey key = GlobalKey();
  String? error;

  String get text => controller.text.trim();
}

class _CourseDraft {
  _CourseDraft(this.name, this.assessments);

  final _Line name;
  final List<_Line> assessments;

  bool get isBlank =>
      name.text.isEmpty && assessments.every((line) => line.text.isEmpty);
}

class _YearDraft {
  _YearDraft(this.level, this.courses);

  final int level;
  final List<_CourseDraft> courses;
}

class _AssessmentListScreenState extends State<AssessmentListScreen> {
  /// Every line ever shown, so one that is removed can still be brought back
  /// with Undo. Disposed together with the screen.
  final _allLines = <_Line>[];
  late final List<_YearDraft> _years = [
    for (final year in widget.portfolio.info.assessmentList)
      _YearDraft(year.yearLevel, [
        for (final course in year.courses)
          _CourseDraft(_line(course.name), [
            for (final assessment in course.assessments) _line(assessment),
          ]),
      ]),
  ];
  late final List<Object> _initial = _snapshot();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initial; // capture what was saved before anything is edited
  }

  @override
  void dispose() {
    for (final line in _allLines) {
      line.controller.dispose();
      line.focus.dispose();
    }
    super.dispose();
  }

  _Line _line([String text = '']) {
    final line = _Line(text);
    _allLines.add(line);
    return line;
  }

  _CourseDraft _blankCourse() => _CourseDraft(_line(), [_line()]);

  /// Typed text only: blank courses and lines are ignored.
  List<Object> _snapshot() => [
    for (final year in _years)
      for (final course in year.courses)
        if (!course.isBlank) ...[
          year.level,
          '# ${course.name.text}',
          for (final line in course.assessments)
            if (line.text.isNotEmpty) line.text,
        ],
  ];

  bool get _hasChanges => !listEquals(_initial, _snapshot());

  void _focusSoon(_Line line) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) line.focus.requestFocus();
      });

  // ── Editing ───────────────────────────────────────────────────────────────
  Future<void> _addYear() async {
    final used = {for (final year in _years) year.level};
    final open = AssessmentYear.levels.where((l) => !used.contains(l)).toList();
    final level = await showModalBottomSheet<int>(
      context: context,
      sheetAnimationStyle: Motion.sheetStyle,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Add year level', style: AppTextStyles.h3),
              ),
              for (final level in open)
                ListTile(
                  key: Key('pick-year-$level'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(
                    Icons.school_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    AssessmentYear.nameOf(level),
                    style: AppTextStyles.bodyMedium,
                  ),
                  onTap: () => Navigator.pop(sheetContext, level),
                ),
            ],
          ),
        ),
      ),
    );
    if (level == null || !mounted) return;
    // Ends any Undo first: bringing back a removed year could list it twice.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final course = _blankCourse();
    setState(() {
      _years
        ..add(_YearDraft(level, [course]))
        ..sort((a, b) => a.level.compareTo(b.level));
    });
    _focusSoon(course.name);
  }

  void _addCourse(_YearDraft year) {
    final course = _blankCourse();
    setState(() => year.courses.add(course));
    _focusSoon(course.name);
  }

  void _addAssessment(_CourseDraft course, {_Line? after}) {
    // Reuse a line that is still blank instead of stacking empty ones.
    final index = after == null
        ? course.assessments.length
        : course.assessments.indexOf(after) + 1;
    if (index < course.assessments.length &&
        course.assessments[index].text.isEmpty) {
      return _focusSoon(course.assessments[index]);
    }
    if (course.assessments.length >= AssessmentYear.maxAssessments) return;
    final line = _line();
    setState(() => course.assessments.insert(index, line));
    _focusSoon(line);
  }

  /// Removes right away and offers Undo, like deleting a file.
  void _remove<T>(List<T> from, T item, {String? message}) {
    final index = from.indexOf(item);
    if (index < 0) return;
    setState(() => from.removeAt(index));
    if (message == null) return;
    AppHaptics.destructive();
    AppToast.show(
      context,
      message,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (!mounted) return;
          setState(() => from.insert(index.clamp(0, from.length), item));
        },
      ),
    );
  }

  void _removeYear(_YearDraft year) => _remove(
    _years,
    year,
    message: year.courses.every((course) => course.isBlank)
        ? null
        : 'Removed ${AssessmentYear.nameOf(year.level)}.',
  );

  void _removeCourse(_YearDraft year, _CourseDraft course) => _remove(
    year.courses,
    course,
    message: course.isBlank
        ? null
        : 'Removed ${course.name.text.isEmpty ? 'the course' : '“${course.name.text}”'}.',
  );

  // ── Saving ────────────────────────────────────────────────────────────────
  /// Checks every line and returns the first one with a problem.
  _Line? _validate() {
    _Line? first;
    void check(_Line line, String? error) {
      line.error = error;
      if (error != null) first ??= line;
    }

    for (final year in _years) {
      for (final course in year.courses) {
        for (final line in [course.name, ...course.assessments]) {
          line.error = null;
        }
        if (course.isBlank) continue;
        check(
          course.name,
          course.name.text.isEmpty
              ? 'Enter the course name.'
              : listedTextError(course.name.text, 'Course name'),
        );
        if (course.assessments.every((line) => line.text.isEmpty)) {
          if (course.assessments.isEmpty) course.assessments.add(_line());
          check(course.assessments.first, 'Add at least one assessment.');
          continue;
        }
        for (final line in course.assessments) {
          check(line, listedTextError(line.text, 'Assessment'));
        }
      }
    }
    return first;
  }

  List<AssessmentYear> get _result => [
    for (final year in _years)
      if (year.courses.any((course) => !course.isBlank))
        AssessmentYear(
          yearLevel: year.level,
          courses: [
            for (final course in year.courses)
              if (!course.isBlank)
                AssessmentCourse(
                  name: course.name.text,
                  assessments: [
                    for (final line in course.assessments)
                      if (line.text.isNotEmpty) line.text,
                  ],
                ),
          ],
        ),
  ];

  Future<void> _save() async {
    if (_saving) return;
    late final _Line? problem;
    setState(() => problem = _validate());
    if (problem case final line?) {
      AppHaptics.error();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        line.focus.requestFocus();
        if (line.key.currentContext case final target?) {
          Scrollable.ensureVisible(
            target,
            alignment: 0.2,
            duration: Motion.fast,
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final saved = await PortfolioScope.of(
        context,
      ).saveAssessmentList(widget.portfolio.id, _result);
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppToast.show(
        context,
        error is ApiException
            ? error.message
            : 'Unable to save the assessment list. Please try again.',
        kind: AppToastKind.error,
      );
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final empty = _years.isEmpty;
    return UnsavedChangesGuard(
      hasChanges: () => !_saving && _hasChanges,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: const GradBackAppBar(title: 'Assessment List'),
        // Still shown when a saved list was emptied, so that can be saved too.
        bottomNavigationBar: empty && !_hasChanges
            ? null
            : BottomActionBar(
                child: PrimaryButton(
                  key: const Key('save-assessment-list'),
                  label: 'Save List',
                  onPressed: _save,
                  isLoading: _saving,
                ),
              ),
        body: AbsorbPointer(
          absorbing: _saving,
          child: empty
              ? AppEmptyState(
                  icon: Icons.checklist_rounded,
                  title: 'No assessments listed yet',
                  description:
                      'List your quizzes, exams, projects and reports for '
                      'every course, by year level. They do not need a file.',
                  actionLabel: 'Add Year Level',
                  onAction: _addYear,
                )
              // Not a lazy list: every line must exist to scroll to its error.
              : SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Printed at the start of Assessments when you export '
                        'this portfolio.',
                        style: AppTextStyles.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      for (final year in _years) ...[
                        _yearCard(year),
                        const SizedBox(height: 14),
                      ],
                      if (_years.length < AssessmentYear.levels.length)
                        OutlinedButton.icon(
                          key: const Key('add-year'),
                          onPressed: _addYear,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add Year Level'),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _yearCard(_YearDraft year) => Container(
    key: ValueKey('year-${year.level}'),
    decoration: AppTheme.card(radius: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  AssessmentYear.nameOf(year.level),
                  style: AppTextStyles.h3.copyWith(color: AppColors.primary),
                ),
              ),
              IconButton(
                key: Key('remove-year-${year.level}'),
                tooltip: 'Remove ${AssessmentYear.nameOf(year.level)}',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
                onPressed: () => _removeYear(year),
              ),
            ],
          ),
        ),
        for (final (index, course) in year.courses.indexed) ...[
          Container(height: 1, color: AppColors.divider),
          _courseBlock(year, course, index),
        ],
        Container(height: 1, color: AppColors.divider),
        if (year.courses.length < AssessmentYear.maxCourses)
          TextButton.icon(
            key: Key('add-course-${year.level}'),
            onPressed: () => _addCourse(year),
            style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add Course'),
          ),
      ],
    ),
  );

  Widget _courseBlock(_YearDraft year, _CourseDraft course, int index) {
    final id = '${year.level}-$index';
    return Padding(
      key: ObjectKey(course),
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _lineField(
            course.name,
            fieldKey: 'course-$id',
            label: 'Course',
            hint: 'e.g. Human Computer Interaction',
            bold: true,
            removeTooltip: 'Remove course',
            onRemove: () => _removeCourse(year, course),
            onSubmitted: () => course.assessments.isEmpty
                ? _addAssessment(course)
                : _focusSoon(course.assessments.first),
          ),
          for (final (i, line) in course.assessments.indexed)
            _lineField(
              line,
              fieldKey: 'assessment-$id-$i',
              label: 'Assessment ${i + 1}',
              hint: 'e.g. Quiz on Evaluation Methods',
              bullet: true,
              removeTooltip: 'Remove assessment',
              onRemove: () => _remove(
                course.assessments,
                line,
                message: line.text.isEmpty ? null : 'Removed “${line.text}”.',
              ),
              onSubmitted: () {
                line.text.isEmpty
                    ? line.focus.unfocus()
                    : _addAssessment(course, after: line);
              },
            ),
          if (course.assessments.length < AssessmentYear.maxAssessments)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: Key('add-assessment-$id'),
                onPressed: () => _addAssessment(course),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  textStyle: AppTextStyles.labelLarge,
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add assessment'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _lineField(
    _Line line, {
    required String fieldKey,
    required String label,
    required String hint,
    required String removeTooltip,
    required VoidCallback onRemove,
    required VoidCallback onSubmitted,
    bool bold = false,
    bool bullet = false,
  }) => Padding(
    key: line.key,
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bullet)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 19, 10, 0),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        Expanded(
          child: Semantics(
            label: label,
            child: TextField(
              key: Key(fieldKey),
              controller: line.controller,
              focusNode: line.focus,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                LengthLimitingTextInputFormatter(AssessmentYear.maxTextLength),
              ],
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              ),
              // Keep the keyboard open; the next line takes the focus.
              onEditingComplete: () {},
              onSubmitted: (_) => onSubmitted(),
              onChanged: (_) {
                if (line.error != null) setState(() => line.error = null);
              },
              decoration: InputDecoration(
                hintText: hint,
                isDense: true,
                errorText: line.error,
                errorMaxLines: 2,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: Key('remove-$fieldKey'),
          tooltip: removeTooltip,
          icon: Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
          onPressed: onRemove,
        ),
      ],
    ),
  );
}
