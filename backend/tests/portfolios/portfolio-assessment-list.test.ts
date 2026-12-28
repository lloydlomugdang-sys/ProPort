import { mkdir, writeFile } from 'node:fs/promises';
import { describe, expect, it } from 'vitest';
import mongoose from 'mongoose';
import sharp from 'sharp';
import { getDocument } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { PortfolioGeneratorService } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { generatePortfolioDocx } from '../../src/modules/portfolios/portfolio-docx.js';
import { normalizeAssessmentList, type AssessmentList } from '../../src/modules/portfolios/assessment-list.js';
import { normalizePortfolioInput } from '../../src/modules/portfolios/portfolio.service.js';
import { portfolioDocument as doc, portfolioMemoryStorage, PORTFOLIO_TEST_INFO as info } from '../helpers/portfolio-fixtures.js';
import { portfolioSchema } from '../../src/database/models/index.js';
import { docxParts } from '../helpers/docx-parts.js';

/** The school's sample format. */
const sample: AssessmentList = [
  { yearLevel: 2, courses: [
    { name: 'Human Computer Interaction', assessments: ['Quiz on Evaluation Methods', 'Case Study'] },
    { name: 'Information Management', assessments: ['Your Report on a certain topic', 'Midterm Exam'] },
  ] },
  { yearLevel: 3, courses: [
    { name: 'System Analysis and Design', assessments: ['Project', 'Final Exam'] },
    { name: 'Operating Systems', assessments: ['Laboratory Assessments', 'Quiz on CPU Scheduling'] },
  ] },
  { yearLevel: 4, courses: [
    { name: 'Free Elective: Technopreneurship', assessments: ['Business Plan', 'Quiz on SCAMPER'] },
    { name: 'On-the-Job Training', assessments: ['Weekly Report', 'Monthly Report', 'Certificates'] },
    { name: 'Capstone', assessments: ['Abridge'] },
  ] },
];

/** Body rows per page, top to bottom, with where each row starts. */
async function pdfRows(bytes: Buffer) {
  const task = getDocument({ data: new Uint8Array(bytes), verbosity: 0 });
  try {
    const pdf = await task.promise, pages: string[][] = [];
    for (let i = 1; i <= pdf.numPages; i++) {
      const rows = new Map<number, { x: number; text: string }[]>();
      for (const item of (await (await pdf.getPage(i)).getTextContent()).items) {
        if (!('str' in item) || !item.str.trim() || item.transform[5] < 66 || item.transform[5] > 726) continue;
        const y = Math.round(item.transform[5]);
        rows.set(y, [...rows.get(y) ?? [], { x: item.transform[4], text: item.str }]);
      }
      pages.push([...rows].sort(([a], [b]) => b - a).map(([, row]) => row.sort((a, b) => a.x - b.x).map(r => r.text).join(' '))
        .filter(row => !/^Page \d+$/.test(row)));
    }
    return pages;
  } finally { await task.destroy(); }
}
const pdfFor = (documents: Parameters<PortfolioGeneratorService['generateFromDocuments']>[0], assessmentList: AssessmentList | undefined, files = new Map<string, Buffer>()) =>
  new PortfolioGeneratorService(undefined, portfolioMemoryStorage(files)).generateFromDocuments(documents, { ...info, ...(assessmentList ? { assessmentList } : {}) });
const wordFor = async (documents: Parameters<typeof generatePortfolioDocx>[0], assessmentList: AssessmentList, image = Buffer.alloc(0)) => {
  const bytes = await generatePortfolioDocx(documents, { ...info, assessmentList }, null, '', async () => image);
  return { bytes, xml: docxParts(bytes).get('word/document.xml')!.toString() };
};

describe('assessment list in the exported portfolio', () => {
  it('prints the sample format under Accomplishments even with no uploaded file (PDF and DOCX)', async () => {
    const pdf = await pdfFor([], sample);
    const pages = await pdfRows(pdf);
    const list = pages.slice(pages.findIndex(p => p[0] === 'List of Assessments')).flat();
    const expected = ['List of Assessments', ...sample.flatMap(y => [
      `${{ 2: 'Second', 3: 'Third', 4: 'Fourth' }[y.yearLevel]} Year Assessment`,
      ...y.courses.flatMap(c => [`- ${c.name}`, ...c.assessments.map(a => `• ${a}`)]),
    ])];
    expect(list).toEqual(expected);
    expect(pages.flat().some(row => row.startsWith('Assessments'))).toBe(true); // table of contents entry

    const { bytes, xml } = await wordFor([], sample);
    const word = [...xml.slice(xml.lastIndexOf('<w:p>', xml.indexOf('List of Assessments'))).matchAll(/<w:p>.*?<\/w:p>/g)]
      .map(p => [...p[0].matchAll(/<w:t(?: [^>]*)?>([^<]*)</g)].map(t => t[1]).join(' ')).filter(Boolean);
    expect(word).toEqual(expected);
    if (process.env.ASSESSMENT_SAMPLE_DIR) {
      await mkdir(process.env.ASSESSMENT_SAMPLE_DIR, { recursive: true });
      await writeFile(`${process.env.ASSESSMENT_SAMPLE_DIR}/sample.pdf`, pdf);
      await writeFile(`${process.env.ASSESSMENT_SAMPLE_DIR}/sample.docx`, bytes);
    }
  });

  it('comes before the files in the Assessments folder and after the other Accomplishments folders', async () => {
    const image = await sharp({ create: { width: 60, height: 80, channels: 3, background: 'green' } }).png().toBuffer();
    const { xml } = await wordFor([
      doc({ categoryKey: 'accomplishments', folderKey: 'assessments', title: 'Scanned quiz' }),
      doc({ categoryKey: 'accomplishments', folderKey: 'projects', title: 'Web project' }),
    ], sample, image);
    expect(xml.indexOf('Web project, image 1')).toBeLessThan(xml.indexOf('List of Assessments'));
    expect(xml.indexOf('List of Assessments')).toBeLessThan(xml.indexOf('Scanned quiz, image 1'));
  });

  it('never leaves a year or course alone at the bottom of a page, and wraps long names inside the margin', async () => {
    const long = 'Integrative Programming and Technologies with a very long descriptive course title that wraps';
    const list: AssessmentList = [1, 2, 3, 4].map(yearLevel => ({ yearLevel,
      courses: Array.from({ length: 9 }, (_, c) => ({ name: `${long} ${c}`, assessments: ['Quiz', 'Midterm Exam'].slice(0, 1 + c % 2) })) }));
    const pages = (await pdfRows(await pdfFor([], list))).filter(p => p.some(r => /^[-•] /.test(r)));
    expect(pages.length).toBeGreaterThan(3);
    for (const page of pages) expect(page.at(-1)).toMatch(/^• /);
    expect(pages.flat().filter(r => r.startsWith('- '))).toHaveLength(36);
  });

  it('changes nothing when there is no list, or when Accomplishments is turned off', async () => {
    expect((await pdfRows(await pdfFor([], undefined))).flat()).not.toContain('List of Assessments');
    const off = { ...info, assessmentList: sample, templateOverrides: { sections: [{ key: 'accomplishments', enabled: false }] } };
    const pdf = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage()).generateFromDocuments([], off);
    expect((await pdfRows(pdf)).flat()).not.toContain('List of Assessments');
  });
});

describe('assessment list validation', () => {
  it('fits the stored portfolio shape unchanged, and is absent from older portfolios', async () => {
    const Portfolio = mongoose.model('AssessmentListPortfolio', portfolioSchema);
    const base = { ...info, ownerId: new mongoose.Types.ObjectId() };
    const saved = new Portfolio({ ...base, assessmentList: sample });
    await expect(saved.validate()).resolves.toBeUndefined();
    expect(JSON.parse(JSON.stringify(saved.toObject())).assessmentList).toEqual(sample);
    expect(new Portfolio(base).toObject()).not.toHaveProperty('assessmentList');
  });

  it('trims text, sorts year levels and keeps the student\'s course order', () => {
    expect(normalizeAssessmentList([
      { yearLevel: 3, courses: [{ name: ' Operating Systems ', assessments: [' Quiz '] }] },
      { yearLevel: 1, courses: [{ name: 'B', assessments: ['x'] }, { name: 'A', assessments: ['y'] }] },
    ])).toEqual([
      { yearLevel: 1, courses: [{ name: 'B', assessments: ['x'] }, { name: 'A', assessments: ['y'] }] },
      { yearLevel: 3, courses: [{ name: 'Operating Systems', assessments: ['Quiz'] }] },
    ]);
    expect(normalizeAssessmentList([])).toEqual([]);
    const input = { ...info, course: 'c', courseCode: 'c1', semesterAndYear: 's' };
    expect(normalizePortfolioInput(input)).not.toHaveProperty('assessmentList');
    expect(normalizePortfolioInput({ ...input, assessmentList: sample }).assessmentList).toEqual(sample);
  });

  it.each([
    ['a repeated year', [{ yearLevel: 2, courses: [{ name: 'A', assessments: ['x'] }] }, { yearLevel: 2, courses: [{ name: 'B', assessments: ['x'] }] }]],
    ['an unknown year', [{ yearLevel: 5, courses: [{ name: 'A', assessments: ['x'] }] }]],
    ['a year with no course', [{ yearLevel: 1, courses: [] }]],
    ['a course with no assessment', [{ yearLevel: 1, courses: [{ name: 'A', assessments: [] }] }]],
    ['a blank course name', [{ yearLevel: 1, courses: [{ name: '  ', assessments: ['x'] }] }]],
    ['markup', [{ yearLevel: 1, courses: [{ name: 'A', assessments: ['<b>x</b>'] }] }]],
    ['too long text', [{ yearLevel: 1, courses: [{ name: 'A', assessments: ['x'.repeat(201)] }] }]],
    ['an extra property', [{ yearLevel: 1, courses: [{ name: 'A', assessments: ['x'], grade: '1.0' }] }]],
    ['a non-list', { yearLevel: 1 }],
  ])('rejects %s', (_, value) => {
    expect(() => normalizeAssessmentList(value)).toThrow(expect.objectContaining({ statusCode: 400, code: 'VALIDATION_ERROR' }));
  });
});
