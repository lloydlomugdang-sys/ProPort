import { describe, expect, it } from 'vitest';
import sharp from 'sharp';
import { getDocument, OPS } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { PortfolioGeneratorService } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { generatePortfolioDocx } from '../../src/modules/portfolios/portfolio-docx.js';
import {
  LEGACY_DEFAULT_SUBTITLE, normalizeTemplateOverrides, resolveEffectiveTemplate,
  type PortfolioTemplateOverride,
} from '../../src/modules/portfolios/portfolio-template.js';
import { titlePageRows } from '../../src/modules/portfolios/portfolio-title-page.js';
import { portfolioDocument as doc, portfolioMemoryStorage, PORTFOLIO_TEST_INFO as info } from '../helpers/portfolio-fixtures.js';
import { docxParts } from '../helpers/docx-parts.js';

async function pdfPages(bytes: Buffer) {
  const task = getDocument({ data: new Uint8Array(bytes), verbosity: 0 });
  try {
    const pdf = await task.promise, pages = [];
    for (let i = 1; i <= pdf.numPages; i++) {
      const page = await pdf.getPage(i), ops = await page.getOperatorList();
      const items = (await page.getTextContent()).items.filter(x => 'str' in x);
      const content = items.filter(x => x.transform[5] >= 66 && x.transform[5] <= 726);
      const text = content.map(x => x.str).join(' ').replace(/\s+/g, ' ').trim();
      // Chapter and folder pages have background artwork, which is not evidence.
      const chapter = /^(CHAPTER \d+ |Chapter \d+: )/.test(text);
      pages.push({ text, chapter,
        margin: items.filter(x => !content.includes(x)).map(x => x.str).join(' ').replace(/\s+/g, ' ').trim(),
        images: chapter ? 0 : ops.fnArray.filter(x => x === OPS.paintImageXObject).length });
    }
    return pages;
  } finally { await task.destroy(); }
}

const png = () => sharp({ create: { width: 60, height: 80, channels: 3, background: 'green' } }).png().toBuffer();
const mixed = () => [
  doc({ categoryKey: 'curriculum-vitae', folderKey: 'curriculum-vitae', title: 'My CV', objectKey: 'img' }),
  doc({ categoryKey: 'certificates', folderKey: 'seminars', title: 'Seminar Cert', objectKey: 'img' }),
  doc({ categoryKey: 'certificates', folderKey: 'trainings', title: 'Training Cert', objectKey: 'img' }),
];

describe('a chapter page per content type', () => {
  it('opens every section and named folder on its own page, followed only by its files (PDF and DOCX)', async () => {
    const image = await png();
    const documents = mixed();
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(documents, info));
    expect(pages.map(p => p.images)).toEqual([2, 0, 0, 1, 0, 0, 1, 0, 1]);
    expect(pages.filter(p => p.chapter).map(p => p.text)).toEqual([
      'CHAPTER 1 Curriculum Vitae', 'CHAPTER 2 Certificates',
      'Chapter 2: Certificates Seminars Attended', 'Chapter 2: Certificates Trainings',
    ]);
    expect(pages[6]!.text).toBe('A. Seminars Topic: Seminar Cert');
    expect(pages[8]!.text).toBe('B. Trainings Training Cert');
    // Only content pages are numbered; nothing repeats at the top of a page.
    expect(pages.map(p => p.margin)).toEqual(['', '', '', '4', '', '', '7', '', '9']);

    const word = docxParts(await generatePortfolioDocx(documents, info, null, '', async () => image))
      .get('word/document.xml')!.toString();
    const headers = [...word.matchAll(/<w:pStyle w:val="(?:Chapter|Folder)Title"\/>.*?<w:t[^>]*>([^<]*)</g)].map(m => m[1]);
    expect(headers).toEqual(['Curriculum Vitae', 'Certificates', 'Seminars Attended', 'Trainings']);
    const at = (text: string) => word.indexOf(text);
    expect(at('Curriculum Vitae</w:t></w:r></w:p>')).toBeLessThan(at('My CV, image 1'));
    expect(at('My CV, image 1')).toBeLessThan(at('>Certificates</w:t></w:r></w:p>'));
    expect(at('>Certificates</w:t></w:r></w:p>')).toBeLessThan(at('Seminar Cert, image 1'));
  });

  it('shows a typed Creative Title as the big heading with the section name under it, and never a near-empty page', async () => {
    const image = await png();
    const titled = { ...info, creativeTitles: { certificates: 'Section Creative Title Test' } };
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(mixed(), titled));
    expect(pages[4]!.text).toBe('CHAPTER 2 Section Creative Title Test Certificates');
    const word = docxParts(await generatePortfolioDocx(mixed(), titled, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word).toMatch(/ChapterTitle"\/>.{0,300}?>Section Creative Title Test</);
    expect(word).toMatch(/ChapterLabel"\/>.{0,100}?>Certificates</);
  });

  it('still opens with the chapter page when the section has an uploaded Creative Title file, then shows that file', async () => {
    const image = await png();
    const documents = [doc({ folderKey: 'creative-title', title: 'My cover', objectKey: 'img' }), doc({ objectKey: 'img' })];
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(documents, info));
    // Title, TOC, chapter page, uploaded cover, folder page, evidence.
    expect(pages.map(p => p.images)).toEqual([2, 0, 0, 1, 0, 1]);
    expect(pages[2]!.text).toBe('CHAPTER 1 Certificates');
    const word = docxParts(await generatePortfolioDocx(documents, info, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word.indexOf('ChapterTitle"/>')).toBeGreaterThan(-1);
    expect(word.indexOf('ChapterTitle"/>')).toBeLessThan(word.indexOf('My cover, image 1'));
  });

  it('lets the student turn the chapter pages off', async () => {
    const image = await png();
    const off = { ...info, templateOverrides: normalizeTemplateOverrides({ includeSectionHeaders: false }) };
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(mixed(), off));
    expect(pages.map(p => p.images)).toEqual([2, 0, 1, 1, 1]);
    const word = docxParts(await generatePortfolioDocx(mixed(), off, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word).not.toMatch(/<w:pStyle w:val="(Chapter|Folder)Title"/);
    expect(word).toContain('A. Seminars');
  });

  it('validates the includeSectionHeaders override', () => {
    expect(resolveEffectiveTemplate().includeSectionHeaders).toBe(true);
    expect(normalizeTemplateOverrides({ includeSectionHeaders: false })).toEqual({ includeSectionHeaders: false });
    expect(() => normalizeTemplateOverrides({ includeSectionHeaders: 'no' })).toThrow('includeSectionHeaders must be a boolean.');
  });
});

describe('title page subtitle', () => {
  it('has no subtitle by default and drops a saved copy of the old "Standard Title Page" placeholder', () => {
    expect(resolveEffectiveTemplate().titlePage.subtitle).toBe('');
    const saved: PortfolioTemplateOverride = { titlePage: { subtitle: LEGACY_DEFAULT_SUBTITLE, title: 'ACADEMIC PORTFOLIO' } };
    const rows = titlePageRows(info, resolveEffectiveTemplate(undefined, saved).titlePage).map(row => row.text);
    expect(rows).not.toContain(LEGACY_DEFAULT_SUBTITLE);
    expect(rows[rows.indexOf('ACADEMIC PORTFOLIO') + 1]).toBe('by');
    const custom: PortfolioTemplateOverride = { titlePage: { subtitle: 'Bachelor of Science in IT' } };
    expect(resolveEffectiveTemplate(undefined, custom).titlePage.subtitle).toBe('Bachelor of Science in IT');
  });
});

describe('DOCX evidence images', () => {
  it('includes large phone photos above the old 25 megapixel limit', async () => {
    const photo = await sharp({ create: { width: 6400, height: 4800, channels: 3, background: 'white' } }).jpeg().toBuffer();
    const documents = [doc({ title: 'Phone photo', objectKey: 'photo', mimeType: 'image/jpeg', extension: 'jpg' })];
    const parts = docxParts(await generatePortfolioDocx(documents, info, null, '', async () => photo));
    expect(parts.get('word/document.xml')!.toString()).toContain('Phone photo, image 1');
  }, 60_000);

  it('names the file that cannot be read', async () => {
    const broken = Buffer.from('not really an image');
    await expect(generatePortfolioDocx([doc({ title: 'Blurry Seminar Cert' })], info, null, '', async () => broken))
      .rejects.toMatchObject({ code: 'PORTFOLIO_ARTIFACT_CORRUPT', message: expect.stringContaining('"Blurry Seminar Cert"') });
  });
});
