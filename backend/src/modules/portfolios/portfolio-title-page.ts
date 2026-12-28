import { readFile } from 'node:fs/promises';
import { type PDFDocument, type PDFFont, type PDFImage, type PDFPage, rgb } from 'pdf-lib';
import sharp from 'sharp';
import type { PortfolioExportInfo } from './portfolio-generator.service.js';
import { fontSupports, type DisplayFonts } from './portfolio-chapter-page.js';
import { CONTENT_WIDTH, PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts } from './portfolio-layout.js';
import { DEFAULT_TITLE_PAGE, type TitlePageFieldKey, type TitlePageFormat } from './portfolio-template.js';

const CENTER = L.left + CONTENT_WIDTH / 2;
export const SEAL_SIZE = 60;
const SEAL_GAP = 12;
export const HEADER_TEXT_WIDTH = CONTENT_WIDTH - 2 * (SEAL_SIZE + SEAL_GAP);
/** Script school name, in points. */
export const INSTITUTION_SIZE = 22;
/** Lines are this much taller than their type. */
export const TITLE_LEADING = 1.17;

/** One centered line of the title page. `gap` is the space above it. Sizes are
 * for 12pt body text and scale with the student's font size. */
export interface TitleRow {
  readonly text: string;
  readonly size: number;
  readonly bold: boolean;
  readonly gap: number;
}

const COURSE_KEYS: ReadonlySet<TitlePageFieldKey> = new Set(['course', 'courseCode', 'semesterAndYear']);
const defaultLabels = new Map(DEFAULT_TITLE_PAGE.fields.map(f => [f.key, f.label]));
const VALUE_STYLE: Readonly<Record<TitlePageFieldKey, { readonly size: number; readonly bold: boolean; readonly gap: number }>> = {
  course: { size: 24, bold: true, gap: 0 }, courseCode: { size: 18, bold: true, gap: 4 },
  semesterAndYear: { size: 18, bold: true, gap: 56 },
  fullName: { size: 16, bold: false, gap: 2 }, yearAndSection: { size: 16, bold: false, gap: 2 },
  schedule: { size: 16, bold: false, gap: 2 }, instructorName: { size: 17, bold: true, gap: 2 },
};

/** The page's wording, top to bottom: the course block, the title, then "by"
 * the student and "Presented to" the instructor. Follows the student's order,
 * labels and visibility. A label the student did not reword is not printed;
 * a reworded one is, above its value. Nothing is invented for blank details. */
export function titlePageRows(info: PortfolioExportInfo, format: TitlePageFormat = DEFAULT_TITLE_PAGE): readonly TitleRow[] {
  const values: Readonly<Record<TitlePageFieldKey, string>> = {
    fullName: info.fullName, yearAndSection: info.yearAndSection, schedule: info.schedule,
    instructorName: info.instructorName, course: info.course ?? '', courseCode: info.courseCode ?? '',
    semesterAndYear: info.semesterAndYear ?? '',
  };
  const fields = format.fields.filter(f => f.enabled && values[f.key].trim());
  const reworded = (field: (typeof fields)[number]) => field.label !== defaultLabels.get(field.key);
  const small = (text: string, gap: number): TitleRow => ({ text, size: 12, bold: false, gap });
  const fieldRows = (field: (typeof fields)[number], first: boolean, next?: (typeof fields)[number]): TitleRow[] => {
    const style = VALUE_STYLE[field.key];
    let text = values[field.key].trim();
    if (field.key === 'fullName' || field.key === 'course') text = text.toUpperCase();
    // "4BSCS-1 (Monday 1:00 PM - 2:30 PM)" on one line, unless either was reworded.
    if (field.key === 'yearAndSection' && next?.key === 'schedule' && !reworded(field) && !reworded(next)) {
      text = `${text} (${values.schedule.trim()})`;
    }
    const value = (gap: number): TitleRow => ({ text, size: style.size, bold: style.bold, gap });
    if (reworded(field)) return [small(field.label, first ? 0 : 14), value(2)];
    if (field.key === 'fullName') return [{ ...small('by', first ? 0 : 14), size: 14 }, value(2)];
    if (field.key === 'instructorName') return [small('Presented to', first ? 0 : 44), value(2), { text: 'Instructor', size: 16, bold: true, gap: 2 }];
    return [value(first ? 0 : style.gap)];
  };
  const block = (group: typeof fields, gap: number): TitleRow[] => {
    const rows: TitleRow[] = [];
    for (let i = 0; i < group.length; i++) {
      const field = group[i]!, next = group[i + 1];
      rows.push(...fieldRows(field, i === 0, next));
      if (field.key === 'yearAndSection' && next?.key === 'schedule' && !reworded(field) && !reworded(next)) i++;
    }
    return rows.map((row, i) => i === 0 ? { ...row, gap } : row);
  };
  // Course details the student kept in front open the page; the title follows.
  let split = 0;
  while (split < fields.length && COURSE_KEYS.has(fields[split]!.key)) split++;
  return [
    ...block(fields.slice(0, split), 80),
    { text: format.title, size: 24, bold: true, gap: 80 },
    ...(format.subtitle ? [{ text: format.subtitle, size: 14, bold: false, gap: 4 }] : []),
    ...block(fields.slice(split), 24),
  ];
}

export async function officialNeuSealPng(): Promise<Buffer> {
  const asset = await readFile(new URL('../../../../assets/images/neu_seal.webp', import.meta.url))
    .catch(() => readFile(new URL('../../../../../assets/images/neu_seal.webp', import.meta.url)));
  return sharp(asset).png().toBuffer();
}

/** A script face is only readable in mixed case. */
export const usesScript = (institution: string): boolean => institution !== institution.toUpperCase();

interface PlacedLine { readonly text: string; readonly font: PDFFont; readonly size: number; readonly baseline: number }
export interface StandardTitlePagePlan {
  readonly kind: 'title';
  readonly lines: readonly PlacedLine[];
  readonly seal: PDFImage | null;
  /** Bottom edge of both seals. */
  readonly sealY: number;
  /** How much of each row's gap is left after long details used some up. */
  readonly squeeze: number;
}

export async function planStandardTitlePages(
  pdf: PDFDocument, info: PortfolioExportInfo, fonts: PortfolioFonts, display: DisplayFonts, program: string,
  format: TitlePageFormat = DEFAULT_TITLE_PAGE,
): Promise<StandardTitlePagePlan[]> {
  // Exact official-site asset, no recoloring/cropping/redrawing. pdf-lib needs
  // PNG rather than WebP; lossless conversion happens only in memory.
  const seal = format.showSeal ? await pdf.embedPng(await officialNeuSealPng()) : null;
  const headerWidth = seal ? HEADER_TEXT_WIDTH : CONTENT_WIDTH;
  const script = usesScript(format.institution) && fontSupports(display.script, format.institution);
  const header = [
    ...wrapPortfolioText(format.institution, script ? display.script : fonts.bold, headerWidth, script ? INSTITUTION_SIZE : 14)
      .map(text => ({ text, font: script ? display.script : fonts.bold, size: script ? INSTITUTION_SIZE : 14 })),
    ...(format.showProgram && program.trim() ? wrapPortfolioText(program.trim(), fonts.regular, headerWidth, fonts.size)
      .map(text => ({ text, font: fonts.regular, size: fonts.size })) : []),
  ];
  const headerTextHeight = header.reduce((sum, line) => sum + line.size * TITLE_LEADING, 0);
  const headerHeight = Math.max(seal ? SEAL_SIZE : 0, headerTextHeight);
  const top = L.height - L.top;
  let y = top - (headerHeight - headerTextHeight) / 2;
  const placedHeader = header.map((line): PlacedLine => {
    y -= line.size * TITLE_LEADING;
    return { ...line, baseline: y + line.size * 0.25 };
  });

  const scale = fonts.size / 12;
  const rows = titlePageRows(info, format).flatMap(row => {
    const font = row.bold ? fonts.bold : fonts.regular, size = row.size * scale;
    return wrapPortfolioText(row.text, font, CONTENT_WIDTH, size).map((text, i) => ({ text, font, size, gap: i ? 0 : row.gap }));
  });
  // Long details first use up the open space between blocks, then a second page.
  const text = rows.reduce((sum, row) => sum + row.size * TITLE_LEADING, 0);
  const gaps = rows.reduce((sum, row) => sum + row.gap, 0);
  const free = top - headerHeight - L.bottom - text;
  const squeeze = Math.max(0.15, Math.min(1, free / gaps));
  const pages: StandardTitlePagePlan[] = [];
  let lines: PlacedLine[] = placedHeader;
  y = top - headerHeight;
  const finish = () => pages.push({ kind: 'title', lines, seal: pages.length ? null : seal, sealY: top - (headerHeight + SEAL_SIZE) / 2, squeeze });
  for (const row of rows) {
    const height = row.size * TITLE_LEADING;
    y -= row.gap * squeeze;
    if (y - height < L.bottom - 0.01) { finish(); lines = []; y = top; }
    y -= height;
    lines.push({ text: row.text, font: row.font, size: row.size, baseline: y + row.size * 0.25 });
  }
  finish();
  return pages;
}

export function drawStandardTitlePage(page: PDFPage, plan: StandardTitlePagePlan): void {
  if (plan.seal) {
    const size = plan.seal.scaleToFit(SEAL_SIZE, SEAL_SIZE);
    const inset = (SEAL_SIZE - size.width) / 2;
    for (const x of [L.left + inset, L.width - L.right - SEAL_SIZE + inset]) page.drawImage(plan.seal, { x, y: plan.sealY, ...size });
  }
  for (const line of plan.lines) {
    page.drawText(line.text, { x: CENTER - line.font.widthOfTextAtSize(line.text, line.size) / 2, y: line.baseline,
      size: line.size, font: line.font, color: rgb(0, 0, 0) });
  }
}
