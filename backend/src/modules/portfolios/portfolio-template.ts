import catalog from '../../config/portfolio-templates.json' with { type: 'json' };
import { CATEGORY_SEEDS } from '../../database/seeds/categories.seed.js';
import { AppError } from '../../common/errors/app-error.js';
import { OFFICIAL_COLLEGE_REPORT, type OfficialSection } from '../college-report/college-report.template.js';

export interface PortfolioSectionRule {
  readonly key: string;
  readonly label: string;
  readonly order: number;
  readonly enabled: boolean;
  readonly required: boolean;
  readonly generateCreativeTitle: boolean;
}
export interface PortfolioTemplate {
  readonly id: string;
  readonly name: string;
  readonly version: number;
  readonly status: 'active' | 'inactive';
  /** Tells the app which built-in defaults it is editing; see DESIGN_VERSION. */
  readonly designVersion: number;
  readonly includeTableOfContents: boolean;
  /** Chapter pages open each section and folder, so every content type sits
   * under its own header. Student-editable; on by default. */
  readonly includeSectionHeaders: boolean;
  readonly sections: readonly PortfolioSectionRule[];
  /** Student-editable presentation, defaulted in code; the catalog stays structural. */
  readonly titlePage: TitlePageFormat;
  readonly typography: TypographyFormat;
  readonly collegeReport: CollegeReportFormat;
}

/** Default order: the course block opens the page, then who made it and for whom. */
export const TITLE_PAGE_FIELD_KEYS = [
  'course', 'courseCode', 'semesterAndYear', 'fullName', 'yearAndSection', 'schedule', 'instructorName',
] as const;
export type TitlePageFieldKey = (typeof TITLE_PAGE_FIELD_KEYS)[number];
export interface TitlePageFieldRule {
  readonly key: TitlePageFieldKey;
  readonly label: string;
  readonly order: number;
  readonly enabled: boolean;
}
export interface TitlePageFormat {
  readonly title: string;
  /** Empty text omits the subtitle line. */
  readonly subtitle: string;
  readonly institution: string;
  readonly showProgram: boolean;
  readonly showSeal: boolean;
  readonly fields: readonly TitlePageFieldRule[];
}
export const FONT_FAMILIES = ['noto-sans', 'arimo', 'tinos'] as const;
export type FontFamily = (typeof FONT_FAMILIES)[number];
export const FONT_SIZES = [11, 12] as const;
export type FontSize = (typeof FONT_SIZES)[number];
/** `default` is 1.5 in both formats. */
export const LINE_SPACINGS = ['default', 'single', 'one-half', 'double'] as const;
export type LineSpacing = (typeof LINE_SPACINGS)[number];
export interface TypographyFormat {
  readonly fontFamily: FontFamily;
  readonly fontSize: FontSize;
  readonly lineSpacing: LineSpacing;
}
export interface CollegeReportSectionFormat { readonly id: string; readonly enabled?: boolean; readonly prompt?: string }
export interface CollegeReportQuestionFormat { readonly key: string; readonly enabled?: boolean; readonly text?: string }
/** Export-only presentation of the official questionnaire. Saved answers and
 * the questionnaire students answer in the app are never changed. */
export interface CollegeReportFormat {
  readonly sections: readonly CollegeReportSectionFormat[];
  readonly questions: readonly CollegeReportQuestionFormat[];
}

const fieldLabels: Readonly<Record<TitlePageFieldKey, string>> = {
  fullName: 'Full Name', yearAndSection: 'Year & Section', schedule: 'Schedule',
  instructorName: "Instructor's Name", course: 'Course', courseCode: 'Course Code',
  semesterAndYear: 'Semester & Academic Year',
};
export const DEFAULT_TITLE_PAGE: TitlePageFormat = Object.freeze({
  title: 'ACADEMIC PORTFOLIO', subtitle: '', institution: 'New Era University',
  showProgram: true, showSeal: true,
  fields: Object.freeze(TITLE_PAGE_FIELD_KEYS.map((key, index) =>
    Object.freeze({ key, label: fieldLabels[key], order: (index + 1) * 10, enabled: true }))),
});
/** The old built-in subtitle. It was a placeholder, not wording the school asked
 * for, so a saved copy of it is treated as no subtitle (lloyd, Dec 2026). */
export const LEGACY_DEFAULT_SUBTITLE = 'Standard Title Page';
export const DEFAULT_TYPOGRAPHY: TypographyFormat = Object.freeze({ fontFamily: 'arimo', fontSize: 12, lineSpacing: 'default' });

/** Raised when the built-in defaults change. The app saves a full copy of the
 * defaults it showed, so a copy without this number may hold the first
 * design's defaults rather than the student's own choices. */
export const DESIGN_VERSION = 2;
const FIRST_DESIGN = {
  institution: 'NEW ERA UNIVERSITY',
  fieldOrder: 'fullName,yearAndSection,schedule,instructorName,course,courseCode,semesterAndYear',
  typography: { fontFamily: 'noto-sans', fontSize: 12, lineSpacing: 'default' },
  scholasticLabel: "Unofficial TOR - Bachelor's Degree with Reflection",
} as const;
export const DEFAULT_COLLEGE_REPORT_FORMAT: CollegeReportFormat = Object.freeze({ sections: Object.freeze([]), questions: Object.freeze([]) });
export type CreativeTitles = Readonly<Record<string, string>>;
const keys = new Set(CATEGORY_SEEDS.map(c => c.key));
function invalid(): never { throw new Error('Invalid portfolio-template configuration. Review the supported template schema.'); }
function object(value: unknown, fields: readonly string[]): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return invalid();
  const record = value as Record<string, unknown>;
  if (Object.keys(record).length !== fields.length || fields.some(k => !Object.hasOwn(record, k))) return invalid();
  return record;
}
function text(value: unknown, max = 120): string {
  if (typeof value !== 'string' || !value.trim() || value.length > max || unsafeText(value)) return invalid();
  return value.trim();
}
function unsafeText(value: string): boolean { return /[<>]/.test(value) || [...value].some(c => c.charCodeAt(0) < 32); }
function bool(value: unknown): boolean { if (typeof value !== 'boolean') return invalid(); return value; }
function integer(value: unknown, min: number): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < min || value > 1_000_000) return invalid();
  return value;
}

/** Trusted operator data, never executable templates. Validate every version,
 * including inactive ones, then return a frozen, sorted snapshot. */
export function resolvePortfolioTemplate(value: unknown): PortfolioTemplate {
  const { templates } = object(value, ['templates']);
  if (!Array.isArray(templates) || !templates.length || templates.length > 100) return invalid();
  const versions = new Set<string>();
  const normalized = templates.map((entry): PortfolioTemplate => {
    const t = object(entry, ['id', 'name', 'version', 'status', 'includeTableOfContents', 'sections']);
    const id = text(t.id, 80), version = integer(t.version, 1);
    if (!/^[a-z0-9][a-z0-9-]*$/.test(id) || versions.has(`${id}:${version}`)) return invalid();
    versions.add(`${id}:${version}`);
    if (t.status !== 'active' && t.status !== 'inactive') return invalid();
    // Every supported key must be explicit: omission is not an accidental disable.
    if (!Array.isArray(t.sections) || t.sections.length !== keys.size) return invalid();
    const usedKeys = new Set<string>(), orders = new Set<number>();
    const sections = t.sections.map((entry): PortfolioSectionRule => {
      const s = object(entry, ['key', 'label', 'order', 'enabled', 'required', 'generateCreativeTitle']);
      const key = text(s.key), order = integer(s.order, 0);
      if (!keys.has(key) || usedKeys.has(key) || orders.has(order)) return invalid();
      usedKeys.add(key); orders.add(order);
      return Object.freeze({ key, label: text(s.label), order, enabled: bool(s.enabled), required: bool(s.required), generateCreativeTitle: bool(s.generateCreativeTitle) });
    }).sort((a, b) => a.order - b.order);
    return Object.freeze({ id, name: text(t.name), version, status: t.status, designVersion: DESIGN_VERSION, includeTableOfContents: bool(t.includeTableOfContents), includeSectionHeaders: true, sections: Object.freeze(sections),
      titlePage: DEFAULT_TITLE_PAGE, typography: DEFAULT_TYPOGRAPHY, collegeReport: DEFAULT_COLLEGE_REPORT_FORMAT });
  });
  const active = normalized.filter(t => t.status === 'active');
  if (active.length !== 1) return invalid();
  return active[0]!;
}

// One institutional scope, resolved once per process. Operators edit the JSON
// catalog and restart; students have read access only. No per-export DB reads.
export const EFFECTIVE_PORTFOLIO_TEMPLATE = resolvePortfolioTemplate(catalog);

export function normalizeCreativeTitles(value: unknown): CreativeTitles {
  const fail = (): never => { throw new AppError(400, 'VALIDATION_ERROR', 'Creative Titles must use supported section keys and plain text of at most 200 characters.'); };
  if (value === undefined) return {};
  if (!value || typeof value !== 'object' || Array.isArray(value)) return fail();
  const entries = Object.entries(value);
  if (entries.some(([key, title]) => !keys.has(key) || typeof title !== 'string' || title.length > 200 || unsafeText(title))) return fail();
  return Object.fromEntries(entries.map(([key, title]) => [key, (title as string).trim()]).filter(([, title]) => title));
}

export const creativeTitlesSchema = {
  type: 'object', additionalProperties: false,
  properties: Object.fromEntries([...keys].map(key => [key, { type: 'string', maxLength: 200 }])),
} as const;

export interface PortfolioSectionOverride {
  readonly key: string;
  readonly label?: string;
  readonly order?: number;
  readonly enabled?: boolean;
  readonly generateCreativeTitle?: boolean;
}

export interface TitlePageFieldOverride {
  readonly key: TitlePageFieldKey;
  readonly label?: string;
  readonly order?: number;
  readonly enabled?: boolean;
}
export interface TitlePageOverride {
  readonly title?: string;
  readonly subtitle?: string;
  readonly institution?: string;
  readonly showProgram?: boolean;
  readonly showSeal?: boolean;
  readonly fields?: readonly TitlePageFieldOverride[];
}
export type TypographyOverride = Partial<TypographyFormat>;
export type CollegeReportOverride = Partial<CollegeReportFormat>;

export interface PortfolioTemplateOverride {
  readonly designVersion?: number;
  readonly includeTableOfContents?: boolean;
  readonly includeSectionHeaders?: boolean;
  readonly sections?: readonly PortfolioSectionOverride[];
  readonly titlePage?: TitlePageOverride;
  readonly typography?: TypographyOverride;
  readonly collegeReport?: CollegeReportOverride;
}

function failTemplateValidation(msg = 'Template overrides must be an object with valid supported properties.'): never {
  throw new AppError(400, 'VALIDATION_ERROR', msg);
}

export function normalizeTemplateOverrides(value: unknown): PortfolioTemplateOverride | null {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'object' || Array.isArray(value)) failTemplateValidation();
  const obj = value as Record<string, unknown>;
  const allowedTopKeys = new Set(['designVersion', 'includeTableOfContents', 'includeSectionHeaders', 'sections', 'titlePage', 'typography', 'collegeReport']);
  if (Object.keys(obj).some(k => !allowedTopKeys.has(k))) failTemplateValidation('Unknown properties in template overrides.');

  const designVersion = obj.designVersion;
  if (designVersion !== undefined && (typeof designVersion !== 'number' || !Number.isInteger(designVersion) || designVersion < 1 || designVersion > DESIGN_VERSION)) {
    failTemplateValidation('designVersion is not supported.');
  }

  let includeTableOfContents: boolean | undefined;
  if ('includeTableOfContents' in obj) {
    if (typeof obj.includeTableOfContents === 'boolean') {
      includeTableOfContents = obj.includeTableOfContents;
    } else if (obj.includeTableOfContents !== undefined) {
      failTemplateValidation('includeTableOfContents must be a boolean.');
    }
  }

  let sections: PortfolioSectionOverride[] | undefined;
  if ('sections' in obj) {
    if (Array.isArray(obj.sections)) {
      const allowedSectionKeys = new Set(['key', 'label', 'order', 'enabled', 'generateCreativeTitle']);
      const seenKeys = new Set<string>();
      const seenOrders = new Set<number>();
      sections = obj.sections.map((entry: unknown): PortfolioSectionOverride => {
        if (!entry || typeof entry !== 'object' || Array.isArray(entry)) failTemplateValidation('Invalid section override.');
        const s = entry as Record<string, unknown>;
        if (Object.keys(s).some(k => !allowedSectionKeys.has(k))) failTemplateValidation('Unknown properties in section override.');
        const key = s.key;
        if (typeof key !== 'string') {
          failTemplateValidation('Each section override must specify a supported section key.');
        }
        if (!keys.has(key) || seenKeys.has(key)) {
          failTemplateValidation('Each section override must specify a unique supported section key.');
        }
        seenKeys.add(key);

        let label: string | undefined;
        if ('label' in s) {
          if (typeof s.label === 'string' && s.label.trim() && s.label.trim().length <= 120 && !unsafeText(s.label)) {
            label = s.label.trim();
          } else if (s.label !== undefined) {
            failTemplateValidation('Section label must be plain text between 1 and 120 characters.');
          }
        }

        let order: number | undefined;
        if ('order' in s) {
          if (typeof s.order === 'number' && Number.isSafeInteger(s.order) && s.order >= 0 && s.order <= 1_000_000) {
            if (seenOrders.has(s.order)) {
              failTemplateValidation('Section orders in overrides must not be duplicates.');
            }
            seenOrders.add(s.order);
            order = s.order;
          } else if (s.order !== undefined) {
            failTemplateValidation('Section order must be a non-negative integer.');
          }
        }

        let enabled: boolean | undefined;
        if ('enabled' in s) {
          if (typeof s.enabled === 'boolean') {
            enabled = s.enabled;
          } else if (s.enabled !== undefined) {
            failTemplateValidation('Section enabled must be a boolean.');
          }
        }

        let generateCreativeTitle: boolean | undefined;
        if ('generateCreativeTitle' in s) {
          if (typeof s.generateCreativeTitle === 'boolean') {
            generateCreativeTitle = s.generateCreativeTitle;
          } else if (s.generateCreativeTitle !== undefined) {
            failTemplateValidation('generateCreativeTitle must be a boolean.');
          }
        }

        const override: PortfolioSectionOverride = Object.freeze({
          key,
          ...(label !== undefined ? { label } : {}),
          ...(order !== undefined ? { order } : {}),
          ...(enabled !== undefined ? { enabled } : {}),
          ...(generateCreativeTitle !== undefined ? { generateCreativeTitle } : {}),
        });
        return override;
      });
    } else if (obj.sections !== undefined) {
      failTemplateValidation('sections must be an array of section overrides.');
    }
  }

  const includeSectionHeaders = optionalBool(obj, 'includeSectionHeaders', 'includeSectionHeaders');
  const titlePage = obj.titlePage === undefined ? undefined : normalizeTitlePageOverride(obj.titlePage);
  const typography = obj.typography === undefined ? undefined : normalizeTypographyOverride(obj.typography);
  const collegeReport = obj.collegeReport === undefined ? undefined : normalizeCollegeReportOverride(obj.collegeReport);

  return Object.freeze({
    ...(designVersion !== undefined ? { designVersion: designVersion as number } : {}),
    ...(includeTableOfContents !== undefined ? { includeTableOfContents } : {}),
    ...(includeSectionHeaders !== undefined ? { includeSectionHeaders } : {}),
    ...(sections !== undefined ? { sections: Object.freeze(sections) } : {}),
    ...(titlePage !== undefined ? { titlePage } : {}),
    ...(typography !== undefined ? { typography } : {}),
    ...(collegeReport !== undefined ? { collegeReport } : {}),
  });
}

function record(value: unknown, allowed: readonly string[], name: string): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) failTemplateValidation(`${name} must be an object.`);
  const obj = value as Record<string, unknown>;
  if (Object.keys(obj).some(k => !allowed.includes(k))) failTemplateValidation(`Unknown properties in ${name}.`);
  return obj;
}
function optionalText(obj: Record<string, unknown>, key: string, name: string, max: number, allowEmpty = false): string | undefined {
  const value = obj[key];
  if (value === undefined) return undefined;
  if (typeof value !== 'string' || (!allowEmpty && !value.trim()) || value.trim().length > max || unsafeText(value)) {
    failTemplateValidation(`${name} must be plain text of at most ${max} characters${allowEmpty ? '' : ' and not blank'}.`);
  }
  return value.trim();
}
function optionalBool(obj: Record<string, unknown>, key: string, name: string): boolean | undefined {
  const value = obj[key];
  if (value === undefined) return undefined;
  if (typeof value !== 'boolean') failTemplateValidation(`${name} must be a boolean.`);
  return value;
}
function defined<R>(value: { [K in keyof R]-?: R[K] | undefined }): R {
  return Object.freeze(Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined))) as R;
}
function list<T>(value: unknown, name: string, max: number, each: (entry: Record<string, unknown>) => T): readonly T[] {
  if (!Array.isArray(value) || value.length > max) failTemplateValidation(`${name} must be a list of at most ${max} entries.`);
  return Object.freeze(value.map((entry: unknown) => each(record(entry, Object.keys(entry ?? {}), name))));
}

function normalizeTitlePageOverride(value: unknown): TitlePageOverride {
  const obj = record(value, ['title', 'subtitle', 'institution', 'showProgram', 'showSeal', 'fields'], 'titlePage');
  let fields: readonly TitlePageFieldOverride[] | undefined;
  if (obj.fields !== undefined) {
    const seenKeys = new Set<string>(), seenOrders = new Set<number>();
    fields = list(obj.fields, 'titlePage.fields', TITLE_PAGE_FIELD_KEYS.length, (field) => {
      record(field, ['key', 'label', 'order', 'enabled'], 'titlePage field');
      const key = field.key as TitlePageFieldKey;
      if (typeof key !== 'string' || !TITLE_PAGE_FIELD_KEYS.includes(key) || seenKeys.has(key)) {
        failTemplateValidation('Each title-page field must use a unique supported key.');
      }
      seenKeys.add(key);
      const order = field.order;
      if (order !== undefined) {
        if (typeof order !== 'number' || !Number.isSafeInteger(order) || order < 0 || order > 1_000_000 || seenOrders.has(order)) {
          failTemplateValidation('Title-page field orders must be unique non-negative integers.');
        }
        seenOrders.add(order);
      }
      return defined<TitlePageFieldOverride>({ key, label: optionalText(field, 'label', 'Title-page field label', 80),
        order: order as number | undefined, enabled: optionalBool(field, 'enabled', 'Title-page field enabled') });
    });
  }
  return defined<TitlePageOverride>({
    title: optionalText(obj, 'title', 'Title-page title', 120),
    subtitle: optionalText(obj, 'subtitle', 'Title-page subtitle', 120, true),
    institution: optionalText(obj, 'institution', 'Title-page institution', 120),
    showProgram: optionalBool(obj, 'showProgram', 'showProgram'),
    showSeal: optionalBool(obj, 'showSeal', 'showSeal'),
    fields,
  });
}

function normalizeTypographyOverride(value: unknown): TypographyOverride {
  const obj = record(value, ['fontFamily', 'fontSize', 'lineSpacing'], 'typography');
  const pick = <T>(key: string, allowed: readonly T[], name: string): T | undefined => {
    if (obj[key] === undefined) return undefined;
    if (!allowed.includes(obj[key] as T)) failTemplateValidation(`${name} must be one of: ${allowed.join(', ')}.`);
    return obj[key] as T;
  };
  return defined<TypographyOverride>({
    fontFamily: pick('fontFamily', FONT_FAMILIES, 'Font'),
    fontSize: pick('fontSize', FONT_SIZES, 'Font size'),
    lineSpacing: pick('lineSpacing', LINE_SPACINGS, 'Line spacing'),
  });
}

const reportSectionIds = new Set(OFFICIAL_COLLEGE_REPORT.sections.map(s => s.id));
const reportQuestionKeys = new Set(OFFICIAL_COLLEGE_REPORT.sections.flatMap(s => s.questions.map(q => q.key)));
function normalizeCollegeReportOverride(value: unknown): CollegeReportOverride {
  const obj = record(value, ['sections', 'questions'], 'collegeReport');
  const unique = (ids: Set<string>, id: unknown, seen: Set<string>, name: string): string => {
    if (typeof id !== 'string' || !ids.has(id) || seen.has(id)) failTemplateValidation(`Each College Report ${name} must be a unique official ${name}.`);
    seen.add(id);
    return id;
  };
  const seenSections = new Set<string>(), seenQuestions = new Set<string>();
  return defined<CollegeReportOverride>({
    sections: obj.sections === undefined ? undefined : list(obj.sections, 'collegeReport.sections', reportSectionIds.size, (entry) => {
      record(entry, ['id', 'enabled', 'prompt'], 'College Report section');
      return defined<CollegeReportSectionFormat>({ id: unique(reportSectionIds, entry.id, seenSections, 'section'),
        enabled: optionalBool(entry, 'enabled', 'College Report section enabled'),
        prompt: optionalText(entry, 'prompt', 'College Report section prompt', 500) });
    }),
    questions: obj.questions === undefined ? undefined : list(obj.questions, 'collegeReport.questions', reportQuestionKeys.size, (entry) => {
      record(entry, ['key', 'enabled', 'text'], 'College Report question');
      return defined<CollegeReportQuestionFormat>({ key: unique(reportQuestionKeys, entry.key, seenQuestions, 'question'),
        enabled: optionalBool(entry, 'enabled', 'College Report question enabled'),
        text: optionalText(entry, 'text', 'College Report question text', 500) });
    }),
  });
}

/** The official questionnaire as the student chose to present it in this export.
 * Hidden questions are omitted; a section with no visible questions is omitted. */
export function formatCollegeReportSections(format: CollegeReportFormat = DEFAULT_COLLEGE_REPORT_FORMAT): readonly OfficialSection[] {
  const sections = new Map(format.sections.map(s => [s.id, s]));
  const questions = new Map(format.questions.map(q => [q.key, q]));
  return OFFICIAL_COLLEGE_REPORT.sections.flatMap((section): OfficialSection[] => {
    const rule = sections.get(section.id);
    if (rule?.enabled === false) return [];
    const visible = section.questions
      .filter(q => questions.get(q.key)?.enabled !== false)
      .map(q => {
        // A prompt-only item (e.g. the 1–7 rating) repeats the prompt as its text.
        const text = questions.get(q.key)?.text ?? (q.text === section.prompt ? rule?.prompt : undefined);
        return text ? { ...q, text } : q;
      });
    if (!visible.length) return [];
    return [{ ...section, ...(rule?.prompt ? { prompt: rule.prompt } : {}), questions: visible }];
  });
}

function mergeTitlePage(base: TitlePageFormat, o?: TitlePageOverride): TitlePageFormat {
  if (!o) return base;
  const fieldOverrides = new Map((o.fields ?? []).map(f => [f.key, f]));
  const fields = base.fields.map((rule): TitlePageFieldRule => {
    const f = fieldOverrides.get(rule.key);
    return f ? Object.freeze({ key: rule.key, label: f.label ?? rule.label, order: f.order ?? rule.order, enabled: f.enabled ?? rule.enabled }) : rule;
  }).sort((a, b) => a.order - b.order);
  return Object.freeze({
    title: o.title ?? base.title,
    subtitle: o.subtitle === LEGACY_DEFAULT_SUBTITLE ? '' : o.subtitle ?? base.subtitle, institution: o.institution ?? base.institution,
    showProgram: o.showProgram ?? base.showProgram, showSeal: o.showSeal ?? base.showSeal, fields: Object.freeze(fields),
  });
}

/** Removes the first design's defaults from an older saved copy, so they do not
 * mask the current ones. Everything the student really changed is kept. */
export function upgradeTemplateOverrides(saved: PortfolioTemplateOverride): PortfolioTemplateOverride {
  if ((saved.designVersion ?? 1) >= DESIGN_VERSION) return saved;
  const { titlePage, typography, sections, ...rest } = saved;
  const upgraded: { -readonly [K in keyof PortfolioTemplateOverride]: PortfolioTemplateOverride[K] } = { ...rest, designVersion: DESIGN_VERSION };
  if (sections) upgraded.sections = sections.map((section) => {
    if (section.key !== 'scholastic-record' || section.label !== FIRST_DESIGN.scholasticLabel) return section;
    const { label: _, ...kept } = section;
    return kept;
  });
  if (titlePage) {
    const { institution, fields, ...kept } = titlePage;
    const untouchedOrder = fields?.every(f => f.order !== undefined) &&
      [...fields].sort((a, b) => a.order! - b.order!).map(f => f.key).join() === FIRST_DESIGN.fieldOrder;
    upgraded.titlePage = {
      ...kept,
      ...(institution === undefined || institution === FIRST_DESIGN.institution ? {} : { institution }),
      ...(fields ? { fields: untouchedOrder ? fields.map(({ order: _, ...field }) => field) : fields } : {}),
    };
  }
  if (typography && !(['fontFamily', 'fontSize', 'lineSpacing'] as const).every(k => typography[k] === FIRST_DESIGN.typography[k])) {
    upgraded.typography = typography;
  }
  return upgraded;
}

export function resolveEffectiveTemplate(
  base: PortfolioTemplate = EFFECTIVE_PORTFOLIO_TEMPLATE,
  saved?: PortfolioTemplateOverride | null,
): PortfolioTemplate {
  if (!saved) return base;
  const overrides = upgradeTemplateOverrides(saved);
  const overrideMap = new Map((overrides.sections ?? []).map(s => [s.key, s]));
  const mergedSections = base.sections.map((rule): PortfolioSectionRule => {
    const o = overrideMap.get(rule.key);
    if (!o) return rule;
    return Object.freeze({
      key: rule.key,
      label: o.label ?? rule.label,
      order: o.order ?? rule.order,
      enabled: o.enabled ?? rule.enabled,
      required: rule.required,
      generateCreativeTitle: o.generateCreativeTitle ?? rule.generateCreativeTitle,
    });
  }).sort((a, b) => a.order - b.order);

  return Object.freeze({
    id: base.id,
    name: base.name,
    version: base.version,
    status: base.status,
    designVersion: base.designVersion,
    includeTableOfContents: overrides.includeTableOfContents ?? base.includeTableOfContents,
    includeSectionHeaders: overrides.includeSectionHeaders ?? base.includeSectionHeaders,
    sections: Object.freeze(mergedSections),
    titlePage: mergeTitlePage(base.titlePage, overrides.titlePage),
    typography: Object.freeze({ ...base.typography, ...overrides.typography }),
    collegeReport: Object.freeze({
      sections: overrides.collegeReport?.sections ?? base.collegeReport.sections,
      questions: overrides.collegeReport?.questions ?? base.collegeReport.questions,
    }),
  });
}

export const templateOverrideSchema = {
  type: 'object',
  additionalProperties: false,
  properties: {
    designVersion: { type: 'integer', minimum: 1, maximum: DESIGN_VERSION },
    includeTableOfContents: { type: 'boolean' },
    includeSectionHeaders: { type: 'boolean' },
    sections: {
      type: 'array',
      items: {
        type: 'object',
        additionalProperties: false,
        required: ['key'],
        properties: {
          key: { type: 'string', enum: [...keys] },
          label: { type: 'string', minLength: 1, maxLength: 120 },
          order: { type: 'integer', minimum: 0 },
          enabled: { type: 'boolean' },
          generateCreativeTitle: { type: 'boolean' },
        },
      },
    },
    titlePage: {
      type: 'object',
      additionalProperties: false,
      properties: {
        title: { type: 'string', minLength: 1, maxLength: 120 },
        subtitle: { type: 'string', maxLength: 120 },
        institution: { type: 'string', minLength: 1, maxLength: 120 },
        showProgram: { type: 'boolean' },
        showSeal: { type: 'boolean' },
        fields: {
          type: 'array',
          maxItems: TITLE_PAGE_FIELD_KEYS.length,
          items: {
            type: 'object',
            additionalProperties: false,
            required: ['key'],
            properties: {
              key: { type: 'string', enum: [...TITLE_PAGE_FIELD_KEYS] },
              label: { type: 'string', minLength: 1, maxLength: 80 },
              order: { type: 'integer', minimum: 0 },
              enabled: { type: 'boolean' },
            },
          },
        },
      },
    },
    typography: {
      type: 'object',
      additionalProperties: false,
      properties: {
        fontFamily: { type: 'string', enum: [...FONT_FAMILIES] },
        fontSize: { type: 'integer', enum: [...FONT_SIZES] },
        lineSpacing: { type: 'string', enum: [...LINE_SPACINGS] },
      },
    },
    collegeReport: {
      type: 'object',
      additionalProperties: false,
      properties: {
        sections: {
          type: 'array',
          maxItems: reportSectionIds.size,
          items: {
            type: 'object', additionalProperties: false, required: ['id'],
            properties: { id: { type: 'string', enum: [...reportSectionIds] }, enabled: { type: 'boolean' }, prompt: { type: 'string', minLength: 1, maxLength: 500 } },
          },
        },
        questions: {
          type: 'array',
          maxItems: reportQuestionKeys.size,
          items: {
            type: 'object', additionalProperties: false, required: ['key'],
            properties: { key: { type: 'string', enum: [...reportQuestionKeys] }, enabled: { type: 'boolean' }, text: { type: 'string', minLength: 1, maxLength: 500 } },
          },
        },
      },
    },
  },
} as const;
