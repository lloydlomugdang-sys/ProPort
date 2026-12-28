import { AppError } from '../../common/errors/app-error.js';
import { CONTENT_WIDTH, textLinesPerPage, wrapPortfolioText, type PortfolioFonts, type TextLine } from './portfolio-layout.js';
import { paragraph, xml } from './docx-package.js';

/** One course and the assessments the student took in it, in the student's order. */
export interface AssessmentCourse {
  readonly name: string;
  readonly assessments: readonly string[];
}
export interface AssessmentYear {
  /** 1 to 4, matching the profile's year levels. */
  readonly yearLevel: number;
  readonly courses: readonly AssessmentCourse[];
}
/** The typed list of assessments per year level and course. It is separate from
 * the files in the Assessments folder: an entry does not need a file. */
export type AssessmentList = readonly AssessmentYear[];

const YEAR_NAMES = ['First', 'Second', 'Third', 'Fourth'] as const;
export const ASSESSMENT_LIST_TITLE = 'List of Assessments';
const MAX_COURSES = 40;
const MAX_ASSESSMENTS = 60;
const MAX_TEXT = 200;

export const assessmentYearHeading = (yearLevel: number): string => `${YEAR_NAMES[yearLevel - 1]} Year Assessment`;

const text = { type: 'string', minLength: 1, maxLength: MAX_TEXT } as const;
export const assessmentListSchema = {
  type: 'array', maxItems: YEAR_NAMES.length,
  items: {
    type: 'object', additionalProperties: false, required: ['yearLevel', 'courses'],
    properties: {
      yearLevel: { type: 'integer', minimum: 1, maximum: YEAR_NAMES.length },
      courses: {
        type: 'array', minItems: 1, maxItems: MAX_COURSES,
        items: {
          type: 'object', additionalProperties: false, required: ['name', 'assessments'],
          properties: { name: text, assessments: { type: 'array', minItems: 1, maxItems: MAX_ASSESSMENTS, items: text } },
        },
      },
    },
  },
} as const;

function fail(message: string): never { throw new AppError(400, 'VALIDATION_ERROR', message); }
function plainText(value: unknown, name: string): string {
  if (typeof value !== 'string' || !value.trim() || value.trim().length > MAX_TEXT ||
      /[<>]/.test(value) || [...value].some(c => c.charCodeAt(0) < 32)) {
    return fail(`${name} must be plain text between 1 and ${MAX_TEXT} characters.`);
  }
  return value.trim();
}
function entries(value: unknown, keys: readonly string[]): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value) || Object.keys(value).some(k => !keys.includes(k))) {
    return fail('The assessment list has an unsupported entry.');
  }
  return value as Record<string, unknown>;
}

/** Trims, checks and sorts by year level. An empty list clears the saved one. */
export function normalizeAssessmentList(value: unknown): AssessmentList {
  if (!Array.isArray(value) || value.length > YEAR_NAMES.length) return fail('The assessment list must have at most one entry per year level.');
  const seen = new Set<number>();
  return value.map((item: unknown): AssessmentYear => {
    const { yearLevel, courses } = entries(item, ['yearLevel', 'courses']);
    if (typeof yearLevel !== 'number' || !Number.isInteger(yearLevel) || yearLevel < 1 || yearLevel > YEAR_NAMES.length || seen.has(yearLevel)) {
      return fail('Each year level in the assessment list must be from 1 to 4 and listed once.');
    }
    seen.add(yearLevel);
    if (!Array.isArray(courses) || !courses.length || courses.length > MAX_COURSES) {
      return fail(`Each year level in the assessment list needs 1 to ${MAX_COURSES} courses.`);
    }
    return {
      yearLevel,
      courses: courses.map((course: unknown): AssessmentCourse => {
        const { name, assessments } = entries(course, ['name', 'assessments']);
        if (!Array.isArray(assessments) || !assessments.length || assessments.length > MAX_ASSESSMENTS) {
          return fail(`Each course in the assessment list needs 1 to ${MAX_ASSESSMENTS} assessments.`);
        }
        return { name: plainText(name, 'Course name'), assessments: assessments.map(a => plainText(a, 'Assessment')) };
      }),
    };
  }).sort((a, b) => a.yearLevel - b.yearLevel);
}

/** PDF pages in the school's sample layout: year heading, "-" courses and "•"
 * assessments. A heading or course never sits alone at the bottom of a page. */
export function assessmentListPages(list: AssessmentList, fonts: PortfolioFonts): TextLine[][] {
  const content: { line: TextLine; keepWithNext: boolean }[] = [];
  const heading = (value: string) => {
    for (const row of wrapPortfolioText(value, fonts.bold, CONTENT_WIDTH, fonts.size)) {
      content.push({ line: { text: row, bold: true, indent: 0 }, keepWithNext: true });
    }
  };
  const bullet = (marker: string, value: string, indent: number, keepWithNext: boolean) => {
    const hang = 18;
    const rows = wrapPortfolioText(value, fonts.regular, CONTENT_WIDTH - indent - hang, fonts.size);
    rows.forEach((row, index) => content.push({
      line: { text: row, bold: false, indent: indent + hang, ...(index === 0 ? { marker, markerIndent: indent } : {}) },
      keepWithNext: keepWithNext || index < rows.length - 1,
    }));
  };
  heading(ASSESSMENT_LIST_TITLE);
  for (const year of list) {
    content.push({ line: { text: '', bold: false, indent: 0 }, keepWithNext: true });
    heading(assessmentYearHeading(year.yearLevel));
    for (const course of year.courses) {
      bullet('-', course.name, 18, true);
      for (const assessment of course.assessments) bullet('•', assessment, 54, false);
    }
  }
  const perPage = textLinesPerPage(fonts.lineHeight);
  const pages: TextLine[][] = [];
  for (let start = 0; start < content.length;) {
    if (!content[start]!.line.text) { start++; continue; } // no blank line at the top of a page
    let end = Math.min(start + perPage, content.length);
    if (end < content.length) {
      while (end > start && content[end - 1]!.keepWithNext) end--;
      if (end === start) end = start + perPage;
    }
    pages.push(content.slice(start, end).map(entry => entry.line));
    start = end;
  }
  return pages;
}

/** The same layout as editable Word paragraphs. */
export function assessmentListDocx(list: AssessmentList): string {
  const item = (marker: string, value: string, left: number, keepNext: boolean) =>
    `<w:p><w:pPr><w:pStyle w:val="Normal"/>${keepNext ? '<w:keepNext/>' : ''}<w:spacing w:after="40"/><w:ind w:left="${left}" w:hanging="360"/></w:pPr>` +
    `<w:r><w:t>${marker}</w:t><w:tab/><w:t xml:space="preserve">${xml(value)}</w:t></w:r></w:p>`;
  return [
    paragraph(ASSESSMENT_LIST_TITLE, 'Heading1'),
    ...list.flatMap(year => [
      paragraph(assessmentYearHeading(year.yearLevel), 'Heading2'),
      ...year.courses.flatMap(course => [
        item('-', course.name, 720, true),
        ...course.assessments.map(assessment => item('•', assessment, 1440, false)),
      ]),
    ]),
  ].join('');
}
