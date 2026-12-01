import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:proport_app/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_document_order.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_models.dart';
import 'package:proport_app/screens/portfolio/portfolio_preview_screen.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/document_models.dart';
import 'package:proport_app/services/document_scope.dart';
import 'package:proport_app/services/document_service.dart';
import 'package:proport_app/services/portfolio_export_service.dart';
import 'package:proport_app/services/secure_token_store.dart';
import 'support/portfolio_export_test_support.dart';
import 'support/portfolio_template_test_support.dart';
import 'package:proport_app/services/portfolio_scope.dart';
import 'package:proport_app/services/portfolio_service.dart';
import 'package:proport_app/services/portfolio_template.dart';

const _info = PortfolioInfo(
  fullName: 'Portfolio Student',
  yearAndSection: 'Fourth Year',
  schedule: 'Monday',
  instructorName: 'Instructor',
  course: 'Portfolio Studies',
  courseCode: 'PS401',
  semesterAndYear: 'First semester 2026-2027',
);

final _documents = [
  for (final pair in [
    ['college-report', 'college-report'],
    ['other-achievements', 'projects'],
    ['accomplishments', 'assessments'],
    ['accomplishments', 'projects'],
    ['accomplishments', 'case-studies'],
    ['accomplishments', 'thesis-capstone'],
    ['certificates', 'trainings'],
    ['certificates', 'other-seminars'],
    ['certificates', 'seminars'],
    ['scholastic-record', 'unofficial-tor-with-reflections'],
    ['curriculum-vitae', 'curriculum-vitae'],
    ['certificates', 'creative-title'],
  ])
    {
      'id': '${pair[0]}-${pair[1]}',
      'categoryKey': pair[0],
      'folderKey': pair[1],
      'title': 'Evidence ${pair[0]} ${pair[1]}',
      'documentDate': '2026-01-01',
      'createdAt': '2026-01-01',
      'updatedAt': '2026-01-01',
      'originalFileName': 'evidence.pdf',
      'mimeType': 'application/pdf',
      'fileKind': 'pdf',
      'extension': 'pdf',
      'sizeBytes': 100,
    },
];

final _categories = [
  {
    'key': 'certificates',
    'name': 'Certificates',
    'folders': [
      for (final key in [
        'creative-title',
        'seminars',
        'other-seminars',
        'trainings',
      ])
        {'key': key, 'name': key},
    ],
  },
  {
    'key': 'accomplishments',
    'name': 'Accomplishments',
    'folders': [
      for (final key in [
        'creative-title',
        'thesis-capstone',
        'case-studies',
        'projects',
        'assessments',
      ])
        {'key': key, 'name': key},
    ],
  },
];

class _Tokens implements SecureTokenStore {
  @override
  Future<String?> readRefreshToken() async => null;
  @override
  Future<void> writeRefreshToken(String value) async {}
  @override
  Future<void> deleteRefreshToken() async {}
}

class _Auth extends AuthService {
  _Auth([this.extraDocuments = const []]) : super(tokenStore: _Tokens());
  final List<Map<String, dynamic>> extraDocuments;
  Map<String, dynamic>? exportBody;

  /// Rejects the export the way the server does for a multi-page PDF in a
  /// Creative Title folder.
  @override
  Future<Uint8List> authenticatedPostBytes(
    String path, {
    required Map<String, dynamic> body,
    Duration? requestTimeout,
  }) async {
    exportBody = body;
    throw const ApiException(
      code: 'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS',
      message: 'A Creative Title must be one page.',
      statusCode: 422,
    );
  }

  @override
  Future<Map<String, dynamic>> authenticatedGetJson(String path) async =>
      path.endsWith('/template')
      ? portfolioTemplateEnvelope()
      : {
          'data': path.endsWith('/categories')
              ? {'categories': _categories}
              : {
                  'documents': [..._documents, ...extraDocuments],
                  'summary': {
                    'totalCount': 12,
                    'categoryCounts': {
                      'curriculum-vitae': 1,
                      'scholastic-record': 1,
                      'certificates': 4,
                      'accomplishments': 4,
                      'other-achievements': 1,
                      'college-report': 1,
                    },
                    'folderCounts': {'certificates/creative-title': 1},
                  },
                },
        };
}

void main() {
  test(
    'display-label changes cannot merge stable sections or turn them into a global Creative Title group',
    () async {
      final json = portfolioTemplateJson();
      for (final section in json['sections'] as List) {
        section['label'] = 'Creative Title';
      }
      final auth = _Auth();
      final documents = DocumentService(authService: auth);
      addTearDown(auth.dispose);
      addTearDown(documents.dispose);
      await documents.load();
      final content = PortfolioExportContent.fromDocuments(
        _info,
        documents,
        PortfolioTemplate.fromJson(json),
      );
      expect(content.sections, hasLength(6));
      expect(content.sections.map((s) => s.documents.length), [
        1,
        1,
        4,
        4,
        1,
        1,
      ]);
      expect(content.includedDocuments, 12);
    },
  );

  group('Creative Title checks name the file to fix', () {
    Future<DocumentService> loaded(_Auth auth) async {
      final service = DocumentService(authService: auth);
      addTearDown(service.dispose);
      addTearDown(auth.dispose);
      await service.load();
      return service;
    }

    test('a typed title and an uploaded one', () async {
      final service = await loaded(_Auth());
      expect(
        () => PortfolioExportContent.fromDocuments(
          _info.copyWith(creativeTitles: {'certificates': 'Growth'}),
          service,
          testPortfolioTemplate(),
        ),
        throwsA(
          isA<PortfolioExportException>().having(
            (e) => e.message,
            'message',
            contains(
              '“Evidence certificates creative-title” in Certificates › Creative Title',
            ),
          ),
        ),
      );
    });

    test('two files in one Creative Title folder', () async {
      final service = await loaded(
        _Auth([
          {
            ..._documents.last,
            'id': 'second-cover',
            'title': 'Activities Compilation',
          },
        ]),
      );
      expect(
        () => PortfolioExportContent.fromDocuments(
          _info,
          service,
          testPortfolioTemplate(),
        ),
        throwsA(
          isA<PortfolioExportException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('has 2 files'),
              contains('“Activities Compilation”'),
            ),
          ),
        ),
      );
    });

    test(
      'a multi-page PDF the server rejects, with the format sent along',
      () async {
        final auth = _Auth();
        final service = await loaded(auth);
        const overrides = PortfolioTemplateOverride(
          includeTableOfContents: false,
        );
        final content = PortfolioExportContent.fromDocuments(
          _info.copyWith(templateOverrides: overrides),
          service,
          testPortfolioTemplate(),
        );
        await expectLater(
          DevicePortfolioExporter(
            authService: auth,
          ).generate(content, ExportFormat.pdf),
          throwsA(
            isA<PortfolioExportException>().having(
              (e) => e.message,
              'message',
              startsWith(
                '“Evidence certificates creative-title” in Certificates › Creative Title has more than one page.',
              ),
            ),
          ),
        );
        expect(auth.exportBody!['templateOverrides'], overrides.toJson());
      },
    );
  });

  test(
    'portfolio presentation respects seeded subgroup order independent of upload order',
    () {
      final ordered = PortfolioDocumentOrder.sorted(
        _documents.map(DocumentRecord.fromJson).toList(),
        _categories.map(DocumentCategory.fromJson).toList(),
        testPortfolioTemplate(),
      );
      expect(ordered.map((d) => d.folderKey), [
        'curriculum-vitae',
        'unofficial-tor-with-reflections',
        'creative-title',
        'seminars',
        'other-seminars',
        'trainings',
        'thesis-capstone',
        'case-studies',
        'projects',
        'assessments',
        'projects',
        'college-report',
      ]);
      final unknown = DocumentRecord.fromJson({
        ..._documents.first,
        'categoryKey': 'unknown',
        'folderKey': 'creative-title',
      });
      expect(
        PortfolioDocumentOrder.sectionFor(unknown, testPortfolioTemplate()),
        'unknown',
      );
    },
  );

  test(
    'metadata outline uses the same stable document/subsection order without changing PDF transport',
    () async {
      final auth = _Auth();
      final service = DocumentService(authService: auth);
      addTearDown(service.dispose);
      addTearDown(auth.dispose);
      await service.load();
      final content = PortfolioExportContent.fromDocuments(
        _info,
        service,
        testPortfolioTemplate(),
      );
      expect(content.sections.first.name, 'Curriculum Vitae');
      expect(content.sections.last.name, 'College Report');
      expect(content.sections.first.documents, hasLength(1));
      expect(
        content.sections
            .firstWhere((s) => s.name == 'Certificates')
            .documents
            .map((d) => d['Folder']),
        ['creative-title', 'seminars', 'other-seminars', 'trainings'],
      );
    },
  );

  testWidgets(
    'preview keeps Creative Title with its category after contents and preceding sections',
    (tester) async {
      final auth = _Auth();
      final service = DocumentService(authService: auth);
      addTearDown(service.dispose);
      addTearDown(auth.dispose);
      await tester.pumpWidget(
        DocumentScope(
          documentService: service,
          child: PortfolioScope(
            portfolioService: PortfolioService(authService: auth),
            child: MaterialApp(
              home: PortfolioPreviewScreen(
                portfolioInfo: _info,
                exporter: MemoryPortfolioExporter(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final ordered = PortfolioDocumentOrder.sorted(
        service.documents,
        service.categories,
        testPortfolioTemplate(),
      );
      double previousY = tester.getTopLeft(find.text('Standard Title')).dy;
      for (final document in ordered) {
        final finder = find.byKey(ValueKey('preview-document-${document.id}'));
        expect(finder, findsOneWidget);
        final y = tester.getTopLeft(finder).dy;
        expect(y, greaterThan(previousY));
        previousY = y;
      }
      final creativeY = tester
          .getTopLeft(
            find.byKey(
              const ValueKey('preview-document-certificates-creative-title'),
            ),
          )
          .dy;
      final indicatorY = tester.getTopLeft(find.text('Sections Included')).dy;
      final cvY = tester
          .getTopLeft(
            find.byKey(
              const ValueKey(
                'preview-document-curriculum-vitae-curriculum-vitae',
              ),
            ),
          )
          .dy;
      expect(cvY, lessThan(creativeY));
      expect(indicatorY, lessThan(cvY));
      expect(find.text('NEW ERA UNIVERSITY'), findsNothing);
      expect(
        find.text("Unofficial TOR - Bachelor's Degree with Reflection"),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
