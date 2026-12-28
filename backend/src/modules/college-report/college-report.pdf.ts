import { rgb, type PDFPage } from 'pdf-lib';
import type { OfficialReportView } from './college-report.service.js';
import { OFFICIAL_COLLEGE_REPORT } from './college-report.template.js';
import { DEFAULT_COLLEGE_REPORT_FORMAT, formatCollegeReportSections, type CollegeReportFormat } from '../portfolios/portfolio-template.js';
import { CONTENT_WIDTH, PORTFOLIO_LAYOUT as L, wrapPortfolioText, type PortfolioFonts } from '../portfolios/portfolio-layout.js';

interface Cell { x: number; top: number; width: number; height: number; text: string[]; bold?: boolean; center?: boolean; fill?: boolean; size?: number }
export interface QuestionnairePage { cells: Cell[] }
// Local table rhythm only (16pt at 12pt text); line-spacing choices apply to body text.
const leadingFor = (size: number) => Math.round(size * 4 / 3);

/** Source questionnaire's item/response-column tables. Empty choice cells mean
 * unanswered, as on the source. Continuation pages repeat the response scale. */
export function collegeReportPages(report: OfficialReportView, fonts: PortfolioFonts,
  format: CollegeReportFormat = DEFAULT_COLLEGE_REPORT_FORMAT): QuestionnairePage[] {
  const LEADING = leadingFor(fonts.size);
  const pages: QuestionnairePage[] = [];
  let page: QuestionnairePage = { cells: [] }, y = L.height - L.top;
  const fresh = () => { page = { cells: [] }; pages.push(page); y = L.height - L.top; };
  fresh();
  const wrap = (text: string, width = CONTENT_WIDTH, bold = false) => wrapPortfolioText(text, bold ? fonts.bold : fonts.regular, width, fonts.size);
  const space = (height: number) => { if (y - height < L.bottom + 36) fresh(); };
  const prose = (text: string, bold = false) => {
    for (const line of wrap(text, CONTENT_WIDTH, bold)) {
      space(LEADING); page.cells.push({ x: L.left, top: y, width: 0, height: 0, text: [line], bold }); y -= LEADING;
    }
    y -= 8;
  };
  prose(OFFICIAL_COLLEGE_REPORT.title, true);
  prose(OFFICIAL_COLLEGE_REPORT.instructions);
  const answers = new Map(report.answers.map(a => [a.questionKey, a.value]));
  for (const section of formatCollegeReportSections(format)) {
    const prompt = `${section.label} ${section.prompt}`;
    const promptHeight = wrap(prompt, CONTENT_WIDTH, true).length * LEADING + 8;
    const maxOptionWidth = section.options.length <= 4 ? 72
      : section.options.length === 5 ? 52
      : section.options.length === 7 ? 26
      : 32;
    // Answer-scale headings use slightly smaller type, so the answer columns
    // only need to fit their longest word ("Sometimes"). That leaves the
    // question column wide enough to read in a few lines instead of six.
    const headerSize = scaleHeaderSize(fonts.size);
    const longestWord = Math.max(0, ...section.options.flatMap(o => o.label.replaceAll(' – ', '–').split(/\s+/))
      .map(word => fonts.bold.widthOfTextAtSize(word, headerSize)));
    const optionWidth = Math.min(maxOptionWidth, Math.max(40, Math.ceil(longestWord + 10)));
    const labelWidth = 24;
    const questionWidth = CONTENT_WIDTH - labelWidth - optionWidth * section.options.length;
    const headers = section.options.map(o => wrapPortfolioText(o.label.replaceAll(' – ', '–'), fonts.bold, optionWidth - 4, headerSize));
    const headerHeight = Math.max(1, ...headers.map(h => h.length)) * leadingFor(headerSize) + 12;
    const row = (texts: string[][], widths: number[], height: number, header = false) => {
      let x = L.left;
      texts.forEach((text, i) => {
        page.cells.push({ x, top: y, width: widths[i]!, height, text, bold: header, center: i !== 1, fill: header,
          ...(header ? { size: headerSize } : {}) }); x += widths[i]!;
      });
      y -= height;
    };
    const tableHeader = () => row([[], [], ...headers], [labelWidth, questionWidth, ...headers.map(() => optionWidth)], headerHeight, true);
    const firstQuestion = section.questions[0]!;
    const firstRowHeight = Math.max(1, wrap(firstQuestion.text, questionWidth - 10).length) * LEADING + 12;
    const noteHeight = section.note && section.responseType !== 'text' ? wrap(section.note).length * LEADING + 8 : 0;
    space(promptHeight + noteHeight + (section.options.length ? headerHeight + firstRowHeight : 90));
    prose(prompt, true);
    if (section.responseType === 'text') {
      const response = answers.get(firstQuestion.key);
      const text = wrap(response === null || response === undefined ? 'Unanswered' : String(response), CONTENT_WIDTH - 16);
      let offset = 0;
      while (offset < text.length) {
        if (offset > 0) {
          fresh();
          prose(`${section.label} Response (continued)`, true);
        } else if (y - L.bottom - 36 < 64) {
          fresh();
        }
        const availableLines = Math.floor((y - L.bottom - 36 - 16) / LEADING);
        if (availableLines < 1) {
          fresh();
          if (offset > 0) prose(`${section.label} Response (continued)`, true);
          continue;
        }
        const count = Math.min(text.length - offset, availableLines);
        const height = Math.max(48, count * LEADING + 16);
        page.cells.push({ x: L.left, top: y, width: CONTENT_WIDTH, height, text: text.slice(offset, offset + count) });
        y -= height + 12;
        offset += count;
      }
      continue;
    }
    if (section.note) prose(section.note);
    tableHeader();
    for (const question of section.questions) {
      const words = question.label ? wrap(question.text, questionWidth - 10) : [];
      const height = Math.max(1, words.length) * LEADING + 12;
      if (y - height < L.bottom + 36) { fresh(); prose(`${section.label} (continued)`, true); tableHeader(); }
      const answer = answers.get(question.key);
      row([[question.label], words, ...section.options.map(o => [answer === o.value ? 'X' : ''])],
        [labelWidth, questionWidth, ...section.options.map(() => optionWidth)], height);
    }
    y -= 18;
  }
  if (report.essay.trim()) { space(LEADING * 3); prose('Student-written essay / objectives', true); prose(report.essay); }
  const reference = `Reference: ${OFFICIAL_COLLEGE_REPORT.reference}`;
  space(wrap(reference).length * LEADING + 8);
  prose(reference);
  return pages;
}

/** Answer-scale headings: two points under the body size, never below 9pt. */
export const scaleHeaderSize = (size: number) => Math.max(9, size - 2);

export function drawCollegeReportPage(page: PDFPage, plan: QuestionnairePage, fonts: PortfolioFonts): void {
  for (const cell of plan.cells) {
    if (cell.width) page.drawRectangle({ x: cell.x, y: cell.top - cell.height, width: cell.width, height: cell.height,
      borderWidth: .5, borderColor: rgb(.3, .3, .3), ...(cell.fill ? { color: rgb(.94, .94, .94) } : {}) });
    const font = cell.bold ? fonts.bold : fonts.regular;
    const size = cell.size ?? fonts.size;
    cell.text.forEach((text, i) => page.drawText(text, { x: cell.center ? cell.x + (cell.width - font.widthOfTextAtSize(text, size)) / 2 : cell.x + (cell.width ? 5 : 0),
      y: cell.top - size - (cell.width ? 6 : 0) - i * leadingFor(size), font, size, color: rgb(0, 0, 0) }));
  }
}
