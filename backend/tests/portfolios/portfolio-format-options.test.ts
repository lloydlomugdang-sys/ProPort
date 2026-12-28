import { readFile } from 'node:fs/promises';
import { getDocument } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { PDFDict, PDFDocument, PDFName } from 'pdf-lib';
import { describe, expect, it } from 'vitest';
import { PortfolioGeneratorService } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { generatePortfolioDocx } from '../../src/modules/portfolios/portfolio-docx.js';
import { portfolioLineHeight } from '../../src/modules/portfolios/portfolio-layout.js';
import {
  DEFAULT_TITLE_PAGE, EFFECTIVE_PORTFOLIO_TEMPLATE, formatCollegeReportSections,
  normalizeTemplateOverrides, resolveEffectiveTemplate, type PortfolioTemplateOverride,
} from '../../src/modules/portfolios/portfolio-template.js';
import { OFFICIAL_COLLEGE_REPORT, OFFICIAL_QUESTIONS } from '../../src/modules/college-report/college-report.template.js';
import type { OfficialReportView } from '../../src/modules/college-report/college-report.service.js';
import { portfolioMemoryStorage, PORTFOLIO_TEST_INFO } from '../helpers/portfolio-fixtures.js';
import { docxParts } from '../helpers/docx-parts.js';
import { AppError } from '../../src/common/errors/app-error.js';

const report: OfficialReportView = { questionnaireVersion: 2, updatedAt: new Date().toISOString(), essay: '',
  answers: OFFICIAL_QUESTIONS.map((q) => ({ questionKey: q.key, value: q.key === 's01-q01' ? 'often' : null })) };

async function pdfText(bytes: Buffer) {
  const task = getDocument({ data: new Uint8Array(bytes), useSystemFonts: true });
  try {
    const pdf = await task.promise;
    const pages = [];
    for (let n = 1; n <= pdf.numPages; n++) {
      const page = await pdf.getPage(n);
      const items = (await page.getTextContent()).items.filter((item) => 'str' in item);
      pages.push({ text: items.map((item) => item.str).join(' '), items });
    }
    return pages;
  } finally { await task.destroy(); }
}

function pdf(overrides: PortfolioTemplateOverride, withReport = false, program = 'BS Information Technology') {
  return new PortfolioGeneratorService(undefined, portfolioMemoryStorage())
    .generateFromDocuments([], { ...PORTFOLIO_TEST_INFO, templateOverrides: normalizeTemplateOverrides(overrides) },
      withReport ? report : null, program);
}

const rejects = (value: unknown) => expect(() => normalizeTemplateOverrides(value)).toThrow(AppError);

describe('student-editable title page, typography and College Report format', () => {
  it('validates the new override groups and rejects anything outside the supported options', () => {
    expect(normalizeTemplateOverrides({
      titlePage: { title: ' PORTFOLIO ', subtitle: '', showSeal: false, fields: [{ key: 'schedule', enabled: false }] },
      typography: { fontFamily: 'tinos', fontSize: 11, lineSpacing: 'one-half' },
      collegeReport: { sections: [{ id: 's02', enabled: false }], questions: [{ key: 's01-q01', text: 'Asked questions' }] },
    })).toEqual({
      titlePage: { title: 'PORTFOLIO', subtitle: '', showSeal: false, fields: [{ key: 'schedule', enabled: false }] },
      typography: { fontFamily: 'tinos', fontSize: 11, lineSpacing: 'one-half' },
      collegeReport: { sections: [{ id: 's02', enabled: false }], questions: [{ key: 's01-q01', text: 'Asked questions' }] },
    });
    rejects({ titlePage: { title: '' } });
    rejects({ titlePage: { title: '<b>x</b>' } });
    rejects({ titlePage: { color: 'red' } });
    rejects({ titlePage: { fields: [{ key: 'ownerId' }] } });
    rejects({ titlePage: { fields: [{ key: 'schedule', order: 1 }, { key: 'course', order: 1 }] } });
    rejects({ typography: { fontFamily: 'comic-sans' } });
    rejects({ typography: { fontSize: 30 } });
    rejects({ typography: { lineSpacing: 3 } });
    rejects({ collegeReport: { sections: [{ id: 's99' }] } });
    rejects({ collegeReport: { questions: [{ key: 's01-q01' }, { key: 's01-q01' }] } });
    rejects({ collegeReport: { questions: [{ key: 's01-q01', text: 'x'.repeat(501) }] } });
  });

  it('merges title-page fields by key, keeping unset values from the default format', () => {
    const template = resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, normalizeTemplateOverrides({
      titlePage: { institution: 'NEU College of Computer Studies', fields: [
        { key: 'courseCode', order: 1, label: 'Subject Code' }, { key: 'schedule', enabled: false },
      ] },
    }));
    expect(template.titlePage.title).toBe(DEFAULT_TITLE_PAGE.title);
    expect(template.titlePage.institution).toBe('NEU College of Computer Studies');
    expect(template.titlePage.fields[0]).toEqual({ key: 'courseCode', label: 'Subject Code', order: 1, enabled: true });
    expect(template.titlePage.fields.find(f => f.key === 'schedule')!.enabled).toBe(false);
    expect(template.typography).toEqual({ fontFamily: 'arimo', fontSize: 12, lineSpacing: 'default' });
  });

  it('hides and rewords College Report items without touching the official questionnaire', () => {
    const sections = formatCollegeReportSections({
      sections: [{ id: 's02', enabled: false }, { id: 's04', prompt: 'How challenging were your exams?' }],
      questions: [{ key: 's01-q02', enabled: false }, { key: 's01-q01', text: 'Asked questions in class' }],
    });
    expect(sections.map(s => s.id)).not.toContain('s02');
    const first = sections.find(s => s.id === 's01')!;
    expect(first.questions.map(q => q.key)).not.toContain('s01-q02');
    expect(first.questions[0]!.text).toBe('Asked questions in class');
    // The prompt-only rating item follows its reworded prompt.
    expect(sections.find(s => s.id === 's04')!.questions[0]!.text).toBe('How challenging were your exams?');
    expect(OFFICIAL_COLLEGE_REPORT.sections[0]!.questions[0]!.text).toBe('Asked questions in class or contributed to class discussions');
    const s05 = OFFICIAL_COLLEGE_REPORT.sections.find(s => s.id === 's05')!;
    expect(formatCollegeReportSections({ sections: [], questions: s05.questions.map(q => ({ key: q.key, enabled: false })) })
      .map(s => s.id)).not.toContain('s05');
  });

  it('renders the student title page in PDF: custom texts, field order and labels, hidden fields, seal and program', async () => {
    const [first] = await pdfText(await pdf({ titlePage: {
      title: 'LEARNING PORTFOLIO', subtitle: '', institution: 'NEU CCS', showProgram: false, showSeal: false,
      fields: [{ key: 'instructorName', order: 1, label: 'Adviser' }, { key: 'schedule', enabled: false }],
    } }));
    const text = first!.text;
    expect(text).toContain('LEARNING PORTFOLIO');
    expect(text).toContain('NEU CCS');
    expect(text).toContain('Adviser');
    expect(text).not.toMatch(/ACADEMIC PORTFOLIO|Standard Title Page|New Era University|BS Information Technology|Schedule|Presented to/);
    expect(text).not.toContain(PORTFOLIO_TEST_INFO.schedule);
    expect(text.indexOf('Adviser')).toBeLessThan(text.indexOf(PORTFOLIO_TEST_INFO.fullName.toUpperCase()));
  });

  it('applies the chosen PDF font size and line spacing', async () => {
    expect(portfolioLineHeight({ fontFamily: 'arimo', fontSize: 11, lineSpacing: 'single' })).toBe(13.2);
    expect(portfolioLineHeight({ fontFamily: 'arimo', fontSize: 12, lineSpacing: 'default' })).toBe(18);
    const pages = await pdfText(await pdf({ typography: { fontFamily: 'arimo', fontSize: 11, lineSpacing: 'one-half' } }, true));
    // Title-page sizes follow the body size: 24pt at 12, 22pt at 11.
    expect(pages[0]!.items.find(i => i.str === 'ACADEMIC PORTFOLIO')!.height).toBeCloseTo(22);
    const contents = pages[1]!.items.filter(i => i.str.trim());
    expect(contents[0]!.str).toBe('Table of Contents');
    expect(contents.every(i => Math.abs(i.height - 11) < 0.01)).toBe(true);
    // One blank 16.5pt line under the heading.
    expect(contents[0]!.transform[5] - contents[1]!.transform[5]).toBeCloseTo(33);
  });

  it('embeds the chosen font family in PDF and DOCX', async () => {
    const bytes = await pdf({ typography: { fontFamily: 'tinos' } });
    const loaded = await PDFDocument.load(bytes);
    const baseFonts = loaded.context.enumerateIndirectObjects().flatMap(([, value]) =>
      value instanceof PDFDict && value.get(PDFName.of('BaseFont')) ? [value.get(PDFName.of('BaseFont'))!.toString()] : []);
    expect(baseFonts.some(name => /Tinos/.test(name))).toBe(true);
    expect(baseFonts.some(name => /NotoSans/.test(name))).toBe(false);
    const docx = docxParts(await generatePortfolioDocx([], { ...PORTFOLIO_TEST_INFO,
      templateOverrides: normalizeTemplateOverrides({ typography: { fontFamily: 'arimo', fontSize: 11, lineSpacing: 'double' } }) },
    null, '', async () => Buffer.alloc(0)));
    const styles = docx.get('word/styles.xml')!.toString();
    expect(styles).toContain('w:ascii="Arimo"');
    expect(styles).toContain('<w:sz w:val="22"/>');
    expect(styles).toContain('w:line="480"');
    const fontTable = docx.get('word/fontTable.xml')!.toString();
    const key = /<w:embedRegular[^>]+w:fontKey="\{([^}]+)\}"/.exec(fontTable)![1]!;
    const mask = Buffer.from(key.replaceAll('-', ''), 'hex').reverse();
    const data = Buffer.from(docx.get('word/fonts/regular.odttf')!);
    for (let i = 0; i < 32; i++) data[i] = data[i]! ^ mask[i % 16]!;
    expect(data).toEqual(await readFile(new URL('../../assets/fonts/Arimo-Regular.ttf', import.meta.url)));
  });

  it('keeps the established DOCX defaults when nothing is customized', async () => {
    const docx = docxParts(await generatePortfolioDocx([], PORTFOLIO_TEST_INFO, null, '', async () => Buffer.alloc(0)));
    const styles = docx.get('word/styles.xml')!.toString();
    expect(styles).toContain('w:ascii="Arimo"');
    expect(styles).toContain('<w:sz w:val="24"/>');
    expect(styles).toContain('w:after="120" w:line="360"');
  });

  it('renders the student title page in DOCX, without the seal table when the seal is hidden', async () => {
    const body = docxParts(await generatePortfolioDocx([], { ...PORTFOLIO_TEST_INFO, templateOverrides: normalizeTemplateOverrides({
      titlePage: { title: 'LEARNING PORTFOLIO', subtitle: '', showSeal: false, fields: [{ key: 'schedule', enabled: false }, { key: 'instructorName', label: 'Adviser' }] },
    }) }, null, 'BS IT', async () => Buffer.alloc(0))).get('word/document.xml')!.toString();
    expect(body).toContain('LEARNING PORTFOLIO');
    expect(body).toContain('Adviser');
    expect(body).toContain('BS IT');
    expect(body).not.toMatch(/Standard Title Page|r:embed="image1"|<w:tbl>|Presented to/);
    expect(body).not.toContain(PORTFOLIO_TEST_INFO.schedule);
  });

  it('applies hidden and reworded College Report items in PDF and DOCX while keeping saved answers', async () => {
    const collegeReport = { sections: [{ id: 's03', enabled: false }], questions: [
      { key: 's01-q01', text: 'Asked questions during class' }, { key: 's01-q02', enabled: false },
    ] };
    const pages = await pdfText(await pdf({ collegeReport }, true));
    const text = pages.map(p => p.text).join(' ');
    expect(text).toContain('Asked questions during class');
    expect(text).not.toContain('Made a class presentation');
    expect(text).not.toContain(OFFICIAL_COLLEGE_REPORT.sections[2]!.prompt);
    expect(text).toContain(OFFICIAL_COLLEGE_REPORT.sections[1]!.prompt);
    const body = docxParts(await generatePortfolioDocx([], { ...PORTFOLIO_TEST_INFO, templateOverrides: normalizeTemplateOverrides({ collegeReport }) },
      report, '', async () => Buffer.alloc(0))).get('word/document.xml')!.toString();
    expect(body).toContain('Asked questions during class');
    expect(body).not.toContain('Made a class presentation');
    expect(body).toMatch(/Asked questions during class.*?>\/</s);
  });
});
