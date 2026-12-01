import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proport_app/services/auth_service.dart';
import 'package:proport_app/services/api_client.dart';
import 'package:proport_app/services/portfolio_service.dart';
import 'package:proport_app/services/portfolio_scope.dart';
import 'package:proport_app/services/portfolio_template.dart';
import 'package:proport_app/services/document_models.dart';
import 'package:proport_app/services/document_service.dart';
import 'package:proport_app/services/document_scope.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_models.dart';
import 'package:proport_app/screens/portfolio/models/portfolio_document_order.dart';
import 'package:proport_app/screens/portfolio/portfolio_summary_screen.dart';
import 'package:proport_app/screens/portfolio/portfolio_export_screen.dart';
import 'package:proport_app/screens/portfolio/customize_portfolio_format_screen.dart';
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
  Map<String, dynamic> configuration = portfolioTemplateJson();
  Map<String, dynamic> record = _record();
  int reads = 0;
  bool fail = false;
  Map<String, dynamic>? patch;
  @override
  Future<Map<String, dynamic>> authenticatedGetJson(String path) async {
    if (path.endsWith('/template')) {
      reads++;
      if (fail) {
        throw const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Please retry.',
        );
      }
      return {
        'data': {'template': configuration},
      };
    }
    if (path.endsWith('/categories')) {
      return {
        'data': {'categories': <Object>[]},
      };
    }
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'effective configuration is fetched once, shared, force refreshed; failures never use an invented fallback',
    () async {
      final auth = _Auth();
      addTearDown(auth.dispose);
      final own = PortfolioService(authService: auth);
      addTearDown(own.dispose);
      final result = await Future.wait([
        own.loadTemplate(),
        own.loadTemplate(),
      ]);
      expect(result[0], same(result[1]));
      expect(auth.reads, 1);
      await own.loadTemplate();
      expect(auth.reads, 1);
      auth.configuration = {...auth.configuration, 'version': 2};
      expect((await own.loadTemplate(force: true)).version, 2);
      auth.fail = true;
      await expectLater(
        own.loadTemplate(force: true),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test(
    'preview order, disabled sections, title rules and display labels all come from server configuration',
    () {
      final json = portfolioTemplateJson();
      final sections = json['sections'] as List;
      final cert =
          sections.firstWhere((s) => s['key'] == 'certificates')
              as Map<String, dynamic>;
      cert.addAll({
        'order': 0,
        'label': 'Approved Awards',
        'generateCreativeTitle': false,
        'required': true,
      });
      (sections.firstWhere((s) => s['key'] == 'scholastic-record')
              as Map)['enabled'] =
          false;
      final template = PortfolioTemplate.fromJson(json);
      DocumentRecord doc(String key, String folder) => DocumentRecord.fromJson({
        'id': '$key-$folder',
        'categoryKey': key,
        'folderKey': folder,
        'title': 'Evidence',
        'documentDate': '2026-01-01',
        'originalFileName': 'file.pdf',
        'mimeType': 'application/pdf',
        'fileKind': 'pdf',
        'extension': 'pdf',
        'sizeBytes': 1,
        'createdAt': '2026-01-01',
        'updatedAt': '2026-01-01',
      });
      final order = PortfolioDocumentOrder.sorted(
        [
          doc('curriculum-vitae', 'curriculum-vitae'),
          doc('certificates', 'creative-title'),
          doc('scholastic-record', 'unofficial-tor-with-reflections'),
          doc('certificates', 'trainings'),
        ],
        [],
        template,
      );
      expect(order.map((d) => d.categoryKey), [
        'certificates',
        'curriculum-vitae',
      ]);
      expect(
        PortfolioDocumentOrder.sectionFor(order.first, template),
        'Approved Awards',
      );
      expect(template.section('certificates')!.required, isTrue);
      final summary = PortfolioSummary.fromDocumentSummary(
        const DocumentSummary(
          totalCount: 4,
          categoryCounts: {
            'certificates': 2,
            'curriculum-vitae': 1,
            'scholastic-record': 1,
          },
          folderCounts: {'certificates/creative-title': 1},
        ),
        template,
      );
      expect(summary.totalItems, 2);
      expect(summary.sections[1].name, 'Approved Awards');
    },
  );

  test(
    'legacy title pages remain valid and saved section text survives serialization and clear',
    () async {
      final legacy = PortfolioInfo.fromJson(_record());
      expect(legacy.creativeTitles, isEmpty);
      final manual = legacy.copyWith(
        creativeTitles: {'certificates': 'My milestones'},
      );
      expect(
        PortfolioInfo.fromJson(manual.toMap()).creativeTitles,
        manual.creativeTitles,
      );
      expect(manual.validationErrors, isEmpty);
      final auth = _Auth();
      final service = PortfolioService(authService: auth);
      addTearDown(auth.dispose);
      addTearDown(service.dispose);
      expect(
        (await service.saveCreativeTitles(
          'saved',
          manual.creativeTitles,
        )).info.creativeTitles,
        manual.creativeTitles,
      );
      expect(auth.patch!.keys, ['creativeTitles']);
      expect(
        (await service.saveCreativeTitles('saved', {})).info.creativeTitles,
        isEmpty,
      );
    },
  );

  testWidgets(
    'student saves optional section title without upload; Next uses saved text at 320px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _Auth();
      final service = PortfolioService(authService: auth),
          documents = DocumentService(authService: auth);
      addTearDown(auth.dispose);
      addTearDown(service.dispose);
      addTearDown(documents.dispose);
      await tester.pumpWidget(
        PortfolioScope(
          portfolioService: service,
          child: DocumentScope(
            documentService: documents,
            child: MaterialApp(
              home: PortfolioSummaryScreen(
                portfolio: PortfolioRecord.fromJson(auth.record),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Edit Section Creative Titles'));
      await tester.tap(find.text('Edit Section Creative Titles'));
      await tester.pumpAndSettle();
      final title = find.byKey(const ValueKey('creative-title-certificates'));
      await tester.ensureVisible(title);
      await tester.enterText(title, 'My milestones');
      await tester.ensureVisible(find.text('Save Creative Titles'));
      await tester.tap(find.text('Save Creative Titles'));
      await tester.pumpAndSettle();
      expect(
        (auth.patch!['creativeTitles'] as Map)['certificates'],
        'My milestones',
      );
      await tester.ensureVisible(find.text('Next'));
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PortfolioExportScreen>(find.byType(PortfolioExportScreen))
            .portfolioInfo
            .creativeTitles['certificates'],
        'My milestones',
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'PortfolioTemplate.withOverrides applies reordering, renaming, disabling, and TOC',
    () {
      final base = PortfolioTemplate.fromJson(portfolioTemplateJson());
      expect(base.includeTableOfContents, isTrue);

      final overrides = PortfolioTemplateOverride(
        includeTableOfContents: false,
        sections: const [
          PortfolioSectionOverride(
            key: 'certificates',
            order: 0,
            label: 'Honors & Certificates',
            enabled: true,
            generateCreativeTitle: false,
          ),
          PortfolioSectionOverride(
            key: 'curriculum-vitae',
            order: 1,
            enabled: false,
          ),
        ],
      );

      final effective = base.withOverrides(overrides);
      expect(effective.includeTableOfContents, isFalse);
      expect(effective.sections.first.key, 'certificates');
      expect(effective.sections.first.label, 'Honors & Certificates');
      expect(effective.sections.first.generateCreativeTitle, isFalse);
      expect(effective.sections[1].key, 'curriculum-vitae');
      expect(effective.sections[1].enabled, isFalse);
      expect(
        effective.enabledSections.map((s) => s.key),
        isNot(contains('curriculum-vitae')),
      );

      // JSON roundtrip
      final json = overrides.toJson();
      final roundtrip = PortfolioTemplateOverride.fromJson(json);
      expect(roundtrip.includeTableOfContents, isFalse);
      expect(roundtrip.sections.length, 2);
      expect(roundtrip.sections.first.label, 'Honors & Certificates');
      expect(roundtrip.sections.first.generateCreativeTitle, isFalse);
    },
  );

  test('section header pages default on and can be turned off', () {
    final base = PortfolioTemplate.fromJson(portfolioTemplateJson());
    expect(base.includeSectionHeaders, isTrue);
    const off = PortfolioTemplateOverride(includeSectionHeaders: false);
    expect(base.withOverrides(off).includeSectionHeaders, isFalse);
    expect(off.isEmpty, isFalse);
    final roundtrip = PortfolioTemplateOverride.fromJson(off.toJson());
    expect(roundtrip.includeSectionHeaders, isFalse);
  });

  test('a saved "Standard Title Page" subtitle is treated as no subtitle', () {
    expect(TitlePageFormat.defaults.subtitle, '');
    final saved = PortfolioTemplateOverride.fromJson({
      'titlePage': {'subtitle': 'Standard Title Page'},
    });
    expect(saved.titlePage!.subtitle, '');
    final custom = PortfolioTemplateOverride.fromJson({
      'titlePage': {'subtitle': 'BS Information Technology'},
    });
    expect(custom.titlePage!.subtitle, 'BS Information Technology');
  });

  test('PortfolioInfo roundtrip and copyWith preserves templateOverrides', () {
    final overrides = PortfolioTemplateOverride(
      includeTableOfContents: false,
      sections: const [
        PortfolioSectionOverride(
          key: 'certificates',
          order: 0,
          label: 'Custom Certs',
        ),
      ],
    );
    final info = PortfolioInfo(
      fullName: 'Student Name',
      yearAndSection: '4A',
      schedule: 'Monday 9:00 AM - 10:00 AM',
      instructorName: 'Instructor Name',
      templateOverrides: overrides,
    );
    final map = info.toMap();
    expect(map['templateOverrides'], isNotNull);
    final roundtrip = PortfolioInfo.fromJson(map);
    expect(roundtrip.templateOverrides?.sections.first.label, 'Custom Certs');

    final cleared = roundtrip.copyWith(clearTemplateOverrides: true);
    expect(cleared.templateOverrides, isNull);
  });

  testWidgets(
    'CustomizePortfolioFormatScreen allows reordering, renaming, toggling, and saving at 320px',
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

      // Banner is displayed
      expect(
        find.textContaining('Customize section order, labels, and titles'),
        findsOneWidget,
      );

      // Toggle TOC
      final tocSwitch = find.byKey(const Key('toc-toggle'));
      expect(tocSwitch, findsOneWidget);
      await tester.tap(tocSwitch);
      await tester.pumpAndSettle();

      // Turn off section header pages
      final headersSwitch = find.byKey(const Key('section-headers-toggle'));
      expect(headersSwitch, findsOneWidget);
      await tester.ensureVisible(headersSwitch);
      await tester.tap(headersSwitch);
      await tester.pumpAndSettle();

      // Move first section down
      final moveDownCv = find.byKey(
        const Key('move-down-section-curriculum-vitae'),
      );
      expect(moveDownCv, findsOneWidget);
      await tester.tap(moveDownCv);
      await tester.pumpAndSettle();

      // Rename section label
      final certificatesRow = find.byKey(const Key('section-row-certificates'));
      await tester.ensureVisible(certificatesRow);
      await tester.tap(
        find.descendant(of: certificatesRow, matching: find.byType(Text)).first,
      );
      await tester.pumpAndSettle();
      final labelInput = find.byKey(
        const Key('label-input-section-certificates'),
      );
      await tester.ensureVisible(labelInput);
      await tester.enterText(labelInput, 'Official Certs');
      await tester.pumpAndSettle();

      // Save customization
      final saveBtn = find.byKey(const Key('save-customization-btn'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(auth.patch, isNotNull);
      final savedOverrides =
          auth.patch!['templateOverrides'] as Map<String, dynamic>;
      expect(savedOverrides['includeTableOfContents'], isFalse);
      expect(savedOverrides['includeSectionHeaders'], isFalse);
      final sections = savedOverrides['sections'] as List;
      expect(sections, isNotEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CustomizePortfolioFormatScreen reset to default template shows confirmation and unsets overrides',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _Auth();
      auth.record = {
        ...auth.record,
        'templateOverrides': {
          'includeTableOfContents': false,
          'sections': [
            {'key': 'certificates', 'order': 0, 'label': 'Custom Certs'},
          ],
        },
      };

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

      // Tap Reset button
      final resetBtn = find.byKey(const Key('reset-customization-btn'));
      await tester.ensureVisible(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();

      // Confirmation dialog is displayed
      expect(find.byKey(const Key('confirm-reset-dialog')), findsOneWidget);
      expect(
        find.textContaining(
          'Your uploaded documents and responses will NOT be deleted',
        ),
        findsOneWidget,
      );

      // Cancel button dismisses without calling API
      await tester.tap(find.byKey(const Key('confirm-reset-cancel-btn')));
      await tester.pumpAndSettle();
      expect(auth.patch, isNull);

      // Tap Reset again and confirm
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-reset-btn')));
      await tester.pumpAndSettle();

      // API was called with templateOverrides: null
      expect(auth.patch, isNotNull);
      expect(auth.patch!['templateOverrides'], isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PortfolioSummaryScreen provides Customize Portfolio Format button and applies effective template',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _Auth();
      final service = PortfolioService(authService: auth);
      final documents = DocumentService(authService: auth);
      addTearDown(auth.dispose);
      addTearDown(service.dispose);
      addTearDown(documents.dispose);

      await tester.pumpWidget(
        PortfolioScope(
          portfolioService: service,
          child: DocumentScope(
            documentService: documents,
            child: MaterialApp(
              home: PortfolioSummaryScreen(
                portfolio: PortfolioRecord.fromJson(auth.record),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Customize Portfolio Format button is visible
      final customizeBtn = find.byKey(
        const Key('customize-portfolio-format-button'),
      );
      await tester.ensureVisible(customizeBtn);
      expect(customizeBtn, findsOneWidget);

      await tester.tap(customizeBtn);
      await tester.pumpAndSettle();

      // Should be on CustomizePortfolioFormatScreen
      expect(find.byType(CustomizePortfolioFormatScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
