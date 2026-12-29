import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/portfolio/customize_college_report_screen.dart';
import 'package:proport_app/screens/portfolio/customize_portfolio_format_screen.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_models.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/college_report_models.dart';
import 'package:proport_app/services/portfolio_scope.dart';
import 'package:proport_app/services/portfolio_service.dart';
import 'package:proport_app/services/portfolio_template.dart';
import 'support/portfolio_template_test_support.dart';

Map<String, dynamic> _record() => {
  'id': 'saved',
  'fullName': 'Student',
  'yearAndSection': '4A',
  'schedule': 'Monday 9:00 AM - 10:00 AM',
  'instructorName': 'Instructor',
  'course': 'Portfolio',
  'courseCode': 'P401',
  'semesterAndYear': '1st Semester, A.Y. 2026-2027',
  'createdAt': '2026-01-01T00:00:00Z',
  'updatedAt': '2026-01-01T00:00:00Z',
};

class _Auth extends AuthService {
  Map<String, dynamic> record = _record();
  Map<String, dynamic>? patch;

  @override
  Future<Map<String, dynamic>> authenticatedGetJson(String path) async => {
    'data': {'template': portfolioTemplateJson()},
  };

  @override
  Future<Map<String, dynamic>> authenticatedPatchJson(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    patch = body;
    record = {...record, ...body};
    return {
      'data': {'portfolio': record},
    };
  }
}

CollegeReportTemplate _reportTemplate() => CollegeReportTemplate.fromJson({
  'version': 2,
  'title': 'The College Report',
  'instructions': 'Check your answers in the boxes.',
  'sections': [
    {
      'id': 's01',
      'label': '1.',
      'prompt': 'How often have you done each of the following?',
      'responseType': 'choice',
      'options': [
        {'value': 'often', 'label': 'Often'},
      ],
      'questions': [
        {'key': 's01-q01', 'label': 'a.', 'text': 'Asked questions in class'},
        {'key': 's01-q02', 'label': 'b.', 'text': 'Made a class presentation'},
      ],
    },
    {
      'id': 's02',
      'label': '2.',
      'prompt': 'Rate your exams.',
      'responseType': 'rating',
      'options': [
        {'value': 1, 'label': '1'},
      ],
      'questions': [
        {'key': 's02-q01', 'label': '', 'text': 'Rate your exams.'},
      ],
    },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'older servers without title page or font settings use the defaults',
    () {
      final template = testPortfolioTemplate();
      expect(template.titlePage.title, 'ACADEMIC PORTFOLIO');
      expect(template.titlePage.fields, hasLength(7));
      expect(template.typography.fontFamily, 'arimo');
      expect(template.titlePage.institution, 'New Era University');
      expect(template.titlePage.fields.first.key, 'course');
    },
  );

  test('the design version is echoed only when the server sent one', () {
    final json = portfolioTemplateJson();
    expect(PortfolioTemplate.fromJson(json).designVersion, isNull);
    expect(
      const PortfolioTemplateOverride(
        includeTableOfContents: true,
      ).toJson().containsKey('designVersion'),
      isFalse,
    );
    final current = PortfolioTemplate.fromJson({...json, 'designVersion': 2});
    expect(current.designVersion, 2);
    expect(
      current
          .withOverrides(
            const PortfolioTemplateOverride(includeTableOfContents: false),
          )
          .designVersion,
      2,
    );
    final saved = PortfolioTemplateOverride.fromJson({'designVersion': 2});
    expect(saved.toJson(), {'designVersion': 2});
    expect(saved.isEmpty, isTrue);
  });

  test(
    'saved title page, font and College Report formats round-trip and merge',
    () {
      final saved = PortfolioTemplateOverride.fromJson({
        'titlePage': {
          'title': 'LEARNING PORTFOLIO',
          'subtitle': '',
          'showSeal': false,
          'fields': [
            {'key': 'instructorName', 'label': 'Adviser', 'order': 1},
            {'key': 'schedule', 'enabled': false},
          ],
        },
        'typography': {
          'fontFamily': 'tinos',
          'fontSize': 11,
          'lineSpacing': 'double',
        },
        'collegeReport': {
          'sections': [
            {'id': 's02', 'enabled': false},
          ],
          'questions': [
            {'key': 's01-q01', 'text': 'Asked questions'},
          ],
        },
      });
      final effective = testPortfolioTemplate().withOverrides(saved);
      expect(effective.titlePage.title, 'LEARNING PORTFOLIO');
      expect(effective.titlePage.subtitle, '');
      expect(effective.titlePage.institution, 'New Era University');
      expect(effective.titlePage.showSeal, isFalse);
      expect(effective.titlePage.fields.first.label, 'Adviser');
      expect(
        effective.titlePage.fields
            .singleWhere((f) => f.key == 'schedule')
            .enabled,
        isFalse,
      );
      expect(effective.typography.fontFamily, 'tinos');
      expect(effective.typography.fontSize, 11);

      final json = saved.toJson();
      expect(json['collegeReport'], {
        'sections': [
          {'id': 's02', 'enabled': false},
        ],
        'questions': [
          {'key': 's01-q01', 'text': 'Asked questions'},
        ],
      });
      final again = PortfolioTemplateOverride.fromJson(json);
      expect(again.toJson(), json);
      expect(const PortfolioTemplateOverride().isEmpty, isTrue);
    },
  );

  testWidgets(
    'student edits the title page and font at 320px and both are saved',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _Auth();
      final service = PortfolioService(authService: auth);
      addTearDown(auth.dispose);
      addTearDown(service.dispose);

      await tester.pumpWidget(
        PortfolioScope(
          portfolioService: service,
          child: MaterialApp(
            home: CustomizePortfolioFormatScreen(
              portfolio: PortfolioRecord.fromJson(auth.record),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final titleCard = find.byKey(const Key('title-page-card'));
      await tester.ensureVisible(titleCard);
      await tester.tap(find.text('Title Page'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('title-page-title-input')),
        'LEARNING PORTFOLIO',
      );
      await tester.enterText(
        find.byKey(const Key('title-page-subtitle-input')),
        '',
      );
      final seal = find.byKey(const Key('title-page-seal-toggle'));
      await tester.ensureVisible(seal);
      await tester.tap(seal);
      final schedule = find.byKey(const Key('title-field-toggle-schedule'));
      await tester.ensureVisible(schedule);
      await tester.tap(schedule);
      final moveUp = find.byKey(const Key('move-up-title-field-courseCode'));
      await tester.ensureVisible(moveUp);
      await tester.tap(moveUp);
      await tester.pumpAndSettle();

      final fontCard = find.text('Font & Spacing');
      await tester.ensureVisible(fontCard);
      await tester.tap(fontCard);
      await tester.pumpAndSettle();
      final font = find.byKey(const Key('font-family-select'));
      await tester.ensureVisible(font);
      await tester.tap(font);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tinos (looks like Times New Roman)').last);
      await tester.pumpAndSettle();

      final save = find.byKey(const Key('save-customization-btn'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final overrides =
          auth.patch!['templateOverrides'] as Map<String, dynamic>;
      final titlePage = overrides['titlePage'] as Map<String, dynamic>;
      expect(titlePage['title'], 'LEARNING PORTFOLIO');
      expect(titlePage['subtitle'], '');
      expect(titlePage['showSeal'], isFalse);
      final fields = (titlePage['fields'] as List).cast<Map<String, dynamic>>();
      expect(fields.first['key'], 'courseCode');
      expect(
        fields.singleWhere((f) => f['key'] == 'schedule')['enabled'],
        isFalse,
      );
      expect(overrides['typography'], {
        'fontFamily': 'tinos',
        'fontSize': 12,
        'lineSpacing': 'default',
      });
      expect(overrides.containsKey('collegeReport'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a title made only of numbers is not saved', (tester) async {
    final auth = _Auth();
    final service = PortfolioService(authService: auth);
    addTearDown(auth.dispose);
    addTearDown(service.dispose);

    await tester.pumpWidget(
      PortfolioScope(
        portfolioService: service,
        child: MaterialApp(
          home: CustomizePortfolioFormatScreen(
            portfolio: PortfolioRecord.fromJson(auth.record),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('title-page-card')));
    await tester.tap(find.text('Title Page'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('title-page-title-input')),
      '2026',
    );
    await tester.pump();
    const error = 'Title needs words, not only numbers or symbols.';
    expect(find.text(error), findsOneWidget);

    final save = find.byKey(const Key('save-customization-btn'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(auth.patch, isNull);
    expect(find.text(error), findsNWidgets(2));

    await tester.enterText(
      find.byKey(const Key('title-page-title-input')),
      'Portfolio 2026',
    );
    await tester.pump();
    expect(find.text(error), findsOneWidget);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      (auth.patch!['templateOverrides'] as Map)['titlePage']['title'],
      'Portfolio 2026',
    );
  });

  testWidgets(
    'College Report screen hides and rewords questions and returns the format',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      CollegeReportFormat? result;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.push<CollegeReportFormat>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CustomizeCollegeReportScreen(
                      template: _reportTemplate(),
                      initial: const CollegeReportFormat(),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // The prompt-only rating item is edited through its section, not twice.
      expect(find.byKey(const Key('reword-question-s02-q01')), findsNothing);

      await tester.tap(find.byKey(const Key('show-question-s01-q02')));
      await tester.tap(find.byKey(const Key('reword-question-s01-q01')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('reword-input')),
        'Asked questions during class',
      );
      await tester.tap(find.byKey(const Key('reword-save-btn')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Asked questions during class'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('show-section-s02')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('college-report-format-done-btn')));
      await tester.pumpAndSettle();

      expect(result!.hiddenQuestions, {'s01-q02'});
      expect(result!.questionTexts, {
        's01-q01': 'Asked questions during class',
      });
      expect(result!.hiddenSections, {'s02'});
      expect(tester.takeException(), isNull);
    },
  );
}
