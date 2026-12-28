import 'document_models.dart';

/// Read-only institutional structure returned by the authenticated backend.
/// No independent Flutter section-order defaults and no student mutations.
class PortfolioTemplate {
  const PortfolioTemplate({
    required this.id,
    required this.name,
    required this.version,
    required this.includeTableOfContents,
    required this.sections,
    this.includeSectionHeaders = true,
    this.designVersion,
    this.titlePage = TitlePageFormat.defaults,
    this.typography = TypographyFormat.defaults,
  });

  PortfolioTemplate.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      version = json['version'] as int,
      includeTableOfContents = json['includeTableOfContents'] as bool,
      // Older servers do not send it; chapter pages are on by default.
      includeSectionHeaders = json['includeSectionHeaders'] as bool? ?? true,
      designVersion = json['designVersion'] as int?,
      sections = List.unmodifiable(
        (json['sections'] as List)
            .map(
              (s) =>
                  PortfolioTemplateSection.fromJson(s as Map<String, dynamic>),
            )
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order)),
      ),
      // Older servers do not send these; fall back to the shipped defaults.
      titlePage = json['titlePage'] is Map
          ? TitlePageFormat.fromJson(
              Map<String, dynamic>.from(json['titlePage'] as Map),
            )
          : TitlePageFormat.defaults,
      typography = json['typography'] is Map
          ? TypographyFormat.fromJson(
              Map<String, dynamic>.from(json['typography'] as Map),
            )
          : TypographyFormat.defaults {
    if (json['status'] != 'active' ||
        version < 1 ||
        sections.map((s) => s.key).toSet().length != sections.length ||
        sections.map((s) => s.order).toSet().length != sections.length) {
      throw const FormatException('Invalid portfolio template');
    }
  }
  final String id;
  final String name;
  final int version;
  final bool includeTableOfContents;

  /// Which built-in defaults this is. Saved with the format so the server can
  /// tell the student's own choices from an older copy of the defaults. Older
  /// servers do not send it, and reject it.
  final int? designVersion;

  /// A chapter page opens each section (CV, Certificates, ...) and folder.
  final bool includeSectionHeaders;
  final List<PortfolioTemplateSection> sections;
  final TitlePageFormat titlePage;
  final TypographyFormat typography;
  Iterable<PortfolioTemplateSection> get enabledSections =>
      sections.where((s) => s.enabled);
  PortfolioTemplateSection? section(String key) =>
      sections.where((s) => s.key == key).firstOrNull;
  static String keyFor(DocumentRecord document) =>
      document.categoryKey == 'cv' ? 'curriculum-vitae' : document.categoryKey;
  bool includes(DocumentRecord document) {
    final rule = section(keyFor(document));
    return rule != null &&
        rule.enabled &&
        (document.folderKey != 'creative-title' || rule.generateCreativeTitle);
  }

  PortfolioTemplate withOverrides(PortfolioTemplateOverride? overrides) {
    if (overrides == null) return this;
    final overrideMap = {for (final o in overrides.sections) o.key: o};
    final mergedSections = sections.map((rule) {
      final o = overrideMap[rule.key];
      if (o == null) return rule;
      return PortfolioTemplateSection(
        key: rule.key,
        label: o.label ?? rule.label,
        order: o.order ?? rule.order,
        enabled: o.enabled ?? rule.enabled,
        required: rule.required,
        generateCreativeTitle:
            o.generateCreativeTitle ?? rule.generateCreativeTitle,
      );
    }).toList()..sort((a, b) => a.order.compareTo(b.order));

    return PortfolioTemplate(
      id: id,
      name: name,
      version: version,
      includeTableOfContents:
          overrides.includeTableOfContents ?? includeTableOfContents,
      includeSectionHeaders:
          overrides.includeSectionHeaders ?? includeSectionHeaders,
      designVersion: designVersion,
      sections: List.unmodifiable(mergedSections),
      titlePage: titlePage.withOverride(overrides.titlePage),
      typography: typography.withOverride(overrides.typography),
    );
  }
}

class PortfolioTemplateSection {
  const PortfolioTemplateSection({
    required this.key,
    required this.label,
    required this.order,
    required this.enabled,
    required this.required,
    required this.generateCreativeTitle,
  });

  PortfolioTemplateSection.fromJson(Map<String, dynamic> json)
    : key = json['key'] as String,
      label = json['label'] as String,
      order = json['order'] as int,
      enabled = json['enabled'] as bool,
      required = json['required'] as bool,
      generateCreativeTitle = json['generateCreativeTitle'] as bool;
  final String key;
  final String label;
  final int order;
  final bool enabled;
  final bool required;
  final bool generateCreativeTitle;

  PortfolioTemplateSection copyWith({
    String? label,
    int? order,
    bool? enabled,
    bool? generateCreativeTitle,
  }) => PortfolioTemplateSection(
    key: key,
    label: label ?? this.label,
    order: order ?? this.order,
    enabled: enabled ?? this.enabled,
    required: required,
    generateCreativeTitle: generateCreativeTitle ?? this.generateCreativeTitle,
  );
}

class PortfolioSectionOverride {
  const PortfolioSectionOverride({
    required this.key,
    this.label,
    this.order,
    this.enabled,
    this.generateCreativeTitle,
  });

  final String key;
  final String? label;
  final int? order;
  final bool? enabled;
  final bool? generateCreativeTitle;

  factory PortfolioSectionOverride.fromJson(Map<String, dynamic> json) {
    return PortfolioSectionOverride(
      key: json['key'] as String,
      label: json['label'] as String?,
      order: json['order'] as int?,
      enabled: json['enabled'] as bool?,
      generateCreativeTitle: json['generateCreativeTitle'] as bool?,
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    if (label != null) 'label': label,
    if (order != null) 'order': order,
    if (enabled != null) 'enabled': enabled,
    if (generateCreativeTitle != null)
      'generateCreativeTitle': generateCreativeTitle,
  };
}

class PortfolioTemplateOverride {
  const PortfolioTemplateOverride({
    this.designVersion,
    this.includeTableOfContents,
    this.includeSectionHeaders,
    this.sections = const [],
    this.titlePage,
    this.typography,
    this.collegeReport,
  });

  /// See [PortfolioTemplate.designVersion].
  final int? designVersion;
  final bool? includeTableOfContents;
  final bool? includeSectionHeaders;
  final List<PortfolioSectionOverride> sections;
  final TitlePageFormat? titlePage;
  final TypographyFormat? typography;
  final CollegeReportFormat? collegeReport;

  static Map<String, dynamic>? _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;

  factory PortfolioTemplateOverride.fromJson(Map<String, dynamic> json) {
    final titlePage = _map(json['titlePage']);
    final typography = _map(json['typography']);
    final collegeReport = _map(json['collegeReport']);
    return PortfolioTemplateOverride(
      designVersion: json['designVersion'] as int?,
      includeTableOfContents: json['includeTableOfContents'] as bool?,
      includeSectionHeaders: json['includeSectionHeaders'] as bool?,
      sections: (json['sections'] as List? ?? const [])
          .map(
            (s) => PortfolioSectionOverride.fromJson(
              Map<String, dynamic>.from(s as Map),
            ),
          )
          .toList(),
      // Saved overrides are partial; unset values come from the defaults.
      titlePage: titlePage == null
          ? null
          : TitlePageFormat.defaults.withOverride(
              TitlePageFormat.fromJson(titlePage, TitlePageFormat.defaults),
            ),
      typography: typography == null
          ? null
          : TypographyFormat.fromJson(typography),
      collegeReport: collegeReport == null
          ? null
          : CollegeReportFormat.fromJson(collegeReport),
    );
  }

  Map<String, dynamic> toJson() => {
    if (designVersion != null) 'designVersion': designVersion,
    if (includeTableOfContents != null)
      'includeTableOfContents': includeTableOfContents,
    if (includeSectionHeaders != null)
      'includeSectionHeaders': includeSectionHeaders,
    if (sections.isNotEmpty)
      'sections': sections.map((s) => s.toJson()).toList(),
    if (titlePage != null) 'titlePage': titlePage!.toJson(),
    if (typography != null) 'typography': typography!.toJson(),
    if (collegeReport != null && !collegeReport!.isEmpty)
      'collegeReport': collegeReport!.toJson(),
  };

  bool get isEmpty =>
      includeTableOfContents == null &&
      includeSectionHeaders == null &&
      sections.isEmpty &&
      titlePage == null &&
      typography == null &&
      (collegeReport?.isEmpty ?? true);
}

/// One title-page detail. [key] is fixed; label, order and visibility are the
/// student's choice.
class TitlePageField {
  const TitlePageField({
    required this.key,
    required this.label,
    required this.order,
    required this.enabled,
  });

  factory TitlePageField.fromJson(
    Map<String, dynamic> json, [
    TitlePageField? fallback,
  ]) => TitlePageField(
    key: json['key'] as String,
    label: json['label'] as String? ?? fallback?.label ?? json['key'] as String,
    order: json['order'] as int? ?? fallback?.order ?? 0,
    enabled: json['enabled'] as bool? ?? fallback?.enabled ?? true,
  );

  final String key;
  final String label;
  final int order;
  final bool enabled;

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'order': order,
    'enabled': enabled,
  };
}

class TitlePageFormat {
  const TitlePageFormat({
    required this.title,
    required this.subtitle,
    required this.institution,
    required this.showProgram,
    required this.showSeal,
    required this.fields,
  });

  static const fieldKeys = [
    'course',
    'courseCode',
    'semesterAndYear',
    'fullName',
    'yearAndSection',
    'schedule',
    'instructorName',
  ];

  static const defaults = TitlePageFormat(
    title: 'ACADEMIC PORTFOLIO',
    subtitle: '',
    institution: 'New Era University',
    showProgram: true,
    showSeal: true,
    fields: [
      TitlePageField(key: 'course', label: 'Course', order: 10, enabled: true),
      TitlePageField(
        key: 'courseCode',
        label: 'Course Code',
        order: 20,
        enabled: true,
      ),
      TitlePageField(
        key: 'semesterAndYear',
        label: 'Semester & Academic Year',
        order: 30,
        enabled: true,
      ),
      TitlePageField(
        key: 'fullName',
        label: 'Full Name',
        order: 40,
        enabled: true,
      ),
      TitlePageField(
        key: 'yearAndSection',
        label: 'Year & Section',
        order: 50,
        enabled: true,
      ),
      TitlePageField(
        key: 'schedule',
        label: 'Schedule',
        order: 60,
        enabled: true,
      ),
      TitlePageField(
        key: 'instructorName',
        label: "Instructor's Name",
        order: 70,
        enabled: true,
      ),
    ],
  );

  factory TitlePageFormat.fromJson(
    Map<String, dynamic> json, [
    TitlePageFormat fallback = defaults,
  ]) {
    final byKey = {for (final f in fallback.fields) f.key: f};
    final fields = (json['fields'] as List? ?? const [])
        .map((f) => Map<String, dynamic>.from(f as Map))
        .where((f) => byKey.containsKey(f['key']))
        .map((f) => TitlePageField.fromJson(f, byKey[f['key']]))
        .toList();
    return TitlePageFormat(
      title: json['title'] as String? ?? fallback.title,
      subtitle: _subtitle(json['subtitle'] as String? ?? fallback.subtitle),
      institution: json['institution'] as String? ?? fallback.institution,
      showProgram: json['showProgram'] as bool? ?? fallback.showProgram,
      showSeal: json['showSeal'] as bool? ?? fallback.showSeal,
      fields: fields,
    );
  }

  /// The old built-in subtitle was a placeholder, so a saved copy of it means
  /// no subtitle (same rule as the backend).
  static const legacyDefaultSubtitle = 'Standard Title Page';
  static String _subtitle(String value) =>
      value == legacyDefaultSubtitle ? '' : value;

  /// Fields named in [override] replace the matching default field.
  TitlePageFormat withOverride(TitlePageFormat? override) {
    if (override == null) return this;
    final byKey = {for (final f in override.fields) f.key: f};
    return TitlePageFormat(
      title: override.title,
      subtitle: override.subtitle,
      institution: override.institution,
      showProgram: override.showProgram,
      showSeal: override.showSeal,
      fields: List.unmodifiable(
        fields.map((f) => byKey[f.key] ?? f).toList()
          ..sort((a, b) => a.order.compareTo(b.order)),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'subtitle': subtitle,
    'institution': institution,
    'showProgram': showProgram,
    'showSeal': showSeal,
    'fields': fields.map((f) => f.toJson()).toList(),
  };

  final String title;
  final String subtitle;
  final String institution;
  final bool showProgram;
  final bool showSeal;
  final List<TitlePageField> fields;
}

class TypographyFormat {
  const TypographyFormat({
    required this.fontFamily,
    required this.fontSize,
    required this.lineSpacing,
  });

  static const defaults = TypographyFormat(
    fontFamily: 'arimo',
    fontSize: 12,
    lineSpacing: 'default',
  );

  /// Backend key → name shown to students.
  static const fontFamilies = {
    'arimo': 'Arimo (looks like Arial, default)',
    'tinos': 'Tinos (looks like Times New Roman)',
    'noto-sans': 'Noto Sans',
  };
  static const fontSizes = [11, 12];
  static const lineSpacings = {
    'default': 'Default (1.5 lines)',
    'single': 'Single',
    'one-half': '1.5 lines',
    'double': 'Double',
  };

  factory TypographyFormat.fromJson(Map<String, dynamic> json) {
    final family = json['fontFamily'];
    final size = json['fontSize'];
    final spacing = json['lineSpacing'];
    return TypographyFormat(
      fontFamily: fontFamilies.containsKey(family)
          ? family as String
          : defaults.fontFamily,
      fontSize: fontSizes.contains(size) ? size as int : defaults.fontSize,
      lineSpacing: lineSpacings.containsKey(spacing)
          ? spacing as String
          : defaults.lineSpacing,
    );
  }

  TypographyFormat withOverride(TypographyFormat? override) => override ?? this;

  Map<String, dynamic> toJson() => {
    'fontFamily': fontFamily,
    'fontSize': fontSize,
    'lineSpacing': lineSpacing,
  };

  final String fontFamily;
  final int fontSize;
  final String lineSpacing;
}

/// Export-only changes to the College Report. The questionnaire students
/// answer, and their saved answers, are never changed.
class CollegeReportFormat {
  const CollegeReportFormat({
    this.hiddenSections = const {},
    this.sectionPrompts = const {},
    this.hiddenQuestions = const {},
    this.questionTexts = const {},
  });

  factory CollegeReportFormat.fromJson(Map<String, dynamic> json) {
    final hiddenSections = <String>{}, hiddenQuestions = <String>{};
    final prompts = <String, String>{}, texts = <String, String>{};
    for (final raw in json['sections'] as List? ?? const []) {
      final s = Map<String, dynamic>.from(raw as Map);
      final id = s['id'] as String;
      if (s['enabled'] == false) hiddenSections.add(id);
      if (s['prompt'] is String) prompts[id] = s['prompt'] as String;
    }
    for (final raw in json['questions'] as List? ?? const []) {
      final q = Map<String, dynamic>.from(raw as Map);
      final key = q['key'] as String;
      if (q['enabled'] == false) hiddenQuestions.add(key);
      if (q['text'] is String) texts[key] = q['text'] as String;
    }
    return CollegeReportFormat(
      hiddenSections: hiddenSections,
      sectionPrompts: prompts,
      hiddenQuestions: hiddenQuestions,
      questionTexts: texts,
    );
  }

  final Set<String> hiddenSections;
  final Map<String, String> sectionPrompts;
  final Set<String> hiddenQuestions;
  final Map<String, String> questionTexts;

  bool get isEmpty =>
      hiddenSections.isEmpty &&
      sectionPrompts.isEmpty &&
      hiddenQuestions.isEmpty &&
      questionTexts.isEmpty;

  Map<String, dynamic> toJson() {
    final sectionIds = {...hiddenSections, ...sectionPrompts.keys}.toList()
      ..sort();
    final questionKeys = {...hiddenQuestions, ...questionTexts.keys}.toList()
      ..sort();
    return {
      'sections': [
        for (final id in sectionIds)
          {
            'id': id,
            if (hiddenSections.contains(id)) 'enabled': false,
            if (sectionPrompts[id] != null) 'prompt': sectionPrompts[id],
          },
      ],
      'questions': [
        for (final key in questionKeys)
          {
            'key': key,
            if (hiddenQuestions.contains(key)) 'enabled': false,
            if (questionTexts[key] != null) 'text': questionTexts[key],
          },
      ],
    };
  }
}
