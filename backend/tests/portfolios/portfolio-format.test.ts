import { PDFDocument, PDFName, PDFString, StandardFonts, degrees } from 'pdf-lib';
import { getDocument, OPS, Util } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { readFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import sharp from 'sharp';
import { describe, expect, it, vi } from 'vitest';
import { PortfolioGeneratorService, planPortfolioSections } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { PORTFOLIO_LAYOUT, loadPortfolioFonts, wrapPortfolioText } from '../../src/modules/portfolios/portfolio-layout.js';
import { PortfolioFlow, type Artifact } from '../../src/modules/portfolios/portfolio-flow.js';
import { portfolioDocument as doc, portfolioMemoryStorage, PORTFOLIO_TEST_INFO as info } from '../helpers/portfolio-fixtures.js';
import type { DocumentRecord } from '../../src/database/repositories/document.repository.js';
import { PROFILE_OPTIONS } from '../../src/modules/users/profile-options.js';

const joined = (items: { str: string }[]) => items.map((item) => item.str).join(' ').replace(/\s+/g, ' ').trim();

async function inspect(bytes: Buffer) {
  const task = getDocument({ data: new Uint8Array(bytes), useSystemFonts: true });
  try {
    const pdf = await task.promise;
    const pages = [];
    for (let n = 1; n <= pdf.numPages; n++) {
      const page = await pdf.getPage(n);
      const all = (await page.getTextContent()).items.filter((item) => 'str' in item);
      // The page number sits in the bottom margin; content is checked separately.
      const items = all.filter((item) => item.transform[5] >= 66 && item.transform[5] <= page.view[3]! - 66);
      const margin = all.filter((item) => !items.includes(item));
      const ops = await page.getOperatorList();
      const text = joined(items);
      // Chapter and folder pages have background artwork, which is not evidence.
      const chapter = /^(CHAPTER \d+ |Chapter \d+: )/.test(text);
      pages.push({ text, items, chapter, margin: joined(margin), marginItems: margin, view: page.view,
        images: chapter ? 0 : ops.fnArray.filter(op => op === OPS.paintImageXObject).length });
    }
    return pages;
  } finally { await task.destroy(); }
}

async function png(width = 400, height = 700) {
  return sharp({ create: { width, height, channels: 3, background: '#dae5ef' } }).png().toBuffer();
}

async function generate(documents: DocumentRecord[]) {
  return new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([
    ['test/image.png', await png()],
  ]))).generateFromDocuments(documents, info);
}

function tocTarget(pages: Awaited<ReturnType<typeof inspect>>, entry: string) {
  for (const page of pages.filter((page) => page.text.includes('Table of Contents'))) {
    const item = page.items.find((item) => item.str.startsWith(entry) || item.str.endsWith(` ${entry}`));
    if (!item) continue;
    const number = page.items.find((value) => /^\d+$/.test(value.str) &&
      value.transform[4] > 500 && Math.abs(value.transform[5] - item.transform[5]) < 0.01);
    if (number) return Number(number.str);
  }
  throw new Error(`Missing TOC target: ${entry}`);
}

/** Middle of the text column: the left margin is wider, for binding. */
const CENTER = 324;

describe('official portfolio formatting', () => {
  it('renders the identical official seal twice, with the school, program and details centered between the Letter margins', async () => {
    const asset = await readFile(new URL('../../../assets/images/neu_seal.webp', import.meta.url));
    expect(createHash('sha256').update(asset).digest('hex')).toBe('e3606fcd9814af99d29187bb60fd8a2d4b00e99a724eee0867cad9022554406d');
    const source = await sharp(asset).metadata();
    const bytes = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage())
      .generateFromDocuments([], info, null, PROFILE_OPTIONS.programs[0]!);
    const pages = await inspect(bytes);
    const first = pages[0]!;
    expect(first.view).toEqual([0, 0, 612, 792]);
    const university = first.items.find((item) => item.str === 'New Era University')!;
    expect(university).toBeDefined();
    expect(university.transform[4] + university.width / 2).toBeCloseTo(CENTER, 1);
    const task = getDocument({ data: new Uint8Array(bytes), useSystemFonts: true });
    try {
      const pdf = await task.promise;
      const page = await pdf.getPage(1);
      const operators = await page.getOperatorList();
      let matrix = [1, 0, 0, 1, 0, 0];
      const stack: number[][] = [];
      const images: { id: string; matrix: number[]; width: number; height: number }[] = [];
      for (const [i, op] of operators.fnArray.entries()) {
        const args = operators.argsArray[i];
        if (op === OPS.save) stack.push([...matrix]);
        if (op === OPS.restore) matrix = stack.pop()!;
        if (op === OPS.transform) matrix = Util.transform(matrix, args);
        if (op === OPS.paintImageXObject) images.push({ id: args[0], matrix: [...matrix], width: args[1], height: args[2] });
      }
      expect(images).toHaveLength(2);
      expect(images[0]!.id).toBe(images[1]!.id); // One embedded asset, painted twice.
      for (const image of images) {
        expect(image.width).toBe(source.width);
        expect(image.height).toBe(source.height);
        expect(image.matrix.slice(0, 4)).toEqual([60, 0, 0, 60]);
        expect(image.matrix[4]).toBeGreaterThanOrEqual(108);
        expect(image.matrix[4]! + 60).toBeLessThanOrEqual(540);
        expect(image.matrix[5]).toBeGreaterThanOrEqual(72);
        expect(image.matrix[5]! + 60).toBeLessThanOrEqual(720);
      }
      expect(images[0]!.matrix[5]).toBe(images[1]!.matrix[5]);
      expect(images.map((image) => image.matrix[4])).toEqual([108, 480]); // one at each margin
      expect(operators.fnArray).not.toContain(OPS.constructPath); // no rules or dividers
      const lines = first.items.filter((item) => item.str.trim()).map((item) => item.str);
      expect(lines).toEqual([
        'New Era University', PROFILE_OPTIONS.programs[0],
        info.course!.toUpperCase(), info.courseCode, info.semesterAndYear, 'ACADEMIC PORTFOLIO',
        'by', info.fullName.toUpperCase(), `${info.yearAndSection} (${info.schedule})`,
        'Presented to', info.instructorName, 'Instructor',
      ]);
      for (const item of first.items.filter((item) => item.str.trim())) {
        expect(item.transform[4]).toBeGreaterThanOrEqual(108);
        expect(item.transform[4] + item.width).toBeLessThanOrEqual(540.01);
        expect(item.transform[4] + item.width / 2).toBeCloseTo(CENTER, 1);
      }
    } finally { await task.destroy(); }
  });

  it.each([...PROFILE_OPTIONS.programs, '', 'A long stored program '.repeat(9).trim()])('uses only dynamic profile program text (%s)', async (program) => {
    const bytes = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage())
      .generateFromDocuments([], info, null, program);
    const pages = await inspect(bytes);
    const first = pages[0]!;
    expect(first.text).toContain('New Era University');
    if (program) expect(first.text).toContain(program);
    else expect(first.text).not.toMatch(/Bachelor|Program description/);
    expect(pages.map((page) => page.text).join(' ')).not.toMatch(/Architecture|College of Engineering|Volume no\.|THESIS TITLE/);
    const heading = first.items.find((item) => item.str === info.course!.toUpperCase())!;
    const headerItems = first.items.filter((item) => item.transform[5] > heading.transform[5] && item.str.trim());
    for (const item of headerItems) {
      expect(item.transform[4] + item.width / 2).toBeCloseTo(CENTER, 1);
      expect(item.transform[4]).toBeGreaterThanOrEqual(180); // clear of both seals
      expect(item.transform[4] + item.width).toBeLessThanOrEqual(468.01);
    }
    const everything = pages.map((page) => page.text).join(' ').toUpperCase();
    for (const value of Object.values(info)) expect(everything).toContain(value.toUpperCase());
  });

  it('measures actual glyph advances so kerning pairs cannot overflow the right margin', async () => {
    const pages = await inspect(await generate([doc({ title: 'AV'.repeat(90) })]));
    for (const page of pages) for (const item of page.items.filter((item) => item.str.trim())) {
      expect(item.transform[4] + item.width).toBeLessThanOrEqual(540.01);
    }
  });

  it('keeps a reflection heading with the first reflection line across metadata page breaks', async () => {
    const pages = await inspect(await generate([doc({
      description: Array.from({ length: 22 }, (_, n) => `Description line ${n}`).join('\n'),
      reflection: 'The first reflection line belongs with its heading.',
    })]));
    const reflectionPage = pages.find((page) => page.text.includes('Reflection:'))!;
    expect(reflectionPage.text).toContain('The first reflection line');
  });

  it('uses seeded section order, with the saved Creative Title inside its own section after TOC', async () => {
    const pairs = [
      ['college-report', 'college-report'], ['other-achievements', 'projects'],
      ['accomplishments', 'assessments'], ['accomplishments', 'projects'],
      ['accomplishments', 'case-studies'], ['accomplishments', 'thesis-capstone'],
      ['certificates', 'trainings'], ['certificates', 'other-seminars'], ['certificates', 'seminars'],
      ['scholastic-record', 'unofficial-tor-with-reflections'], ['curriculum-vitae', 'curriculum-vitae'],
      ['certificates', 'creative-title'],
    ];
    const documents = pairs.map(([categoryKey, folderKey]) => doc({
      categoryKey: categoryKey!, folderKey: folderKey!, title: `Evidence ${folderKey}`,
      ...(categoryKey === 'scholastic-record' ? { reflection: 'My actual PO and PEO reflection.' } : {}),
    }));
    const sections = planPortfolioSections(documents);
    expect(sections.map((s) => s.key)).toEqual([
      'curriculum-vitae', 'scholastic-record', 'certificates',
      'accomplishments', 'other-achievements', 'college-report',
    ]);
    expect(sections.find((s) => s.key === 'certificates')!.subsections.map((s) => s.key))
      .toEqual(['creative-title', 'seminars', 'other-seminars', 'trainings']);
    expect(sections.find((s) => s.key === 'accomplishments')!.subsections.map((s) => s.key))
      .toEqual(['thesis-capstone', 'case-studies', 'projects', 'assessments']);
    const pages = await inspect(await generate(documents));
    expect(pages[0]!.text).not.toContain('Standard Title'); // the old placeholder subtitle is gone
    expect(pages[0]!.text).toContain('New Era University');
    expect(pages[0]!.text).not.toMatch(/verified via|College of Informatics|Architecture/);
    expect(pages[1]!.text).toContain('Table of Contents');
    expect(pages.filter(p => p.images === 1)).toHaveLength(documents.length);
    expect(pages.at(-1)!.images).toBe(1);
    expect(pages.find((p) => p.text.includes('My actual PO'))!.text).toContain('Reflection:');
    // Every chapter opens on its own page, and so does every named folder.
    expect(pages.filter((p) => p.chapter).map((p) => p.text)).toEqual([
      'CHAPTER 1 Curriculum Vitae', 'CHAPTER 2 Scholastic Record',
      'CHAPTER 3 Certificates', 'Chapter 3: Certificates Seminars Attended',
      'Chapter 3: Certificates Other Seminars', 'Chapter 3: Certificates Trainings',
      'CHAPTER 4 Accomplishments', 'Chapter 4: Accomplishments Thesis/Capstone',
      'Chapter 4: Accomplishments Case Studies', 'Chapter 4: Accomplishments Projects',
      'Chapter 4: Accomplishments Assessments',
      'CHAPTER 5 Other Achievements', 'CHAPTER 6 College Report',
    ]);
    for (const [index, section] of sections.entries()) {
      const target = tocTarget(pages, `Chapter ${index + 1}: ${section.name}`);
      expect(pages[target - 1]!.text).toBe(`CHAPTER ${index + 1} ${section.name}`);
      // Then its own files (for Certificates, the uploaded Creative Title first).
      if (section.key !== 'accomplishments') expect(pages[target]!.images).toBe(1);
      expect(pages[target - 1]!.margin).toBe(''); // chapter pages have no page number
    }
    for (const folder of ['seminars', 'other-seminars', 'trainings', 'thesis-capstone', 'case-studies', 'assessments']) {
      const target = tocTarget(pages, `Evidence ${folder}`);
      expect(pages[target - 1]!.images).toBe(1);
      expect(pages[target - 1]!.margin).toBe(String(target));
    }
    // A project in Accomplishments has its own title page before the work.
    const project = tocTarget(pages, 'Evidence projects');
    expect(pages[project - 1]!.text).toBe('Evidence projects Project');
    expect(pages[project]!.images).toBe(1);
    // Folder letters and seminar topics head the evidence itself.
    expect(pages.find((p) => p.text.includes('A. Seminars'))!.text).toContain('Topic: Evidence seminars');
    expect(pages.find((p) => p.text.includes('C. Trainings'))!.text).toContain('C. Trainings Evidence trainings');
  });

  it('renders Letter, exact margins, 12pt normal text, and 18pt baselines through an injected font loader', async () => {
    const loader = vi.fn(async (pdf: PDFDocument) => ({
      regular: await pdf.embedFont(StandardFonts.Courier),
      bold: await pdf.embedFont(StandardFonts.CourierBold),
    }));
    const bytes = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['test/image.png', await png()]])), loader)
      .generateFromDocuments([doc({ reflection: Array.from({ length: 50 }, (_, n) => `Line ${n}`).join('\n') })],
        { ...info, fullName: 'A very long name '.repeat(12) });
    expect(loader).toHaveBeenCalledTimes(1);
    const pages = await inspect(bytes);
    const parsed = await PDFDocument.load(bytes);
    expect(parsed.getPages().every((page) => page.getWidth() === 612 && page.getHeight() === 792)).toBe(true);
    expect(PORTFOLIO_LAYOUT).toEqual({ width: 612, height: 792, left: 108, top: 72, right: 72, bottom: 72, bodySize: 12, lineHeight: 18 });
    for (const page of pages.filter((page) => !page.chapter)) {
      for (const item of page.items.filter((item) => item.str.trim())) {
        expect(item.transform[4]).toBeGreaterThanOrEqual(108);
        expect(item.transform[4] + item.width).toBeLessThanOrEqual(540.01);
        expect(item.transform[5]).toBeGreaterThanOrEqual(72);
        expect(item.transform[5] + item.height).toBeLessThanOrEqual(720.01);
      }
    }
    const lines = pages.at(-1)!.items.filter((item) => /^Line \d+$/.test(item.str));
    expect(lines.length).toBeGreaterThan(10);
    for (const [i, line] of lines.entries()) {
      expect(line.height).toBeCloseTo(12);
      if (i) expect(lines[i - 1]!.transform[5] - line.transform[5]).toBeCloseTo(18);
    }
    const fontNames = parsed.context.enumerateIndirectObjects().map(([, object]) => object.toString()).join(' ');
    expect(fontNames).toContain('/Courier');
    expect(fontNames).not.toContain('/Helvetica');
  });

  it('paginates complete image descriptions/reflections and updates every affected TOC number', async () => {
    const reflection = Array.from({ length: 65 }, (_, n) => `Student paragraph ${n}: actual reflection.`).join('\n');
    const pages = await inspect(await generate([
      doc({ title: 'Long student reflection', description: 'Description '.repeat(50), descriptionSource: 'user', reflection }),
      doc({ categoryKey: 'college-report', folderKey: 'college-report', title: 'Final report evidence' }),
    ]));
    const content = pages.filter((p) => !p.text.includes('Table of Contents')).map((p) => p.text).join(' ');
    for (let n = 0; n < 65; n++) expect(content).toContain(`Student paragraph ${n}: actual reflection.`);
    expect(pages.length).toBeGreaterThan(5);
    expect(pages[tocTarget(pages, 'Final report evidence') - 1]!.images).toBe(1);
    expect(pages.every((page) => page.items.every((i) => !i.str.trim() || i.transform[5] >= 72))).toBe(true);
  });

  it('wraps long TOC titles across multiple TOC pages without truncation or wrong targets', async () => {
    const documents = Array.from({ length: 20 }, (_, i) => doc({
      title: `Entry${String(i).padStart(2, '0')} ${'Actual long document title '.repeat(4)} END${i}`,
    }));
    const pages = await inspect(await generate(documents));
    expect(pages.filter((p) => p.text.includes('Table of Contents')).length).toBeGreaterThan(1);
    for (let i = 0; i < 20; i++) {
      // The page number is on the last line of a wrapped title.
      expect(pages[tocTarget(pages, `END${i}`) - 1]!.text).toContain(`Entry${String(i).padStart(2, '0')}`);
      expect(tocTarget(pages, `END${i}`)).toBe(tocTarget(pages, 'END0') + i);
    }
    for (const page of pages) for (const item of page.items) {
      expect(item.transform[4] + item.width).toBeLessThanOrEqual(540.01);
    }
  });

  it('fits portrait/landscape/rotated vector PDFs to Letter without cropping or distortion', async () => {
    const source = await PDFDocument.create();
    for (const [width, height, rotation] of [[595, 842, 0], [1000, 600, 0], [600, 1000, 90], [600, 1000, 270], [600, 1000, 180]]) {
      const page = source.addPage([width!, height!]);
      page.setRotation(degrees(rotation!));
      for (const [x, y, label] of [[2, 12, 'LOWERLEFT'], [width! - 80, height! - 14, 'UPPERRIGHT']] as const) {
        page.drawText(label, { x, y, size: 10 });
      }
    }
    const bytes = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([
      ['source', Buffer.from(await source.save())],
    ]))).generateFromDocuments([doc({ objectKey: 'source', fileKind: 'pdf' })], info);
    const parsed = await PDFDocument.load(bytes);
    const pages = await inspect(bytes);
    expect(parsed.getPages().slice(-5).map((p) => p.getSize())).toEqual([
      { width: 612, height: 792 }, { width: 792, height: 612 },
      { width: 792, height: 612 }, { width: 792, height: 612 }, { width: 612, height: 792 },
    ]);
    for (const page of pages.slice(-5)) {
      const labels = [...page.items, ...page.marginItems].filter((i) => /LOWERLEFT|UPPERRIGHT/.test(i.str));
      expect(labels.map((i) => i.str).sort()).toEqual(['LOWERLEFT', 'UPPERRIGHT']);
      for (const item of labels) {
        expect(item.transform[4]).toBeGreaterThanOrEqual(0);
        expect(item.transform[4]).toBeLessThanOrEqual(page.view[2]!);
        expect(item.transform[5]).toBeGreaterThanOrEqual(40); // clear of the page number
        expect(item.transform[5]).toBeLessThanOrEqual(page.view[3]!);
      }
    }
  });

  it('fits pictures proportionally between the margins, never enlarged, and moves on rather than shrink them a lot', async () => {
    const fonts = await loadPortfolioFonts(await PDFDocument.create());
    const picture = (width: number, height: number) => ({ kind: 'image', image: { width, height } }) as unknown as Artifact;
    for (const [w, h] of [[800, 1200], [1200, 800], [400, 900], [100, 60]] as const) {
      const flow = new PortfolioFlow(fonts);
      flow.artifact(picture(w, h));
      const [item] = flow.pages[0]!;
      if (item?.kind !== 'artifact') throw new Error('Expected a picture');
      const { x, y, width, height } = item.box;
      expect(width / height).toBeCloseTo(w / h);
      expect(width).toBeLessThanOrEqual(w);
      expect(x).toBeGreaterThanOrEqual(108);
      expect(y).toBeGreaterThanOrEqual(72 - 1e-6);
      expect(x + width).toBeLessThanOrEqual(540 + 1e-6);
      expect(y + height).toBeLessThanOrEqual(720 + 1e-6);
    }
    const flow = new PortfolioFlow(fonts);
    for (let n = 0; n < 25; n++) flow.prose(`Line ${n}`);
    flow.artifact(picture(400, 600));
    expect(flow.pages.map((page) => page.filter((item) => item.kind === 'artifact').length)).toEqual([0, 1]);
  });

  it('justifies paragraphs to both margins and turns typed dashes into bullets', async () => {
    const pages = await inspect(await generate([doc({
      reflection: `${'Plain words that fill several lines of the page. '.repeat(8)}\n- First point\n- Second point`,
    })]));
    const items = pages.at(-1)!.items.filter((item) => item.str.trim());
    const at = items.findIndex((item) => item.str === 'Reflection:');
    const rows = new Map<number, typeof items>();
    for (const item of items.slice(at + 1)) rows.set(item.transform[5], [...rows.get(item.transform[5]) ?? [], item]);
    const lines = [...rows.values()];
    expect(lines[0]![0]!.transform[4]).toBeCloseTo(144); // first-line indent
    expect(lines[1]![0]!.transform[4]).toBeCloseTo(108);
    for (const line of lines.slice(0, 2)) expect(line.at(-1)!.transform[4] + line.at(-1)!.width).toBeCloseTo(540, 0);
    const text = joined(items);
    expect(text).toContain('• First point • Second point');
  });

  it('places the original image before prose, reserving print margins and footer space', async () => {
    const bytes = await generate([doc({ description: 'Actual description', reflection: 'Actual reflection' })]);
    const task = getDocument({ data: new Uint8Array(bytes), useSystemFonts: true });
    try {
      const pdf = await task.promise;
      const page = await pdf.getPage(5); // title, TOC, chapter page, folder page, evidence
      const operators = await page.getOperatorList();
      const imageIndex = operators.fnArray.indexOf(OPS.paintImageXObject);
      expect(imageIndex).toBeGreaterThan(0);
      const transforms = operators.fnArray.slice(0, imageIndex).flatMap((op, index) =>
        op === OPS.transform ? [operators.argsArray[index] as number[]] : []);
      const translation = transforms.find((values) => values[4] !== 0 || values[5] !== 0)!;
      const scaling = transforms.find((values) => values[0]! > 1 || values[3]! > 1)!;
      const x = translation[4]!;
      const y = translation[5]!;
      const width = scaling[0]!;
      const height = scaling[3]!;
      expect(width / height).toBeCloseTo(400 / 700);
      expect(x).toBeGreaterThanOrEqual(108);
      expect(x + width).toBeLessThanOrEqual(540);
      expect(y).toBeGreaterThanOrEqual(72); // the footer now sits in the bottom margin
      expect(y + height).toBeLessThanOrEqual(720);
    } finally { await task.destroy(); }
  });

  it('paginates reflection after intact source pages and honors source CropBox offsets', async () => {
    const source = await PDFDocument.create();
    const page = source.addPage([800, 1000]);
    page.setCropBox(100, 100, 600, 800);
    page.drawText('VISIBLE SOURCE CONTENT', { x: 110, y: 860, size: 12 });
    const bytes = await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([
      ['source', Buffer.from(await source.save())],
    ]))).generateFromDocuments([doc({
      objectKey: 'source', fileKind: 'pdf', title: 'Original PDF with reflection',
      reflection: Array.from({ length: 60 }, (_, n) => `Reflection line ${n}`).join('\n'),
    })], info);
    const pages = await inspect(bytes);
    expect(pages[2]!.text).toBe('CHAPTER 1 Certificates');
    // A one-page certificate sits under its heading, like a picture.
    expect(pages[4]!.text).toContain('A. Seminars Topic: Original PDF with reflection');
    expect(pages[4]!.text).toContain('VISIBLE SOURCE CONTENT');
    expect(pages.at(-1)!.text).toContain('Reflection line 59');
    const sourceText = pages[4]!.items.find((i) => i.str.includes('VISIBLE SOURCE'))!;
    expect(sourceText.transform[4]).toBeCloseTo(108 + 10 * 0.72);
    expect(sourceText.height).toBeCloseTo(12 * 0.72);
  });

  it('omits absent sections and never invents reflections or institutional information', async () => {
    const pages = await inspect(await generate([]));
    expect(pages).toHaveLength(2);
    expect(pages.map((p) => p.text).join(' ')).not.toMatch(/Reflection:|Curriculum Vitae|Student ID|College of/);
    const single = await inspect(await generate([doc()]));
    expect(single.map((p) => p.text).join(' ')).not.toMatch(/College Report|Reflection:/);
  });

  it('rejects unknown categories without remapping them to Creative Title or mutating the original', async () => {
    const original = doc({ categoryKey: 'unknown', folderKey: 'creative-title' });
    await expect(generate([original])).rejects.toMatchObject({ code: 'PORTFOLIO_CATEGORY_UNSUPPORTED', statusCode: 422 });
    expect(original.categoryKey).toBe('unknown');
    expect(planPortfolioSections([doc({ folderKey: 'legacy-certificate' })])[0]!.subsections[0]!.name).toBe('Legacy Certificate');
  });

  it('flattens supported form fields on the export copy, preserves visible answers and leaves the original intact', async () => {
    const source = await PDFDocument.create();
    const page = source.addPage();
    const field = source.getForm().createTextField('student-answer');
    field.addToPage(page);
    field.setText('An actual entered student answer');
    const original = Buffer.from(await source.save());
    const files = new Map([['form', original]]);
    const generator = new PortfolioGeneratorService(undefined, portfolioMemoryStorage(files));
    const pages = await inspect(await generator.generateFromDocuments([doc({ objectKey: 'form', fileKind: 'pdf' })], info));
    expect(pages.at(-1)!.text).toContain('An actual entered student answer');
    expect(files.get('form')).toEqual(original);
    expect((await PDFDocument.load(original)).getForm().getFields()).toHaveLength(1);
  });

  it('puts one saved creative artifact directly before section evidence and rejects ambiguous covers', async () => {
    const pages = await inspect(await generate([
      doc({ folderKey: 'creative-title', title: 'Learning through practice' }),
      doc({ title: 'Certificate evidence' }),
    ]));
    expect(pages).toHaveLength(6);
    expect(pages[1]!.text).toContain('Table of Contents');
    expect(pages[2]!.text).toBe('CHAPTER 1 Certificates'); // chapter page, then the saved cover
    expect(tocTarget(pages, 'Learning through practice')).toBe(4);
    expect(pages[4]!.text).toBe('Chapter 1: Certificates Seminars Attended');
    expect(tocTarget(pages, 'Certificate evidence')).toBe(6);
    expect(pages.slice(3).map(p => p.images)).toEqual([1, 0, 1]);
    expect(pages[3]!.margin).toBe(''); // a cover has no page number
    expect(pages.map((page) => page.text).join(' ')).not.toContain('No stored documents');
    await expect(generate([doc({ folderKey: 'creative-title' }), doc({ folderKey: 'creative-title' })]))
      .rejects.toMatchObject({ code: 'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS' });
    const twoPages = await PDFDocument.create();
    twoPages.addPage();
    twoPages.addPage();
    const generator = new PortfolioGeneratorService(undefined,
      portfolioMemoryStorage(new Map([['cover', Buffer.from(await twoPages.save())]])));
    await expect(generator.generateFromDocuments(
      [doc({ folderKey: 'creative-title', fileKind: 'pdf', objectKey: 'cover', title: 'Activities Compilation' })], info))
      .rejects.toMatchObject({ code: 'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS',
        message: expect.stringContaining('"Activities Compilation" in') });
  });

  it.each(['annotation', 'xfa'])('fails actionably for unsupported %s without altering uploaded bytes', async (kind) => {
    const source = await PDFDocument.create();
    const page = source.addPage();
    page.drawText('Original evidence stays intact');
    if (kind === 'xfa') {
      source.getForm().acroForm.dict.set(PDFName.of('XFA'), PDFString.of('unsupported form fixture'));
    } else {
      const annotation = source.context.obj({ Type: 'Annot', Subtype: 'Text', Rect: [20, 20, 60, 60], Contents: 'Visible annotation' });
      page.node.set(PDFName.of('Annots'), source.context.obj([source.context.register(annotation)]));
    }
    const original = Buffer.from(await source.save());
    const files = new Map([['unsupported.pdf', original]]);
    const generator = new PortfolioGeneratorService(undefined, portfolioMemoryStorage(files));
    await expect(generator.generateFromDocuments([doc({ objectKey: 'unsupported.pdf', fileKind: 'pdf' })], info))
      .rejects.toMatchObject({ code: 'PORTFOLIO_ARTIFACT_UNSUPPORTED', statusCode: 422, message: expect.stringContaining('print to PDF') });
    expect(files.get('unsupported.pdf')).toEqual(original);
  });

  it('fails explicitly for unsupported font characters instead of losing user text', async () => {
    await expect(generate([doc({ reflection: 'Preserve this: 漢字' })])).rejects.toMatchObject({ code: 'PORTFOLIO_FONT_UNSUPPORTED' });
  });

  it('wraps unbroken words and preserves paragraph boundaries', async () => {
    const pdf = await PDFDocument.create();
    const font = await pdf.embedFont(StandardFonts.Helvetica);
    const lines = wrapPortfolioText(`${'A'.repeat(300)}\n\nEND`, font);
    expect(lines.join('')).toBe(`${'A'.repeat(300)}END`);
    expect(lines).toContain('');
    expect(lines.every((line) => font.widthOfTextAtSize(line, 12) <= 432)).toBe(true);
  });

  it('enforces output pages including wrapped metadata and TOC, with an actionable failure', async () => {
    await expect(generate(Array.from({ length: 149 }, () => doc())))
      .rejects.toMatchObject({ code: 'PORTFOLIO_TOO_LARGE', message: expect.stringContaining('150 pages') });
  });
});
