import { degrees, rgb, type PDFPage } from 'pdf-lib';
import type { OfficialReportView } from './college-report.service.js';
import { OFFICIAL_COLLEGE_REPORT } from './college-report.template.js';
import { DEFAULT_COLLEGE_REPORT_FORMAT, formatCollegeReportSections, type CollegeReportFormat } from '../portfolios/portfolio-template.js';
import { CONTENT_WIDTH, PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts } from '../portfolios/portfolio-layout.js';

interface Cell { x: number; top: number; width: number; height: number; text: string[]; bold?: boolean; italic?: boolean; center?: boolean; size?: number; plain?: boolean }
export interface QuestionnairePage { cells: Cell[] }
// Local rhythm only; line-spacing choices apply to body text.
const leadingFor = (size: number) => Math.round(size * 5 / 4);
/** Questions and answer scales are set small, as on the printed questionnaire. */
export const reportTableSize = (size: number) => size - 3;
/** Slant of the questionnaire's italic prompts; the body fonts ship upright only. */
const ITALIC = 12;
const PARAGRAPH = 36;
/** Prompts hang this far to the right of their number. */
const PROMPT_INDENT = 22;

/** Source questionnaire's item/response-column tables. Empty choice cells mean
 * unanswered, as on the source. Continuation pages repeat the response scale. */
export function collegeReportPages(report: OfficialReportView, fonts: PortfolioFonts,
  format: CollegeReportFormat = DEFAULT_COLLEGE_REPORT_FORMAT): QuestionnairePage[] {
  const LEADING = leadingFor(fonts.size), TABLE = reportTableSize(fonts.size), TABLE_LEADING = leadingFor(TABLE);
  const pages: QuestionnairePage[] = [];
  let page: QuestionnairePage = { cells: [] }, y = L.height - L.top;
  const fresh = () => { page = { cells: [] }; pages.push(page); y = L.height - L.top; };
  fresh();
  const wrap = (text: string, width = CONTENT_WIDTH, bold = false, size: number = fonts.size) => wrapPortfolioText(text, bold ? fonts.bold : fonts.regular, width, size);
  const space = (height: number) => { if (y - height < L.bottom) fresh(); };
  const prose = (text: string, { bold = false, italic = false, indent = 0 } = {}) => {
    // Slanted type leans past its measured width, so italics wrap a little early.
    for (const line of wrap(text, CONTENT_WIDTH - indent - (italic ? 4 : 0), bold)) {
      space(LEADING); page.cells.push({ x: L.left + indent, top: y, width: 0, height: 0, text: [line], bold, italic }); y -= LEADING;
    }
    y -= 8;
  };
  const numbered = (label: string, text: string) => {
    space(LEADING);
    page.cells.push({ x: L.left, top: y, width: 0, height: 0, text: [label], bold: true });
    prose(text, { italic: true, indent: PROMPT_INDENT });
  };
  // Title and instructions share the first line, as on the printed form.
  page.cells.push({ x: L.left, top: y, width: 0, height: 0, text: [OFFICIAL_COLLEGE_REPORT.title], bold: true });
  prose(OFFICIAL_COLLEGE_REPORT.instructions, { italic: true, indent: fonts.bold.widthOfTextAtSize(OFFICIAL_COLLEGE_REPORT.title, fonts.size) + 24 });
  const answers = new Map(report.answers.map(a => [a.questionKey, a.value]));
  for (const section of formatCollegeReportSections(format)) {
    const promptHeight = wrap(section.prompt, CONTENT_WIDTH - PROMPT_INDENT - 4).length * LEADING + 8;
    // Answer columns only need to fit their longest word ("Sometimes"), which
    // leaves the question column wide enough to read in a line or two.
    const longestWord = Math.max(0, ...section.options.flatMap(o => o.label.replaceAll(' – ', '–').split(/\s+/))
      .map(word => fonts.regular.widthOfTextAtSize(word, TABLE)));
    const optionWidth = Math.max(section.options.length > 6 ? 30 : 38, Math.ceil(longestWord + 6));
    const labelWidth = 24;
    const questionWidth = CONTENT_WIDTH - labelWidth - optionWidth * section.options.length;
    const headers = section.options.map(o => wrapPortfolioText(o.label.replaceAll(' – ', '–'), fonts.regular, optionWidth - 4, TABLE));
    const headerHeight = Math.max(1, ...headers.map(h => h.length)) * TABLE_LEADING + 5;
    const row = (texts: string[][], widths: number[], height: number) => {
      let x = L.left;
      texts.forEach((text, i) => {
        page.cells.push({ x, top: y, width: widths[i]!, height, text, center: i !== 1, size: TABLE }); x += widths[i]!;
      });
      y -= height;
    };
    const tableHeader = () => row([[], [], ...headers], [labelWidth, questionWidth, ...headers.map(() => optionWidth)], headerHeight);
    const firstQuestion = section.questions[0]!;
    const firstRowHeight = Math.max(1, wrap(firstQuestion.text, questionWidth - 10, false, TABLE).length) * TABLE_LEADING + 5;
    const noteHeight = section.note && section.responseType !== 'text' ? wrap(section.note).length * LEADING + 8 : 0;
    space(promptHeight + noteHeight + (section.options.length ? headerHeight + firstRowHeight : 90));
    numbered(section.label, section.prompt);
    if (section.responseType === 'text') {
      const response = answers.get(firstQuestion.key);
      const text = wrap(response === null || response === undefined ? 'Unanswered' : String(response));
      let offset = 0;
      while (offset < text.length) {
        if (offset > 0) {
          fresh();
          prose(`${section.label} Response (continued)`, { bold: true });
        } else if (y - L.bottom < 64) {
          fresh();
        }
        const availableLines = Math.floor((y - L.bottom) / LEADING);
        if (availableLines < 1) {
          fresh();
          if (offset > 0) prose(`${section.label} Response (continued)`, { bold: true });
          continue;
        }
        const count = Math.min(text.length - offset, availableLines);
        const height = count * LEADING;
        page.cells.push({ x: L.left, top: y, width: CONTENT_WIDTH, height, text: text.slice(offset, offset + count), plain: true });
        y -= height + 12;
        offset += count;
      }
      continue;
    }
    if (section.note) prose(section.note);
    tableHeader();
    for (const question of section.questions) {
      const words = question.label ? wrap(question.text, questionWidth - 10, false, TABLE) : [];
      const height = Math.max(1, words.length) * TABLE_LEADING + 5;
      if (y - height < L.bottom) { fresh(); prose(`${section.label} (continued)`, { bold: true }); tableHeader(); }
      const answer = answers.get(question.key);
      row([[question.label], words, ...section.options.map(o => [answer === o.value ? '/' : ''])],
        [labelWidth, questionWidth, ...section.options.map(() => optionWidth)], height);
    }
    y -= 18;
  }
  if (report.essay.trim()) { space(LEADING * 3); prose('Student-written essay / objectives', { bold: true }); prose(report.essay); }
  space(LEADING * 2 + 8 + wrap(OFFICIAL_COLLEGE_REPORT.reference, CONTENT_WIDTH - PARAGRAPH - 4).length * LEADING);
  prose('Reference:', { italic: true });
  prose(OFFICIAL_COLLEGE_REPORT.reference, { italic: true, indent: PARAGRAPH });
  return pages;
}

export function drawCollegeReportPage(page: PDFPage, plan: QuestionnairePage, fonts: PortfolioFonts): void {
  for (const cell of plan.cells) {
    if (cell.width && !cell.plain) page.drawRectangle({ x: cell.x, y: cell.top - cell.height, width: cell.width, height: cell.height,
      borderWidth: .75, borderColor: rgb(0, 0, 0) });
    const font = cell.bold ? fonts.bold : fonts.regular;
    const size = cell.size ?? fonts.size;
    const leading = leadingFor(size), middle = cell.center || cell.size !== undefined;
    // Table text sits in the middle of its row; prose and answers start at the top.
    const first = cell.width && middle ? cell.top - (cell.height - cell.text.length * leading) / 2 - size : cell.top - size;
    cell.text.forEach((text, i) => page.drawText(text, { x: cell.center ? cell.x + (cell.width - font.widthOfTextAtSize(text, size)) / 2 : cell.x + (cell.width && !cell.plain ? 5 : 0),
      y: first - i * leading, font, size, color: rgb(0, 0, 0), ...(cell.italic ? { ySkew: degrees(ITALIC) } : {}) }));
  }
}
