// LOCATION: lib/screens/portfolio/portfolio_info_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../constants/app_colors.dart';
import '../../constants/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/auth_scope.dart';
import '../../services/portfolio_scope.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/grad_app_bar.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/unsaved_changes_guard.dart';
import 'models/portfolio_models.dart';
import 'models/portfolio_schedule.dart';
import 'models/academic_term.dart';
import 'portfolio_summary_screen.dart';
import 'widgets/portfolio_schedule_picker.dart';
import 'widgets/portfolio_text_field.dart';
import 'widgets/step_indicator.dart';
import '../../widgets/app_toast.dart';
import '../../utils/haptics.dart';

/// Collects and persists portfolio title-page information.
class PortfolioInfoScreen extends StatefulWidget {
  const PortfolioInfoScreen({super.key, this.portfolio});

  final PortfolioRecord? portfolio;

  @override
  State<PortfolioInfoScreen> createState() => _PortfolioInfoScreenState();
}

class _PortfolioInfoScreenState extends State<PortfolioInfoScreen>
    with SingleTickerProviderStateMixin {
  bool _isSaving = false;
  PortfolioRecord? _createdPortfolio;
  Map<String, String> _errors = {};
  final _fieldKeys = {
    for (final key in PortfolioInfo.fieldLabels.keys) key: GlobalKey(),
  };
  final _focusNodes = {
    for (final key in PortfolioInfo.fieldLabels.keys.where(
      (key) => key != 'schedule',
    ))
      key: FocusNode(),
  };
  // ─── Controllers ─────────────────────────────────────────────────────────────
  final _fullNameCtrl = TextEditingController();
  final _yearSectionCtrl = TextEditingController();
  String? _scheduleDay;
  TimeOfDay? _scheduleStartTime;
  TimeOfDay? _scheduleEndTime;
  String? _legacySchedule;
  final _instructorCtrl = TextEditingController();
  final _courseCtrl = TextEditingController();
  final _courseCodeCtrl = TextEditingController();
  final _semesterYearCtrl = TextEditingController();
  String? _semester;
  String? _legacyTerm;
  bool _prefillStarted = false;
  final _edited = <String>{};
  Map<String, String> _creativeTitles = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prefillStarted || widget.portfolio != null) return;
    _prefillStarted = true;
    // Start from the account profile so a first portfolio does not ask the
    // student to retype their name; a previous portfolio still wins below.
    final user = AuthScope.maybeRead(context)?.user;
    if (user != null && _fullNameCtrl.text.isEmpty) {
      final last = user.lastName.trim();
      final first = user.firstName.trim();
      _fullNameCtrl.text = [last, first].where((s) => s.isNotEmpty).join(', ');
    }
    final service = PortfolioScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final records = await service.loadPortfolios();
        if (!mounted || records.isEmpty) return;
        final sorted = records.toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        setState(() => _prefill(sorted.first.info));
      } catch (_) {
        if (mounted) {
          _showError(
            'Saved title-page details could not be loaded. You can still enter them below.',
          );
        }
      }
    });
  }

  void _prefill(PortfolioInfo info) {
    _creativeTitles = info.creativeTitles;
    final values = info.normalizedMap;
    final controllers = {
      'fullName': _fullNameCtrl,
      'yearAndSection': _yearSectionCtrl,
      'instructorName': _instructorCtrl,
      'course': _courseCtrl,
      'courseCode': _courseCodeCtrl,
    };
    for (final entry in controllers.entries) {
      if (!_edited.contains(entry.key)) entry.value.text = values[entry.key]!;
    }
    if (!_edited.contains('semesterAndYear')) {
      final term = AcademicTerm.parse(info.semesterAndYear);
      _semester = term.$1;
      _semesterYearCtrl.text = term.$2;
      _legacyTerm = term.$1 == null || term.$2.isEmpty
          ? info.semesterAndYear
          : null;
    }
    if (!_edited.contains('schedule')) {
      final parsed = PortfolioSchedule.tryParse(info.schedule);
      _legacySchedule = parsed == null ? info.schedule : null;
      _scheduleDay = parsed?.day;
      _scheduleStartTime = parsed?.startTime;
      _scheduleEndTime = parsed?.endTime;
    }
  }

  late final _textControllers = {
    'fullName': _fullNameCtrl,
    'yearAndSection': _yearSectionCtrl,
    'instructorName': _instructorCtrl,
    'course': _courseCtrl,
    'courseCode': _courseCodeCtrl,
  };

  /// While a field shows an error, re-check it on every keystroke so the
  /// message updates or clears as soon as the value is fixed. A number typed
  /// into a name field is flagged right away instead of on leaving it.
  void _onFieldChanged(String key, String value) {
    setState(() {
      _edited.add(key);
      final digitInName =
          (key == 'fullName' || key == 'instructorName') &&
          RegExp(r'\p{N}', unicode: true).hasMatch(value);
      if (_errors.containsKey(key) || digitInName) {
        _setFieldError(key, value);
      }
    });
  }

  void _setFieldError(String key, String value) {
    final error = PortfolioInfo.fieldError(key, value);
    if (error == null) {
      _errors.remove(key);
    } else {
      _errors[key] = error;
    }
  }

  /// Check a field as soon as the student leaves it.
  void _onFocusChanged(String key) {
    final node = _focusNodes[key];
    if (node == null || node.hasFocus || !_edited.contains(key) || !mounted) {
      return;
    }
    setState(() => _setFieldError(key, _textControllers[key]!.text));
  }

  // ─── Entrance animation ───────────────────────────────────────────────────────
  late final AnimationController _entranceCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    for (final key in _textControllers.keys) {
      _focusNodes[key]?.addListener(() => _onFocusChanged(key));
    }
    final info = widget.portfolio?.info;
    if (info != null) {
      _creativeTitles = info.creativeTitles;
      _fullNameCtrl.text = info.fullName;
      _yearSectionCtrl.text = info.yearAndSection;
      final parsedSchedule = PortfolioSchedule.tryParse(info.schedule);
      if (parsedSchedule == null) {
        _legacySchedule = info.schedule;
      } else {
        _scheduleDay = parsedSchedule.day;
        _scheduleStartTime = parsedSchedule.startTime;
        _scheduleEndTime = parsedSchedule.endTime;
      }
      _instructorCtrl.text = info.instructorName;
      _courseCtrl.text = info.course;
      _courseCodeCtrl.text = info.courseCode;
      final term = AcademicTerm.parse(info.semesterAndYear);
      _semester = term.$1;
      _semesterYearCtrl.text = term.$2;
      _legacyTerm = term.$1 == null || term.$2.isEmpty
          ? info.semesterAndYear
          : null;
    }
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _fadeAnim = CurvedAnimation(
      parent: _entranceCtrl,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
    _slideAnim = Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _entranceCtrl,
            curve: const Interval(0.0, 1.0, curve: Curves.easeOutCubic),
          ),
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _entranceCtrl.forward();
    });
  }

  @override
  void dispose() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    _fullNameCtrl.dispose();
    _yearSectionCtrl.dispose();
    _instructorCtrl.dispose();
    _courseCtrl.dispose();
    _courseCodeCtrl.dispose();
    _semesterYearCtrl.dispose();
    _entranceCtrl.dispose();
    super.dispose();
  }

  // ─── Validation & navigation ──────────────────────────────────────────────────
  Future<void> _onNext() async {
    if (_isSaving) return;
    // Summary may have saved section titles since this form was first opened.
    // Preserve that shared saved state when navigating back and then Next again.
    final savedId = widget.portfolio?.id ?? _createdPortfolio?.id;
    final saved = PortfolioScope.of(
      context,
    ).portfolios.where((p) => p.id == savedId).firstOrNull;
    if (saved != null) _creativeTitles = saved.info.creativeTitles;
    final schedule =
        _scheduleDay == null ||
            _scheduleStartTime == null ||
            _scheduleEndTime == null
        ? null
        : PortfolioSchedule(
            day: _scheduleDay!,
            startTime: _scheduleStartTime!,
            endTime: _scheduleEndTime!,
          );
    final info = PortfolioInfo(
      fullName: _fullNameCtrl.text.trim(),
      creativeTitles: _creativeTitles,
      yearAndSection: _yearSectionCtrl.text.trim(),
      schedule: schedule?.formatted ?? '',
      instructorName: _instructorCtrl.text.trim(),
      course: _courseCtrl.text.trim(),
      courseCode: _courseCodeCtrl.text.trim(),
      semesterAndYear:
          '${_semester ?? ''}, A.Y. ${_semesterYearCtrl.text.trim()}',
    );

    final errors = info.validationErrors;
    if (_semester == null) {
      errors['semesterAndYear'] = 'Please select a semester.';
    } else if (AcademicTerm.validateYear(_semesterYearCtrl.text)
        case final String error) {
      errors['semesterAndYear'] = error;
    }
    final scheduleError = _scheduleDay == null
        ? 'Please select a schedule day.'
        : _scheduleStartTime == null
        ? 'Please select a start time.'
        : _scheduleEndTime == null
        ? 'Please select an end time.'
        : !schedule!.hasValidRange
        ? 'End time must be later than start time.'
        : null;
    if (scheduleError != null) errors['schedule'] = scheduleError;
    setState(() => _errors = errors);
    if (errors.isNotEmpty) {
      AppHaptics.error();
      final first = PortfolioInfo.fieldLabels.keys.firstWhere(
        errors.containsKey,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusNodes[first]?.requestFocus();
        final fieldContext = _fieldKeys[first]?.currentContext;
        if (fieldContext != null) {
          Scrollable.ensureVisible(
            fieldContext,
            alignment: 0.05,
            duration: const Duration(milliseconds: 200),
          );
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final service = PortfolioScope.of(context);
      final existing = widget.portfolio;
      if (existing != null) {
        await service.updatePortfolio(existing.id, info);
        _edited.clear();
        if (mounted) Navigator.pop(context, true);
        return;
      }

      final created = _createdPortfolio;
      final saved = created == null
          ? await service.createPortfolio(info)
          : await service.updatePortfolio(created.id, info);
      _createdPortfolio = saved;
      _edited.clear();
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 350),
          pageBuilder: (_, _, _) => PortfolioSummaryScreen(portfolio: saved),
          transitionsBuilder: (_, anim, _, child) => FadeTransition(
            opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
            child: SlideTransition(
              position:
                  Tween<Offset>(
                    begin: const Offset(0.05, 0),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(parent: anim, curve: Curves.easeOutCubic),
                  ),
              child: child,
            ),
          ),
        ),
      );
    } on ApiException catch (error) {
      _showError(error.message);
    } catch (_) {
      _showError('Unable to save the portfolio. Please try again.');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      AppToast.build(
        message: msg,
        kind: AppToastKind.error,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  // ─── Build ────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final isEditing = widget.portfolio != null;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isEditing ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: UnsavedChangesGuard(
        hasChanges: () => _edited.isNotEmpty && !_isSaving,
        child: Scaffold(
          backgroundColor: AppColors.background,
          appBar: isEditing
              ? const GradBackAppBar(title: 'Edit Portfolio')
              : null,
          bottomNavigationBar: BottomActionBar(
            child: PrimaryButton(
              label: isEditing ? 'Save Changes' : 'Next',
              onPressed: _onNext,
              isLoading: _isSaving,
              height: 52,
            ),
          ),
          body: Column(
            children: [
              if (!isEditing)
                const PortfolioStepHeader(step: 1, title: 'Title Page'),
              Expanded(
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: SlideTransition(
                    position: _slideAnim,
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormGroupLabel('Student'),
                          _FieldGroup(
                            children: [
                              // ── Full Name* ─────────────────────────────────
                              PortfolioTextField(
                                controller: _fullNameCtrl,
                                key: _fieldKeys['fullName'],
                                focusNode: _focusNodes['fullName'],
                                errorText: _errors['fullName'],
                                onChanged: (value) =>
                                    _onFieldChanged('fullName', value),
                                label: 'Full Name',
                                hint: 'Dela Cruz, John',
                                required: true,
                                keyboardType: TextInputType.name,
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 14),

                              // ── Year & Section* ────────────────────────────
                              PortfolioTextField(
                                controller: _yearSectionCtrl,
                                key: _fieldKeys['yearAndSection'],
                                focusNode: _focusNodes['yearAndSection'],
                                errorText: _errors['yearAndSection'],
                                onChanged: (value) =>
                                    _onFieldChanged('yearAndSection', value),
                                label: 'Year & Section',
                                hint: 'e.g. 4BSIT-1',
                                required: true,
                                textInputAction: TextInputAction.next,
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          const FormGroupLabel('Schedule'),
                          _FieldGroup(
                            children: [
                              // ── Schedule* ──────────────────────────────────
                              PortfolioSchedulePicker(
                                key: _fieldKeys['schedule'],
                                day: _scheduleDay,
                                startTime: _scheduleStartTime,
                                endTime: _scheduleEndTime,
                                legacyValue: _legacySchedule,
                                onDayChanged: (value) => setState(() {
                                  _edited.add('schedule');
                                  _scheduleDay = value;
                                  _legacySchedule = null;
                                }),
                                onStartTimeChanged: (value) => setState(() {
                                  _edited.add('schedule');
                                  _scheduleStartTime = value;
                                  _legacySchedule = null;
                                }),
                                onEndTimeChanged: (value) => setState(() {
                                  _edited.add('schedule');
                                  _scheduleEndTime = value;
                                  _legacySchedule = null;
                                }),
                              ),
                              if (_errors['schedule'] != null)
                                Text(
                                  _errors['schedule']!,
                                  style: const TextStyle(
                                    color: AppColors.danger,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          const FormGroupLabel('Class'),
                          _FieldGroup(
                            children: [
                              // ── Instructor's Name* ─────────────────────────
                              PortfolioTextField(
                                controller: _instructorCtrl,
                                key: _fieldKeys['instructorName'],
                                focusNode: _focusNodes['instructorName'],
                                errorText: _errors['instructorName'],
                                onChanged: (value) =>
                                    _onFieldChanged('instructorName', value),
                                label: "Instructor's Name",
                                hint: 'First Name, Middle Initial, Last name',
                                required: true,
                                keyboardType: TextInputType.name,
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 14),

                              // ── Course ─────────────────────────────────────
                              PortfolioTextField(
                                controller: _courseCtrl,
                                key: _fieldKeys['course'],
                                focusNode: _focusNodes['course'],
                                errorText: _errors['course'],
                                onChanged: (value) =>
                                    _onFieldChanged('course', value),
                                required: true,
                                label: 'Course',
                                hint: 'Free Elective',
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 14),

                              // ── Course Code ────────────────────────────────
                              PortfolioTextField(
                                controller: _courseCodeCtrl,
                                key: _fieldKeys['courseCode'],
                                focusNode: _focusNodes['courseCode'],
                                errorText: _errors['courseCode'],
                                onChanged: (value) =>
                                    _onFieldChanged('courseCode', value),
                                required: true,
                                label: 'Course Code',
                                hint: 'e.g. CCSFE4-18',
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 14),

                              // ── Semester & Academic Year ───────────────────
                              if (_legacyTerm != null)
                                Text(
                                  'Previously saved: $_legacyTerm. Select a semester and academic year to update it.',
                                ),
                              const _FieldLabel('Semester'),
                              DropdownButtonFormField<String>(
                                key: ValueKey('portfolio-semester-$_semester'),
                                initialValue: _semester,
                                decoration: InputDecoration(
                                  labelText: 'Semester',
                                  floatingLabelBehavior:
                                      FloatingLabelBehavior.never,
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 13,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppColors.cardBorder,
                                      width: 1.2,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(
                                      color: AppColors.primary,
                                      width: 1.8,
                                    ),
                                  ),
                                ),
                                items: [
                                  for (final value in AcademicTerm.semesters)
                                    DropdownMenuItem(
                                      value: value,
                                      child: Text(value),
                                    ),
                                ],
                                onChanged: (value) => setState(() {
                                  _edited.add('semesterAndYear');
                                  _semester = value;
                                  _errors.remove('semesterAndYear');
                                }),
                              ),
                              const SizedBox(height: 14),
                              PortfolioTextField(
                                controller: _semesterYearCtrl,
                                key: _fieldKeys['semesterAndYear'],
                                focusNode: _focusNodes['semesterAndYear'],
                                errorText: _errors['semesterAndYear'],
                                onChanged: (_) => setState(() {
                                  _edited.add('semesterAndYear');
                                  _errors.remove('semesterAndYear');
                                }),
                                required: true,
                                label: 'Academic Year',
                                hint: '2025-2026',
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _onNext(),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// White card that groups related fields.
class _FieldGroup extends StatelessWidget {
  const _FieldGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: AppTheme.card(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Text(
            text,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
          Text(
            '*',
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }
}
