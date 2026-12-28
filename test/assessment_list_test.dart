import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/portfolio/assessment_list_screen.dart';
import 'package:proport_app/screens/portfolio/models/assessment_list.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_models.dart';
import 'package:proport_app/screens/portfolio/portfolio_info_screen.dart';
import 'package:proport_app/screens/portfolio/portfolio_list_screen.dart';
import 'package:proport_app/screens/portfolio/portfolio_preview_screen.dart';
import 'package:proport_app/screens/portfolio/portfolio_summary_screen.dart';
import 'package:proport_app/services/api_client.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/document_scope.dart';
import 'package:proport_app/services/document_service.dart';
import 'package:proport_app/services/portfolio_export_service.dart';
import 'package:proport_app/services/portfolio_scope.dart';
import 'package:proport_app/services/portfolio_service.dart';
import 'package:proport_app/services/secure_token_store.dart';

import 'support/portfolio_export_test_support.dart';
import 'support/portfolio_template_test_support.dart';

const _list = [
  {
    'yearLevel': 2,
    'courses': [
      {
        'name': 'Human Computer Interaction',
        'assessments': ['Quiz on Evaluation Methods', 'Case Study'],
      },
    ],
  },
  {
    'yearLevel': 4,
    'courses': [
      {
        'name': 'Capstone',
        'assessments': ['Abridge'],
      },
    ],
  },
];

void main() {
  group('model', () {
    test('a list survives JSON, copyWith and the export content', () {
      final info = PortfolioInfo.fromJson(_portfolio(_list));
      expect(info.normalizedMap['assessmentList'], _list);
      expect(info.copyWith(course: 'New').assessmentList, info.assessmentList);
      expect(info.assessmentList.first.heading, 'Second Year Assessment');
      expect(info.assessmentList.totalsLabel, '2 courses, 3 assessments');
    });

    test('a portfolio without a list sends no assessmentList key', () {
      final info = PortfolioInfo.fromJson(_portfolio());
      expect(info.assessmentList, isEmpty);
      expect(info.normalizedMap, isNot(contains('assessmentList')));
    });
  });

  testWidgets('starts empty, then adds a year, course and assessments', (
    tester,
  ) async {
    _phone(tester);
    final app = await _pump(tester, _portfolio());
    expect(find.text('No assessments listed yet'), findsOneWidget);
    expect(find.text('Save List'), findsNothing);

    await tester.tap(find.text('Add Year Level'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pick-year-3')));
    await tester.pumpAndSettle();
    expect(find.text('Third Year'), findsOneWidget);

    // The keyboard's Next goes to the first assessment, then adds new ones.
    await tester.enterText(
      find.byKey(const Key('course-3-0')),
      ' Operating Systems ',
    );
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(_focused(tester, 'assessment-3-0-0'), isTrue);
    await tester.enterText(
      find.byKey(const Key('assessment-3-0-0')),
      'Laboratory Assessments',
    );
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(_focused(tester, 'assessment-3-0-1'), isTrue);
    await tester.enterText(
      find.byKey(const Key('assessment-3-0-1')),
      'Quiz on CPU Scheduling',
    );
    // A blank extra line and a blank course are ignored.
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    await _tap(tester, const Key('add-course-3'));

    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(app.auth.patches.single, {
      'assessmentList': [
        {
          'yearLevel': 3,
          'courses': [
            {
              'name': 'Operating Systems',
              'assessments': [
                'Laboratory Assessments',
                'Quiz on CPU Scheduling',
              ],
            },
          ],
        },
      ],
    });
    expect(find.byType(AssessmentListScreen), findsNothing);
    expect(app.saved!.info.assessmentList.single.yearLevel, 3);
  });

  testWidgets('used years are not offered again and stay in order', (
    tester,
  ) async {
    _phone(tester);
    await _pump(tester, _portfolio(_list));
    await _tap(tester, const Key('add-year'));
    expect(find.byKey(const Key('pick-year-2')), findsNothing);
    expect(find.byKey(const Key('pick-year-4')), findsNothing);
    await tester.tap(find.byKey(const Key('pick-year-3')));
    await tester.pumpAndSettle();
    double top(int year) =>
        tester.getTopLeft(find.byKey(ValueKey('year-$year'))).dy;
    expect(top(2), lessThan(top(3)));
    expect(top(3), lessThan(top(4)));
  });

  testWidgets('missing names, missing assessments and < > are explained', (
    tester,
  ) async {
    _phone(tester);
    final app = await _pump(tester, _portfolio(_list));
    await tester.enterText(find.byKey(const Key('course-2-0')), '');
    await tester.enterText(find.byKey(const Key('assessment-2-0-1')), '<b>');
    await tester.enterText(find.byKey(const Key('assessment-4-0-0')), '');
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(find.text('Enter the course name.'), findsOneWidget);
    expect(find.text('Assessment cannot use < or >.'), findsOneWidget);
    expect(find.text('Add at least one assessment.'), findsOneWidget);
    expect(_focused(tester, 'course-2-0'), isTrue);
    expect(app.auth.patches, isEmpty);

    // Fixing a field clears its message.
    await tester.enterText(find.byKey(const Key('course-2-0')), 'HCI');
    await tester.pump();
    expect(find.text('Enter the course name.'), findsNothing);
  });

  testWidgets('removing can be undone, and an emptied list can be saved', (
    tester,
  ) async {
    _phone(tester);
    final app = await _pump(tester, _portfolio(_list));
    await _tap(tester, const Key('remove-course-2-0'));
    expect(find.text('Removed “Human Computer Interaction”.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Human Computer Interaction'), findsOneWidget);
    expect(find.text('Case Study'), findsOneWidget);

    await _tap(tester, const Key('remove-year-2'));
    // Adding a year ends the Undo, so no year can be listed twice.
    await _tap(tester, const Key('add-year'));
    await tester.tap(find.byKey(const Key('pick-year-2')));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    await _tap(tester, const Key('remove-year-2'));
    await _tap(tester, const Key('remove-year-4'));
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(app.auth.patches.single, {'assessmentList': <Object>[]});
  });

  testWidgets('leaving asks only when something changed', (tester) async {
    _phone(tester);
    await _pump(tester, _portfolio(_list));
    await tester.enterText(
      find.byKey(const Key('assessment-4-0-0')),
      'Final Defense',
    );
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unsaved-changes-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('unsaved-changes-stay')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('assessment-4-0-0')),
      'Abridge',
    );
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();
    expect(find.byType(AssessmentListScreen), findsNothing);
  });

  testWidgets('a failed save keeps what was typed', (tester) async {
    _phone(tester);
    final app = await _pump(tester, _portfolio(_list));
    app.auth.failPatch = true;
    await tester.enterText(find.byKey(const Key('course-4-0')), 'Capstone 2');
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(find.text('Server is unavailable.'), findsOneWidget);
    expect(find.text('Capstone 2'), findsOneWidget);
    app.auth.failPatch = false;
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(
      app.saved!.info.assessmentList.last.courses.single.name,
      'Capstone 2',
    );
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, _portfolio(_list));
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Portfolios opens the list from the card menu', (
    tester,
  ) async {
    _phone(tester);
    await _pump(
      tester,
      _portfolio(_list),
      screen: (_) => const PortfolioListScreen(),
    );
    await tester.tap(find.byKey(const Key('menu-p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('assessments-p1')));
    await tester.pumpAndSettle();
    expect(find.byType(AssessmentListScreen), findsOneWidget);
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(find.text('Assessment list saved.'), findsOneWidget);
  });

  testWidgets('Summary shows the totals and passes the list to the export', (
    tester,
  ) async {
    _phone(tester);
    final app = await _pump(
      tester,
      _portfolio(_list),
      screen: (record) => PortfolioSummaryScreen(portfolio: record),
    );
    expect(find.text('2 courses, 3 assessments'), findsOneWidget);
    await _tap(tester, const Key('assessment-list-button'));
    await _tap(tester, const Key('remove-year-4'));
    await tester.tap(find.byKey(const Key('save-assessment-list')));
    await tester.pumpAndSettle();
    expect(find.text('1 course, 2 assessments'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Export Portfolio').last);
    await tester.tap(find.text('Export Portfolio').last);
    await tester.pumpAndSettle();
    expect(app.exporter.content!.assessmentList.single.yearLevel, 2);
  });

  testWidgets('the preview lists assessments under Accomplishments', (
    tester,
  ) async {
    _phone(tester);
    await _pump(
      tester,
      _portfolio(_list),
      screen: (record) => PortfolioPreviewScreen(portfolioInfo: record.info),
    );
    final list = find.byKey(const Key('preview-assessment-list'));
    expect(list, findsOneWidget);
    expect(
      find.descendant(of: list, matching: find.text('Second Year Assessment')),
      findsOneWidget,
    );
  });

  testWidgets('a new portfolio starts with the latest list', (tester) async {
    _phone(tester);
    final app = await _pump(
      tester,
      _portfolio(_list),
      screen: (_) => const PortfolioInfoScreen(),
    );
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(app.auth.posts.single['assessmentList'], _list);
  });

  test('the export request carries the list', () async {
    final auth = _Auth(_portfolio(_list));
    addTearDown(auth.dispose);
    final info = PortfolioInfo.fromJson(_portfolio(_list));
    await expectLater(
      DevicePortfolioExporter(authService: auth).generate(
        PortfolioExportContent(
          titleFields: {
            for (final entry in PortfolioInfo.fieldLabels.entries)
              entry.value: info.toMap()[entry.key] as String,
          },
          sections: const [],
          totalDocuments: 0,
          assessmentList: info.assessmentList,
        ),
        ExportFormat.pdf,
      ),
      throwsA(isA<PortfolioExportException>()),
    );
    expect(auth.exportBody!['assessmentList'], _list);
  });
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

bool _focused(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(Key(key))).focusNode!.hasFocus;

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

class _Harness {
  _Harness(this.auth, this.exporter);
  final _Auth auth;
  final MemoryPortfolioExporter exporter;
  PortfolioRecord? saved;
}

/// Opens [screen] (the editor by default) from a base page, like the app does.
Future<_Harness> _pump(
  WidgetTester tester,
  Map<String, dynamic> portfolio, {
  Widget Function(PortfolioRecord record)? screen,
}) async {
  final auth = _Auth(portfolio);
  final service = PortfolioService(authService: auth);
  final documents = DocumentService(authService: auth);
  addTearDown(() {
    documents.dispose();
    service.dispose();
    auth.dispose();
  });
  final harness = _Harness(auth, MemoryPortfolioExporter());
  final record = PortfolioRecord.fromJson(portfolio);
  await tester.pumpWidget(
    DocumentScope(
      documentService: documents,
      child: PortfolioScope(
        portfolioService: service,
        exporter: harness.exporter,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  final result = await Navigator.push<Object?>(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          screen?.call(record) ??
                          AssessmentListScreen(portfolio: record),
                    ),
                  );
                  if (result is PortfolioRecord) harness.saved = result;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return harness;
}

Map<String, dynamic> _portfolio([Object? assessmentList]) => {
  'id': 'p1',
  'fullName': 'Dela Cruz, Juan',
  'yearAndSection': '4BSIT-1',
  'schedule': 'Monday 8:00 AM - 10:00 AM',
  'instructorName': 'Maria Santos',
  'course': 'Seminars and Fieldtrips',
  'courseCode': 'CCSFE4-18',
  'semesterAndYear': '2nd Semester, A.Y. 2025-2026',
  'assessmentList': ?assessmentList,
  'createdAt': '2026-12-01T00:00:00.000Z',
  'updatedAt': '2026-12-01T00:00:00.000Z',
};

class _Auth extends AuthService {
  _Auth(this.portfolio) : super(tokenStore: _NoTokens());

  Map<String, dynamic> portfolio;
  bool failPatch = false;
  final patches = <Map<String, dynamic>>[];
  final posts = <Map<String, dynamic>>[];
  Map<String, dynamic>? exportBody;

  @override
  Future<Map<String, dynamic>> authenticatedGetJson(String path) async {
    if (path.endsWith('/template')) return portfolioTemplateEnvelope();
    if (path.endsWith('/categories')) {
      return {
        'data': {'categories': <Object>[]},
      };
    }
    if (path.startsWith('/api/v1/documents')) {
      return {
        'data': {
          'documents': <Object>[],
          'summary': {
            'totalCount': 0,
            'categoryCounts': <String, int>{},
            'folderCounts': <String, int>{},
          },
        },
      };
    }
    if (path == '/api/v1/portfolios') {
      return {
        'data': {
          'portfolios': [portfolio],
        },
      };
    }
    return {
      'data': {'portfolio': portfolio},
    };
  }

  @override
  Future<Map<String, dynamic>> authenticatedPatchJson(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    if (failPatch) {
      throw const ApiException(
        code: 'UNAVAILABLE',
        message: 'Server is unavailable.',
        statusCode: 503,
      );
    }
    patches.add(body);
    portfolio = {...portfolio, ...body};
    return {
      'data': {'portfolio': portfolio},
    };
  }

  @override
  Future<Map<String, dynamic>> authenticatedPostJson(
    String path, {
    required Map<String, dynamic> body,
  }) async {
    posts.add(body);
    return {
      'data': {
        'portfolio': {...portfolio, ...body, 'id': 'p2'},
      },
    };
  }

  @override
  Future<Uint8List> authenticatedPostBytes(
    String path, {
    required Map<String, dynamic> body,
    Duration? requestTimeout,
  }) async {
    exportBody = body;
    throw const ApiException(code: 'STOP', message: 'Stop here.');
  }
}

class _NoTokens implements SecureTokenStore {
  @override
  Future<void> deleteRefreshToken() async {}
  @override
  Future<String?> readRefreshToken() async => null;
  @override
  Future<void> writeRefreshToken(String refreshToken) async {}
}
