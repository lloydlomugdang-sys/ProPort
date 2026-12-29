import { type PDFDocument, type PDFFont, type PDFPage, rgb } from 'pdf-lib';
import fontkit from '@pdf-lib/fontkit';
import { displayFontBytes } from './portfolio-font-assets.js';
import { PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts } from './portfolio-layout.js';

/** Opens a chapter ("CHAPTER 3" over a bold name) or one of its folders
 * ("Chapter 3: Certificates" over a light name). */
export interface ChapterPage {
  readonly level: 'chapter' | 'folder';
  readonly kicker: string;
  readonly heading: string;
  /** Section name under a typed Creative Title. */
  readonly label?: string;
}

/** Plain white page: the words sit in the middle of the text column, in points. */
export const CHAPTER_TEXT_WIDTH = 398;
const CHAPTER_TEXT_CENTER = (L.left + L.width - L.right) / 2;
const HEADING_MAX = 52, HEADING_MIN = 24;
const INK = rgb(0.17, 0.17, 0.18);

export interface DisplayFonts { readonly regular: PDFFont; readonly bold: PDFFont; readonly script: PDFFont }
export async function loadDisplayFonts(pdf: PDFDocument): Promise<DisplayFonts> {
  pdf.registerFontkit(fontkit); // an injected body-font loader may not need it
  const load = async (font: Parameters<typeof displayFontBytes>[0]) => pdf.embedFont(await displayFontBytes(font), { subset: true });
  return { regular: await load('poppins-regular'), bold: await load('poppins-bold'), script: await load('pinyon-script') };
}

const characterSets = new WeakMap<PDFFont, Set<number>>();
export function fontSupports(font: PDFFont, text: string): boolean {
  let supported = characterSets.get(font);
  if (!supported) characterSets.set(font, supported = new Set(font.getCharacterSet()));
  return [...text].every(c => /\s/.test(c) || supported.has(c.codePointAt(0)!));
}

/** The largest heading that keeps every word whole and fits four lines. */
export function fitChapterHeading(text: string, font: PDFFont): { readonly size: number; readonly lines: readonly string[] } {
  for (let size = HEADING_MAX; size > HEADING_MIN; size -= 2) {
    if (text.split(/\s+/).some(word => font.widthOfTextAtSize(word, size) > CHAPTER_TEXT_WIDTH)) continue;
    const lines = wrapPortfolioText(text, font, CHAPTER_TEXT_WIDTH, size);
    if (lines.length <= 4) return { size, lines };
  }
  return { size: HEADING_MIN, lines: wrapPortfolioText(text, font, CHAPTER_TEXT_WIDTH, HEADING_MIN) };
}

export function drawChapterPage(page: PDFPage, plan: ChapterPage, display: DisplayFonts, body: PortfolioFonts): void {
  const chapter = plan.level === 'chapter';
  // A student's own title may use characters the display face lacks.
  const pick = (text: string, bold: boolean) => {
    const font = bold ? display.bold : display.regular;
    return fontSupports(font, text) ? font : bold ? body.bold : body.regular;
  };
  const kickerFont = pick(plan.kicker, !chapter), kickerSize = chapter ? 24 : 15;
  const headingFont = pick(plan.heading, chapter), heading = fitChapterHeading(plan.heading, headingFont);
  const kicker = wrapPortfolioText(plan.kicker, kickerFont, CHAPTER_TEXT_WIDTH, kickerSize);
  const labelFont = plan.label ? pick(plan.label, false) : body.regular;
  const label = plan.label ? wrapPortfolioText(plan.label, labelFont, CHAPTER_TEXT_WIDTH, 16) : [];
  const kickerLine = kickerSize * 1.35, headingLine = heading.size * 1.02, labelLine = 22;
  const labelGap = label.length ? 16 : 0;
  const height = kicker.length * kickerLine + 8 + heading.lines.length * headingLine + labelGap + label.length * labelLine;
  let y = (L.height + height) / 2;
  const line = (text: string, font: PDFFont, size: number, advance: number) => {
    y -= advance;
    page.drawText(text, { x: CHAPTER_TEXT_CENTER - font.widthOfTextAtSize(text, size) / 2, y: y + advance * 0.27, size, font, color: INK });
  };
  for (const text of kicker) line(text, kickerFont, kickerSize, kickerLine);
  y -= 8;
  for (const text of heading.lines) line(text, headingFont, heading.size, headingLine);
  y -= labelGap;
  for (const text of label) line(text, labelFont, 16, labelLine);
}
