import { describe, expect, it } from 'vitest';
import sharp from 'sharp';
import { getDocument, OPS } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { PortfolioGeneratorService } from '../../src/modules/portfolios/portfolio-generator.service.js';
import { generatePortfolioDocx } from '../../src/modules/portfolios/portfolio-docx.js';
import {
  LEGACY_DEFAULT_SUBTITLE, normalizeTemplateOverrides, resolveEffectiveTemplate,
  type PortfolioTemplateOverride,
} from '../../src/modules/portfolios/portfolio-template.js';
import { titlePageContent } from '../../src/modules/portfolios/portfolio-title-page.js';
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
      pages.push({ text: content.map(x => x.str).join(' ').replace(/\s+/g, ' ').trim(),
        margin: items.filter(x => !content.includes(x)).map(x => x.str).join(' ').replace(/\s+/g, ' ').trim(),
        images: ops.fnArray.filter(x => x === OPS.paintImageXObject).length });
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

describe('a header page per content type', () => {
  it('opens every section on its own header page, followed only by that section\'s files (PDF and DOCX)', async () => {
    const image = await png();
    const documents = mixed();
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(documents, info));
    // Title, TOC, CV header, CV, Certificates header, two certificates.
    expect(pages.map(p => p.images)).toEqual([2, 0, 0, 1, 0, 1, 1]);
    expect(pages[2]!.text).toBe('Curriculum Vitae');
    expect(pages[4]!.text).toBe('Certificates');
    // Header pages carry only the footer; evidence pages also get a running head.
    expect(pages[2]!.margin).toBe('ACADEMIC PORTFOLIO Page 3');
    expect(pages[3]!.margin).toBe(`Curriculum Vitae ${info.fullName} ACADEMIC PORTFOLIO Page 4`);
    expect(pages[5]!.margin).toBe(`Certificates · Seminars (Onsite) ${info.fullName} ACADEMIC PORTFOLIO Page 6`);
    expect(pages[0]!.margin).toBe(''); // no page number on the title page

    const word = docxParts(await generatePortfolioDocx(documents, info, null, '', async () => image))
      .get('word/document.xml')!.toString();
    const headers = [...word.matchAll(/<w:pStyle w:val="SectionHeader"\/><\/w:pPr><w:r><w:t[^>]*>([^<]*)</g)].map(m => m[1]);
    expect(headers).toEqual(['Curriculum Vitae', 'Certificates']);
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
    expect(pages[4]!.text).toBe('Section Creative Title Test Certificates');
    const word = docxParts(await generatePortfolioDocx(mixed(), titled, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word).toMatch(/SectionHeader"\/><\/w:pPr><w:r><w:t[^>]*>Section Creative Title Test</);
    expect(word).toMatch(/SectionLabel"\/><\/w:pPr><w:r><w:t[^>]*>Certificates</);
  });

  it('still opens with the header page when the section has an uploaded Creative Title file, then shows that file', async () => {
    const image = await png();
    const documents = [doc({ folderKey: 'creative-title', title: 'My cover', objectKey: 'img' }), doc({ objectKey: 'img' })];
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(documents, info));
    // Title, TOC, Certificates header, uploaded cover, evidence.
    expect(pages.map(p => p.images)).toEqual([2, 0, 0, 1, 1]);
    expect(pages[2]!.text).toBe('Certificates');
    const word = docxParts(await generatePortfolioDocx(documents, info, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word.indexOf('SectionHeader"/>')).toBeGreaterThan(-1);
    expect(word.indexOf('SectionHeader"/>')).toBeLessThan(word.indexOf('My cover, image 1'));
  });

  it('lets the student turn section headers off, which restores the old layout', async () => {
    const image = await png();
    const off = { ...info, templateOverrides: normalizeTemplateOverrides({ includeSectionHeaders: false }) };
    const pages = await pdfPages(await new PortfolioGeneratorService(undefined, portfolioMemoryStorage(new Map([['img', image]])))
      .generateFromDocuments(mixed(), off));
    expect(pages.map(p => p.images)).toEqual([2, 0, 1, 1, 1]);
    const word = docxParts(await generatePortfolioDocx(mixed(), off, null, '', async () => image)).get('word/document.xml')!.toString();
    expect(word).not.toContain('SectionHeader"/>');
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
    expect(titlePageContent(info, resolveEffectiveTemplate(undefined, saved).titlePage).subtitle).toBe('');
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
