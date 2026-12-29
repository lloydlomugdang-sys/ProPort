import { degrees, rgb, type PDFEmbeddedPage, type PDFFont, type PDFImage, type PDFPage } from 'pdf-lib';
import { CONTENT_WIDTH, PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts } from './portfolio-layout.js';

export type Artifact =
  | { readonly kind: 'image'; readonly image: PDFImage }
  | { readonly kind: 'pdf'; readonly page: PDFEmbeddedPage; readonly rotation: number };
interface Box { readonly x: number; readonly y: number; readonly width: number; readonly height: number }
type FlowItem =
  | { readonly kind: 'text'; readonly text: string; readonly x: number; readonly y: number; readonly size: number; readonly font: PDFFont }
  | { readonly kind: 'artifact'; readonly artifact: Artifact; readonly box: Box };
export type FlowPage = readonly FlowItem[];

/** Size as seen by the reader, after the source page's rotation. */
export function artifactSize(artifact: Artifact): { readonly width: number; readonly height: number } {
  if (artifact.kind === 'image') return { width: artifact.image.width, height: artifact.image.height };
  const { width, height } = artifact.page;
  return artifact.rotation === 90 || artifact.rotation === 270 ? { width: height, height: width } : { width, height };
}

export function drawArtifact(page: PDFPage, artifact: Artifact, box: Box): void {
  if (artifact.kind === 'image') { page.drawImage(artifact.image, box); return; }
  const { rotation } = artifact, turned = rotation === 90 || rotation === 270;
  page.drawPage(artifact.page, {
    x: box.x + (rotation === 180 || rotation === 270 ? box.width : 0),
    y: box.y + (rotation === 90 || rotation === 180 ? box.height : 0),
    width: turned ? box.height : box.width, height: turned ? box.width : box.height,
    rotate: degrees(-rotation),
  });
}

const BULLET = /^\s*[-*•●▪◦]\s+/;
const BULLET_INDENT = 18, PARAGRAPH_INDENT = 36;

/** Writes headings, evidence and prose down the page, the way a word
 * processor would: text continues under the picture and onto new pages. */
export class PortfolioFlow {
  readonly pages: FlowItem[][] = [];
  private items: FlowItem[] = [];
  private y = 0;

  constructor(private readonly fonts: PortfolioFonts) { this.newPage(); }

  newPage(): void {
    this.items = [];
    this.pages.push(this.items);
    this.y = L.height - L.top;
  }
  private get remaining(): number { return this.y - L.bottom; }
  private get atTop(): boolean { return !this.items.length; }
  space(height: number): void { if (!this.atTop) this.y -= height; }

  private line(text: string, font: PDFFont, size: number, advance: number, x: number): void {
    if (this.remaining < advance) this.newPage();
    this.items.push({ kind: 'text', text, font, size, x, y: this.y - size });
    this.y -= advance;
  }

  /** A bold line that never sits alone at the bottom of a page. */
  heading(text: string, { size = this.fonts.size, centered = false } = {}): void {
    const advance = Math.max(this.fonts.lineHeight, size * 1.4);
    const lines = wrapPortfolioText(text, this.fonts.bold, CONTENT_WIDTH, size);
    if (!this.atTop && this.remaining < lines.length * advance + this.fonts.lineHeight) this.newPage();
    for (const line of lines) {
      this.line(line, this.fonts.bold, size, advance,
        centered ? L.left + (CONTENT_WIDTH - this.fonts.bold.widthOfTextAtSize(line, size)) / 2 : L.left);
    }
  }

  /** Justified paragraphs; lines typed as a list become bullets. */
  prose(text: string): void {
    const { regular, size, lineHeight } = this.fonts;
    for (const raw of text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      if (!raw.trim()) { this.space(lineHeight / 2); continue; }
      const bullet = BULLET.test(raw);
      const left = bullet ? BULLET_INDENT * 2 : 0;
      const width = CONTENT_WIDTH - left;
      const words = raw.replace(BULLET, '').trim();
      // Only real paragraphs get a first-line indent, not one-line notes.
      const long = !bullet && wrapPortfolioText(words, regular, width, size).length > 1;
      const first = long ? PARAGRAPH_INDENT : 0;
      const lines = first ? this.indented(words, first, width) : wrapPortfolioText(words, regular, width, size);
      lines.forEach((line, i) => {
        const x = L.left + left + (i === 0 ? first : 0);
        if (this.remaining < lineHeight) this.newPage();
        if (bullet && i === 0) this.items.push({ kind: 'text', text: '•', font: regular, size, x: L.left + BULLET_INDENT, y: this.y - size });
        const spare = width - (i === 0 ? first : 0) - this.advance(line);
        const parts = line.split(' ');
        if (i === lines.length - 1 || parts.length < 2 || spare < 0) this.line(line, regular, size, lineHeight, x);
        else {
          let at = x;
          for (const part of parts) {
            this.items.push({ kind: 'text', text: part, font: regular, size, x: at, y: this.y - size });
            at += this.advance(part) + this.advance(' ') + spare / (parts.length - 1);
          }
          this.y -= lineHeight;
        }
      });
    }
  }
  /** Sum of glyph advances: what drawText really uses (no kerning). */
  private advance(text: string): number {
    return [...text].reduce((sum, c) => sum + this.fonts.regular.widthOfTextAtSize(c, this.fonts.size), 0);
  }
  private indented(words: string, indent: number, width: number): string[] {
    const { regular, size } = this.fonts;
    const head = wrapPortfolioText(words, regular, width - indent, size)[0]!;
    const rest = words.split(/\s+/).join(' ').slice(head.length).trim();
    return rest ? [head, ...wrapPortfolioText(rest, regular, width, size)] : [head];
  }

  /** Centered at up to the full text width. It moves to a new page rather
   * than shrink a lot, and is never enlarged. */
  artifact(artifact: Artifact): void {
    const { width, height } = artifactSize(artifact);
    const full = L.height - L.top - L.bottom;
    const natural = Math.min(1, CONTENT_WIDTH / width, full / height);
    let scale = Math.min(natural, this.remaining / height);
    if (scale < natural * 0.75 && !this.atTop) { this.newPage(); scale = natural; }
    const box = { width: width * scale, height: height * scale };
    this.items.push({ kind: 'artifact', artifact, box: { ...box, x: L.left + (CONTENT_WIDTH - box.width) / 2, y: this.y - box.height } });
    this.y -= box.height;
  }
}

export function drawFlowPage(page: PDFPage, items: FlowPage): void {
  for (const item of items) {
    if (item.kind === 'artifact') drawArtifact(page, item.artifact, item.box);
    else page.drawText(item.text, { x: item.x, y: item.y, size: item.size, font: item.font, color: rgb(0, 0, 0) });
  }
}
