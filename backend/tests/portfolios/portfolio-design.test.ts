import { PDFDocument } from 'pdf-lib';
import { describe, expect, it } from 'vitest';
import {
  DESIGN_VERSION, EFFECTIVE_PORTFOLIO_TEMPLATE, normalizeTemplateOverrides, resolveEffectiveTemplate, upgradeTemplateOverrides,
  type PortfolioTemplateOverride,
} from '../../src/modules/portfolios/portfolio-template.js';
import { planStandardTitlePages, titlePageRows } from '../../src/modules/portfolios/portfolio-title-page.js';
import { COVER_TEXT_WIDTH, fitChapterHeading, loadDisplayFonts } from '../../src/modules/portfolios/portfolio-chapter-page.js';
import { chapterCoverJpeg, displayFontBytes, portfolioFontBytes } from '../../src/modules/portfolios/portfolio-font-assets.js';
import { loadPortfolioFonts } from '../../src/modules/portfolios/portfolio-layout.js';
import { PORTFOLIO_TEST_INFO as info } from '../helpers/portfolio-fixtures.js';

/** What the app saved before this design, when the student changed nothing. */
const savedFirstDesign = (): PortfolioTemplateOverride => ({
  includeTableOfContents: true, includeSectionHeaders: true,
  sections: [
    { key: 'curriculum-vitae', label: 'Curriculum Vitae', order: 0, enabled: true },
    { key: 'scholastic-record', label: "Unofficial TOR - Bachelor's Degree with Reflection", order: 1, enabled: true },
  ],
  titlePage: {
    title: 'ACADEMIC PORTFOLIO', subtitle: '', institution: 'NEW ERA UNIVERSITY', showProgram: true, showSeal: true,
    fields: ([
      ['fullName', 'Full Name'], ['yearAndSection', 'Year & Section'], ['schedule', 'Schedule'], ['instructorName', "Instructor's Name"],
      ['course', 'Course'], ['courseCode', 'Course Code'], ['semesterAndYear', 'Semester & Academic Year'],
    ] as const).map(([key, label], order) => ({ key, label, order, enabled: true })),
  },
  typography: { fontFamily: 'noto-sans', fontSize: 12, lineSpacing: 'default' },
});

describe('formats saved before the current design', () => {
  it('takes the new defaults where the student had only saved a copy of the old ones', () => {
    const effective = resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, savedFirstDesign());
    expect(effective.titlePage).toEqual(EFFECTIVE_PORTFOLIO_TEMPLATE.titlePage);
    expect(effective.typography).toEqual(EFFECTIVE_PORTFOLIO_TEMPLATE.typography);
    expect(effective.sections.find(s => s.key === 'scholastic-record')!.label).toBe('Scholastic Record');
  });

  it('keeps what the student really changed', () => {
    const saved = savedFirstDesign();
    const fields = saved.titlePage!.fields!.map(f => ({ ...f, order: 6 - f.order!, ...(f.key === 'instructorName' ? { label: 'Adviser' } : {}) }));
    const effective = resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, { ...saved,
      titlePage: { ...saved.titlePage, institution: 'NEU College', fields }, typography: { fontFamily: 'noto-sans', fontSize: 11, lineSpacing: 'double' } });
    expect(effective.titlePage.institution).toBe('NEU College');
    expect(effective.titlePage.fields.map(f => f.key)).toEqual(['semesterAndYear', 'courseCode', 'course', 'instructorName', 'schedule', 'yearAndSection', 'fullName']);
    expect(effective.titlePage.fields.find(f => f.key === 'instructorName')!.label).toBe('Adviser');
    expect(effective.typography).toEqual({ fontFamily: 'noto-sans', fontSize: 11, lineSpacing: 'double' });
  });

  it('leaves a format saved with the current design alone', () => {
    const saved = normalizeTemplateOverrides({ ...savedFirstDesign(), designVersion: DESIGN_VERSION })!;
    expect(upgradeTemplateOverrides(saved)).toBe(saved);
    expect(resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, saved).typography.fontFamily).toBe('noto-sans');
    expect(upgradeTemplateOverrides(savedFirstDesign()).designVersion).toBe(DESIGN_VERSION);
    for (const designVersion of [0, 1.5, '2', DESIGN_VERSION + 1]) {
      expect(() => normalizeTemplateOverrides({ designVersion })).toThrow('designVersion is not supported.');
    }
  });
});

describe('title page wording', () => {
  const text = (patch = {}, format = EFFECTIVE_PORTFOLIO_TEMPLATE.titlePage) => titlePageRows({ ...info, ...patch }, format).map(row => row.text);

  it('leaves out blank details and never prints empty brackets', () => {
    expect(text({ course: '', courseCode: ' ', semesterAndYear: '', schedule: '' })).toEqual([
      'ACADEMIC PORTFOLIO', 'by', 'TEST STUDENT', 'Fourth Year - A', 'Presented to', 'Test Instructor', 'Instructor']);
  });

  it('prints a label only when the student reworded it', () => {
    const format = resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, normalizeTemplateOverrides({ designVersion: DESIGN_VERSION,
      titlePage: { fields: [{ key: 'schedule', label: 'Class Hours' }, { key: 'instructorName', label: 'Adviser' }] } })).titlePage;
    expect(text({}, format).slice(5)).toEqual(['TEST STUDENT', 'Fourth Year - A', 'Class Hours', info.schedule, 'Adviser', 'Test Instructor']);
  });

  it('closes up the open space for long details before it starts a second page', async () => {
    const pdf = await PDFDocument.create();
    const fonts = await loadPortfolioFonts(pdf), display = await loadDisplayFonts(pdf);
    const plan = (fullName: string) => planStandardTitlePages(pdf, { ...info, fullName }, fonts, display, 'BS Information Technology');
    expect((await plan('Test Student'))[0]!.squeeze).toBe(1);
    const long = await plan('A very long name '.repeat(16));
    expect(long).toHaveLength(1);
    expect(long[0]!.squeeze).toBeLessThan(1);
    expect((await plan('A very long name '.repeat(80))).length).toBeGreaterThan(1);
  });
});

describe('bundled fonts and artwork', () => {
  it('keeps chapter headings whole words, inside the card, at any length', async () => {
    const pdf = await PDFDocument.create();
    const { bold } = await loadDisplayFonts(pdf);
    const short = fitChapterHeading('Certificates', bold), long = fitChapterHeading('Accomplishments '.repeat(9).trim(), bold);
    expect(short.lines).toEqual(['Certificates']);
    expect(long.size).toBeLessThan(short.size);
    for (const { size, lines } of [short, long]) for (const line of lines) {
      expect(bold.widthOfTextAtSize(line, size)).toBeLessThanOrEqual(COVER_TEXT_WIDTH);
    }
  });

  it('has a full Letter chapter background', async () => {
    const { width, height } = (await PDFDocument.create().then(async pdf => pdf.embedJpg(await chapterCoverJpeg())));
    expect(width / height).toBeCloseTo(612 / 792, 2);
  });

  // fontkit writes short glyph offsets when it subsets a font, which can only
  // point at even positions. A glyph at an odd one loses its letter in the PDF.
  it('ships fonts whose glyphs all start at even offsets, so no letter goes missing', async () => {
    const oddOffsets = (font: Buffer) => {
      const tables = new Map<string, number>();
      for (let i = 0; i < font.readUInt16BE(4); i++) {
        const at = 12 + i * 16;
        tables.set(font.toString('latin1', at, at + 4), font.readUInt32BE(at + 8));
      }
      if (font.readInt16BE(tables.get('head')! + 50) === 0) return 0; // already short offsets
      const loca = tables.get('loca')!, glyphs = font.readUInt16BE(tables.get('maxp')! + 4);
      return Array.from({ length: glyphs + 1 }, (_, i) => font.readUInt32BE(loca + i * 4)).filter(offset => offset % 2).length;
    };
    const fonts = await Promise.all([
      ...(['noto-sans', 'arimo', 'tinos'] as const).flatMap(family => [portfolioFontBytes(false, family), portfolioFontBytes(true, family)]),
      ...(['poppins-regular', 'poppins-bold', 'pinyon-script'] as const).map(displayFontBytes),
    ]);
    expect(fonts.map(oddOffsets)).toEqual(fonts.map(() => 0));
  });
});
