import { describe, expect, it, vi } from 'vitest';
import { PDFDocument, PDFName, rgb, StandardFonts } from 'pdf-lib';
import sharp from 'sharp';
import { readFile } from 'node:fs/promises';
import { generatePortfolioDocx } from '../../src/modules/portfolios/portfolio-docx.js';
import { officialNeuSealPng, titlePageRows } from '../../src/modules/portfolios/portfolio-title-page.js';
import { OFFICIAL_COLLEGE_REPORT, OFFICIAL_QUESTIONS } from '../../src/modules/college-report/college-report.template.js';
import type { OfficialReportView } from '../../src/modules/college-report/college-report.service.js';
import { xml } from '../../src/modules/portfolios/docx-package.js';
import { portfolioDocument, PORTFOLIO_TEST_INFO } from '../helpers/portfolio-fixtures.js';
import { docxMedia, docxParts } from '../helpers/docx-parts.js';

const report: OfficialReportView = { questionnaireVersion: 2, updatedAt: new Date().toISOString(),
  essay: 'My saved objectives & reflection.', answers: OFFICIAL_QUESTIONS.map((q) => ({ questionKey: q.key,
    value: q.key === 's01-q01' ? 'often' : q.key === 's09-q01' ? 'My own written answer.' : null })) };

describe('editable evidence portfolio DOCX', () => {
  it('has matching NEU seals, dynamic program, all title details, Letter margins and editable questionnaire wording/answers', async () => {
    const bytes = await generatePortfolioDocx([], PORTFOLIO_TEST_INFO, report, 'BS Information Technology', async () => Buffer.alloc(0));
    const parts = docxParts(bytes), body = parts.get('word/document.xml')!.toString();
    expect(parts.get('word/media/image1.png')).toEqual(await officialNeuSealPng());
    expect(body.match(/r:embed="image1"/g)).toHaveLength(2);
    expect(body.match(/wp:extent cx="762000" cy="762000"/g)).toHaveLength(2);
    expect(body).toContain('New Era University');
    expect(body).toContain('BS Information Technology');
    expect(body).not.toMatch(/Architecture|metadata outline|ownerId|objectKey|accessToken/);
    for (const row of titlePageRows(PORTFOLIO_TEST_INFO)) expect(body).toContain(`>${xml(row.text)}</w:t>`);
    expect(body).toContain('<w:pgSz w:w="12240" w:h="15840"/>');
    expect(body).toContain('w:left="2160"');
    expect(parts.get('word/styles.xml')!.toString()).toContain('w:ascii="Arimo"');
    const fontTable = parts.get('word/fontTable.xml')!.toString();
    for (const weight of ['Regular', 'Bold']) {
      const key = new RegExp(`<w:embed${weight} r:id="${weight.toLowerCase()}" w:fontKey="\\{([^}]+)\\}"`).exec(fontTable)![1]!;
      const mask = Buffer.from(key.replaceAll('-', ''), 'hex').reverse();
      const data = Buffer.from(parts.get(`word/fonts/${weight.toLowerCase()}.odttf`)!);
      for (let i = 0; i < 32; i++) data[i] = data[i]! ^ mask[i % 16]!;
      expect(data).toEqual(await readFile(new URL(`../../assets/fonts/Arimo-${weight}.ttf`, import.meta.url)));
    }
    for (const name of ['Poppins', 'Pinyon Script']) expect(fontTable).toContain(`w:name="${name}"`); // chapter pages and school name
    expect(body).toContain('Table of Contents');
    expect(body).toContain('w:anchor="entry0"');
    expect(body).toContain('PAGEREF entry0');
    expect(OFFICIAL_COLLEGE_REPORT.sections).toHaveLength(10);
    expect(OFFICIAL_QUESTIONS).toHaveLength(62);
    let previous = -1;
    for (const s of OFFICIAL_COLLEGE_REPORT.sections) {
      const pos = body.indexOf(`>${xml(s.prompt)}</w:t>`);
      expect(body).toContain(`>${xml(s.label)}</w:t>`);
      expect(pos).toBeGreaterThan(previous); previous = pos;
      for (const q of s.questions) expect(body).toContain(xml(q.text));
      for (const o of s.options) expect(body).toContain(xml(o.label));
    }
    expect(body.match(/<w:tblHeader\/>/g)).toHaveLength(8);
    expect(body.match(/<w:t xml:space="preserve">\/<\/w:t>/g)).toHaveLength(1);
    const firstRow = body.split('Asked questions in class')[1]!.split('</w:tr>')[0]!;
    const cells = firstRow.split('</w:tc>');
    expect(cells[1]).not.toContain('>/<'); // Very Often unselected
    expect(cells[2]).toContain('>/<'); // saved Often, aligned to its column
    expect(cells[3]).not.toContain('>/<');
    expect(body.match(/>Unanswered</g)).toHaveLength(1); // only written response 10
    expect(body).toContain('My own written answer.');
    expect(body).toContain('My saved objectives &amp; reflection.');
  });

  it('embeds real uploaded images and PDF pages in order, with editable reflections and official section order', async () => {
    const png = await sharp({ create: { width: 100, height: 80, channels: 3, background: 'green' } }).png().toBuffer();
    const pdf = await PDFDocument.create();
    for (const color of [rgb(1, 0, 0), rgb(0, 0, 1)]) {
      pdf.addPage([120, 160]).drawRectangle({ x: 0, y: 0, width: 120, height: 160, color });
    }
    const docs = [
      portfolioDocument({ title: 'Creative Art', folderKey: 'creative-title', objectKey: 'green' }),
      portfolioDocument({ title: 'CV Source', categoryKey: 'curriculum-vitae', folderKey: 'curriculum-vitae', objectKey: 'green' }),
      portfolioDocument({ title: 'TOR Source', categoryKey: 'scholastic-record', folderKey: 'unofficial-tor-with-reflections', objectKey: 'pdf', fileKind: 'pdf', reflection: 'My editable TOR reflection.' }),
      portfolioDocument({ title: 'Certificate Source', objectKey: 'green' }),
      portfolioDocument({ title: 'Accomplishment Source', categoryKey: 'accomplishments', folderKey: 'research', objectKey: 'green' }),
      portfolioDocument({ title: 'Achievement Source', categoryKey: 'other-achievements', folderKey: 'other-achievements', objectKey: 'green' }),
    ];
    const source = Buffer.from(await pdf.save());
    const parts = docxParts(await generatePortfolioDocx(docs.reverse(), PORTFOLIO_TEST_INFO, report, '', async (key) => key === 'pdf' ? source : png));
    const body = parts.get('word/document.xml')!.toString();
    const texts = (style: string) => [...body.matchAll(new RegExp(`<w:pStyle w:val="${style}"/>.*?<w:t[^>]*>(.*?)</w:t>`, 'gs'))].map((m) => m[1]);
    expect(texts('ChapterTitle')).toEqual(['Curriculum Vitae', 'Scholastic Record', 'Certificates', 'Accomplishments', 'Other Achievements', 'College Report']);
    expect(texts('FolderTitle')).toEqual(['Seminars Attended', 'Research']);
    expect(texts('Heading1')).toEqual(['A. Seminars', 'A. Research']);
    expect(texts('Contents1')).toEqual(['Chapter 1: Curriculum Vitae', 'Chapter 2: Scholastic Record', 'Chapter 3: Certificates',
      'Chapter 4: Accomplishments', 'Chapter 5: Other Achievements', 'Chapter 6: College Report']);
    expect(texts('Contents2')).toEqual(['Unofficial TOR - Bachelor&apos;s Degree with Reflection', 'Seminars', 'Research']);
    expect(texts('Contents3')).toEqual(['CV Source', 'TOR Source', 'Creative Art', 'Certificate Source', 'Accomplishment Source', 'Achievement Source']);
    expect(body.indexOf('Creative Art, image 1')).toBeGreaterThan(body.indexOf('TOR Source, PDF page 2 of 2'));
    expect(body.indexOf('Creative Art, image 1')).toBeLessThan(body.indexOf('Certificate Source, image 1'));
    expect(body).toContain('My editable TOR reflection.');
    expect(body.indexOf('TOR Source, PDF page 1 of 2')).toBeLessThan(body.indexOf('TOR Source, PDF page 2 of 2'));
    const media = [...parts].filter(([name]) => name.startsWith('word/media/'));
    expect(media).toHaveLength(9); // seal, cover artwork, five uploaded images, two PDF pages
    const green = await sharp(docxMedia(parts, 'CV Source, image 1')).stats();
    expect(green.channels[1]!.mean).toBeGreaterThan(100);
    expect(green.channels[0]!.mean).toBe(0);
    const red = await sharp(docxMedia(parts, 'TOR Source, PDF page 1 of 2')).stats();
    const blue = await sharp(docxMedia(parts, 'TOR Source, PDF page 2 of 2')).stats();
    expect(red.channels[0]!.mean).toBeGreaterThan(250);
    expect(red.channels[2]!.mean).toBeLessThan(1);
    expect(blue.channels[2]!.mean).toBeGreaterThan(250);
    expect(blue.channels[0]!.mean).toBeLessThan(1);
  });

  it('renders visible entered form content instead of silently losing it', async () => {
    const source = await PDFDocument.create();
    const page = source.addPage([300, 200]);
    const field = source.getForm().createTextField('student');
    field.addToPage(page, { x: 20, y: 60, width: 260, height: 50, borderWidth: 0 });
    field.setText('SAVED FORM VALUE');
    source.getForm().updateFieldAppearances(await source.embedFont(StandardFonts.Helvetica));
    const bytes = Buffer.from(await source.save());
    const parts = docxParts(await generatePortfolioDocx([portfolioDocument({ fileKind: 'pdf' })], PORTFOLIO_TEST_INFO, null, '', async () => bytes));
    const pixels = await sharp(docxMedia(parts, 'Test seminar, PDF page 1 of 1')).removeAlpha().raw().toBuffer();
    expect([...pixels].filter((p) => p < 100).length).toBeGreaterThan(100);
  });

  it('rejects corrupt and unsupported evidence rather than returning a successful partial export', async () => {
    for (const fileKind of ['pdf', 'image', 'docx'] as const) {
      await expect(generatePortfolioDocx([portfolioDocument({ fileKind })], PORTFOLIO_TEST_INFO, null, '',
        async () => Buffer.from('broken evidence'))).rejects.toMatchObject({ statusCode: 422 });
    }
  });

  it('converts tall scans quickly and keeps each page small enough to share', async () => {
    // pdf.js before 6.4.299 took time that grew with the square of a picture's
    // height, so scanned PDFs ran out of time on a small server.
    const noise = await sharp({ create: { width: 425, height: 1650, channels: 3, background: 'white', noise: { type: 'gaussian', mean: 200, sigma: 25 } } }).png().toBuffer();
    const scan = await sharp(noise).resize(1700, 6600).jpeg({ quality: 85 }).toBuffer();
    const pdf = await PDFDocument.create();
    pdf.addPage([612, 792]).drawImage(await pdf.embedJpg(scan), { x: 0, y: 0, width: 612, height: 792 });
    const source = Buffer.from(await pdf.save());
    let raster = 0;
    const parts = docxParts(await generatePortfolioDocx([portfolioDocument({ title: 'Scan', fileKind: 'pdf' })], PORTFOLIO_TEST_INFO, null, '',
      async () => source, (stage, ms) => { if (stage === 'pdf-raster') raster += ms; }));
    expect(raster).toBeLessThan(3_000);
    const page = docxMedia(parts, 'Scan, PDF page 1 of 1');
    expect((await sharp(page).metadata()).format).toBe('jpeg');
    expect(page.length).toBeLessThan(1_000_000);
  }, 60_000);

  it('keeps the rest of a page when one picture or font in the PDF is missing, as PDF viewers do', async () => {
    const pdf = await PDFDocument.create();
    const page = pdf.addPage([200, 200]);
    page.node.set(PDFName.of('Contents'), pdf.context.register(pdf.context.stream(
      '0 0 0 rg 20 20 100 100 re f BT /MissingFont 12 Tf 20 150 Td (x) Tj ET /MissingPicture Do')));
    const source = Buffer.from(await pdf.save());
    const parts = docxParts(await generatePortfolioDocx([portfolioDocument({ title: 'Partly damaged', fileKind: 'pdf' })], PORTFOLIO_TEST_INFO, null, '', async () => source));
    const { channels } = await sharp(docxMedia(parts, 'Partly damaged, PDF page 1 of 1')).stats();
    expect(channels[0]!.min).toBeLessThan(20);
  });

  it('says a PDF took too long instead of calling the file unreadable', async () => {
    const pdf = await PDFDocument.create();
    pdf.addPage([200, 200]);
    const source = Buffer.from(await pdf.save());
    const now = Date.now();
    const clock = vi.spyOn(Date, 'now').mockReturnValue(now);
    try {
      await expect(generatePortfolioDocx([portfolioDocument({ title: 'Long file', fileKind: 'pdf' })], PORTFOLIO_TEST_INFO, null, '', async () => {
        clock.mockReturnValue(now + 90_000);
        return source;
      })).rejects.toMatchObject({ code: 'PORTFOLIO_EXPORT_TIMEOUT', message: expect.stringContaining('"Long file"') });
    } finally { clock.mockRestore(); }
  });
});
