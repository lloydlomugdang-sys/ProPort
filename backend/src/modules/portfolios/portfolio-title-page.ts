import { readFile } from 'node:fs/promises';
import { type PDFDocument, type PDFImage, type PDFPage, rgb } from 'pdf-lib';
import sharp from 'sharp';
import { AppError } from '../../common/errors/app-error.js';
import type { PortfolioExportInfo } from './portfolio-generator.service.js';
import { PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts, type TextLine } from './portfolio-layout.js';
import { DEFAULT_TITLE_PAGE, type TitlePageFormat } from './portfolio-template.js';

// Symmetric about the physical page center, within both existing print margins.
const SIDE = Math.max(L.left, L.right);
const WIDTH = L.width - 2 * SIDE;
const CENTER = L.width / 2;
const SEAL_SIZE = 60;
const GAP = 12;

export interface StandardTitlePagePlan {
  readonly kind: 'title';
  readonly lines: readonly TextLine[];
  readonly top: number;
  readonly header?: {
    readonly seal: PDFImage | null;
    readonly lines: readonly TextLine[];
    readonly height: number;
    readonly dividerY: number;
  };
}

export interface TitlePageContent {
  readonly title: string;
  /** Empty when the student removed the subtitle. */
  readonly subtitle: string;
  readonly fields: readonly { readonly label: string; readonly value: string }[];
}

/** Branding is isolated here. No inferred college, description, or thesis facts.
 * Labels, order and visibility follow the student's title-page format. */
export function titlePageContent(info: PortfolioExportInfo, format: TitlePageFormat = DEFAULT_TITLE_PAGE): TitlePageContent {
  const values = {
    fullName: info.fullName, yearAndSection: info.yearAndSection, schedule: info.schedule,
    instructorName: info.instructorName, course: info.course ?? '', courseCode: info.courseCode ?? '',
    semesterAndYear: info.semesterAndYear ?? '',
  };
  return {
    title: format.title, subtitle: format.subtitle,
    fields: format.fields.filter(f => f.enabled).map(f => ({ label: f.label, value: values[f.key] })),
  };
}

/** Flat line list: title, subtitle, a blank, the first field, a blank, then the rest. */
export function standardTitlePage(info: PortfolioExportInfo, format: TitlePageFormat = DEFAULT_TITLE_PAGE): readonly string[] {
  const content = titlePageContent(info, format);
  const [first, ...rest] = content.fields;
  return [
    content.title, ...(content.subtitle ? [content.subtitle] : []), '',
    ...(first ? [first.label, first.value, ''] : []),
    ...rest.flatMap(f => [f.label, f.value]),
  ];
}

export async function officialNeuSealPng(): Promise<Buffer> {
  const asset = await readFile(new URL('../../../../assets/images/neu_seal.webp', import.meta.url))
    .catch(() => readFile(new URL('../../../../../assets/images/neu_seal.webp', import.meta.url)));
  return sharp(asset).png().toBuffer();
}

export async function planStandardTitlePages(
  pdf: PDFDocument, info: PortfolioExportInfo, fonts: PortfolioFonts, program: string,
  format: TitlePageFormat = DEFAULT_TITLE_PAGE,
): Promise<StandardTitlePagePlan[]> {
  const lines = (text: string, bold = false, width = WIDTH): TextLine[] =>
    wrapPortfolioText(text, bold ? fonts.bold : fonts.regular, width, fonts.size).map((text) => ({ text, bold, indent: 0 }));
  // Exact official-site asset, no recoloring/cropping/redrawing. pdf-lib needs
  // PNG rather than WebP; lossless conversion happens only in memory.
  const seal = format.showSeal ? await pdf.embedPng(await officialNeuSealPng()) : null;
  const headerWidth = seal ? WIDTH - 2 * (SEAL_SIZE + GAP) : WIDTH;
  const showProgram = format.showProgram && program.trim();
  const headerLines = [
    ...lines(format.institution, true, headerWidth),
    ...(showProgram ? lines(program.trim(), false, headerWidth) : []),
  ];
  const height = Math.max(seal ? SEAL_SIZE : 0, headerLines.length * fonts.lineHeight);
  const dividerY = L.height - L.top - height - 18;
  // Same order as standardTitlePage(), with a role per line for styling.
  const titlePage = titlePageContent(info, format);
  const titleSize = titlePageTitleSize(fonts);
  const roled = (text: string, role: NonNullable<TextLine['role']>): TextLine[] =>
    wrapPortfolioText(text, role === 'label' ? fonts.regular : fonts.bold, WIDTH, role === 'title' ? titleSize : fonts.size)
      .map(line => ({ text: line, bold: role !== 'label', indent: 0, role, ...(role === 'title' ? { size: titleSize } : {}) }));
  const blank: TextLine = { text: '', bold: false, indent: 0 };
  const [first, ...rest] = titlePage.fields;
  const content: TextLine[] = [
    ...roled(titlePage.title, 'title'),
    ...(titlePage.subtitle ? roled(titlePage.subtitle, 'subtitle') : []), blank,
    ...(first ? [...roled(first.label, 'label'), ...roled(first.value, 'value'), blank] : []),
    ...rest.flatMap(f => [...roled(f.label, 'label'), ...roled(f.value, 'value')]),
  ];
  const pages: StandardTitlePagePlan[] = [];
  for (let start = 0; start < content.length;) {
    const first = pages.length === 0;
    const top = first ? dividerY - 24 : L.height - L.top;
    const capacity = Math.floor((top - L.bottom) / fonts.lineHeight) - 1;
    if (capacity < 1) throw new AppError(413, 'PORTFOLIO_TOO_LARGE',
      'The title-page header is too long. Shorten the program in your profile and retry.');
    const end = Math.min(start + capacity, content.length);
    pages.push({ kind: 'title', lines: content.slice(start, end), top,
      ...(first ? { header: { seal, lines: headerLines, height, dividerY } } : {}),
    });
    start = end;
  }
  return pages;
}

/** The title is larger than body text but always fits its line slot, so a
 * student's single or 1.5 spacing never makes it overlap the next line. */
export function titlePageTitleSize(fonts: Pick<PortfolioFonts, 'size' | 'lineHeight'>): number {
  return Math.max(fonts.size, Math.min(fonts.size * 1.75, fonts.lineHeight * 0.875));
}

const NAVY = rgb(0.086, 0.376, 0.533);
const GOLD = rgb(0.831, 0.635, 0.298);
const MUTED = rgb(0.35, 0.35, 0.35);

export function drawStandardTitlePage(page: PDFPage, plan: StandardTitlePagePlan, fonts: PortfolioFonts): void {
  const centered = (lines: readonly TextLine[], top: number, body = false) => lines.forEach((line, index) => {
    const font = line.bold ? fonts.bold : fonts.regular;
    const size = line.size ?? fonts.size;
    const y = top - fonts.size - index * fonts.lineHeight;
    page.drawText(line.text, { x: CENTER - font.widthOfTextAtSize(line.text, size) / 2, y, size, font,
      color: !body ? rgb(0, 0, 0) : line.role === 'title' || line.role === 'subtitle' ? NAVY
        : line.role === 'label' ? MUTED : line.role === 'value' ? rgb(0, 0, 0) : line.bold ? NAVY : rgb(0, 0, 0) });
    // Short gold rule in the blank line that follows the title block.
    const next = lines[index + 1];
    if (body && (line.role === 'title' || line.role === 'subtitle') && next && !next.role) {
      const ruleY = y - fonts.lineHeight / 2;
      page.drawLine({ start: { x: CENTER - 36, y: ruleY }, end: { x: CENTER + 36, y: ruleY }, thickness: 1.5, color: GOLD });
    }
  });
  const header = plan.header;
  if (header) {
    if (header.seal) {
      const size = header.seal.scaleToFit(SEAL_SIZE, SEAL_SIZE);
      const y = L.height - L.top - (header.height + size.height) / 2;
      const inset = (SEAL_SIZE - size.width) / 2;
      for (const x of [SIDE + inset, L.width - SIDE - SEAL_SIZE + inset]) {
        page.drawImage(header.seal, { x, y, ...size });
      }
    }
    centered(header.lines, L.height - L.top - (header.height - header.lines.length * fonts.lineHeight) / 2);
    page.drawLine({ start: { x: SIDE, y: header.dividerY }, end: { x: L.width - SIDE, y: header.dividerY },
      thickness: 2, color: rgb(0, 0, 0) });
  }
  centered(plan.lines, plan.top, true);
}
