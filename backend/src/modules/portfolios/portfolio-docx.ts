import { createRequire } from 'node:module';
import { dirname, join, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import sharp from 'sharp';
import { PDFDocument } from 'pdf-lib';
import { getDocument, VerbosityLevel } from 'pdfjs-dist/legacy/build/pdf.mjs';
import { AppError } from '../../common/errors/app-error.js';
import type { DocumentRecord } from '../../database/repositories/document.repository.js';
import type { OfficialReportView } from '../college-report/college-report.service.js';
import { OFFICIAL_COLLEGE_REPORT } from '../college-report/college-report.template.js';
import { DocxPackage, paragraph as p, pageBreak, spacer, tinyParagraph, xml, questionnaireTable } from './docx-package.js';
import { exportDescription } from '../documents/description-source.js';
import {
  EFFECTIVE_PORTFOLIO_TEMPLATE, formatCollegeReportSections, resolveEffectiveTemplate,
  type CollegeReportFormat, type PortfolioTemplate,
} from './portfolio-template.js';
import { DISPLAY_FONT_NAMES, PORTFOLIO_FONT_NAMES, chapterCoverJpeg, displayFontBytes, portfolioFontBytes } from './portfolio-font-assets.js';
import { COVER_CARD, COVER_TEXT_WIDTH, fitChapterHeading, fontSupports, loadDisplayFonts, type ChapterPage } from './portfolio-chapter-page.js';
import { PORTFOLIO_LAYOUT as L, loadPortfolioFonts, wrapPortfolioText } from './portfolio-layout.js';
import { measureExport, type ExportObserver } from './export-metrics.js';
import { flattenExportForm } from './flatten-export-form.js';
import { assessmentListDocx } from './assessment-list.js';
import { INSTITUTION_SIZE, SEAL_SIZE, officialNeuSealPng, planStandardTitlePages, titlePageRows, usesScript } from './portfolio-title-page.js';
import {
  MAX_PORTFOLIO_DOCUMENTS, MAX_PORTFOLIO_TOTAL_PAGES, MAX_PORTFOLIO_TOTAL_SOURCE_BYTES,
  FULL_PAGE_BOTTOM, chapterPage, chapterTitle, creativeTitlePagesMessage, folderHeading, folderPage, isNamedFolder, itemHeading,
  listedFolder, opensWithAssessmentList, opensWithProjectPage, placesPdfInline, planPortfolioSections, type PortfolioExportInfo,
} from './portfolio-generator.service.js';

// pdf.js data it needs to draw PDFs that use non-embedded standard fonts, CJK
// character maps, or JPEG 2000 / JBIG2 scans. Same files the OCR path loads.
const pdfPackageRoot = dirname(createRequire(import.meta.url).resolve('pdfjs-dist/package.json'));
const pdfResource = (folder: string) => pathToFileURL(`${join(pdfPackageRoot, folder)}${sep}`).href;
const PDFJS_RESOURCES = {
  cMapUrl: pdfResource('cmaps'), cMapPacked: true,
  standardFontDataUrl: pdfResource('standard_fonts'), wasmUrl: pdfResource('wasm'),
} as const;
/** Phone cameras save 50 and 108 megapixel photos. sharp shrinks a JPEG while
 * decoding it, so this stays within memory; it only stops absurd images. */
const MAX_IMAGE_INPUT_PIXELS = 120_000_000;

const tooLarge = () => new AppError(413, 'PORTFOLIO_TOO_LARGE',
  'This editable portfolio is too large. Reduce the number or size of the source files and retry.');
/** Names the file so the student knows which one to replace. */
const corrupt = (title: string, cause: unknown) => new AppError(422, 'PORTFOLIO_ARTIFACT_CORRUPT',
  `"${title}" could not be included in DOCX. Open the original file to check it, then upload a readable image or PDF copy. No evidence was omitted.`,
  undefined, undefined, { cause });
/** The app stops waiting after 90 seconds. Stopping first lets it show why. */
const EXPORT_TIME_LIMIT_MS = 80_000;
/** 422, because the app retries and rewords 5xx answers. */
const tookTooLong = (title: string) => new AppError(422, 'PORTFOLIO_EXPORT_TIMEOUT',
  `The server ran out of time while adding "${title}" to the DOCX. This does not mean the file is damaged. Try again, or export as PDF, which is faster.`);
/** JPEG keeps a scanned page about a tenth of its PNG size, and is faster. */
const PDF_PAGE_JPEG_QUALITY = 92;

/** Uses the same owner-scoped snapshot and ordering as PDF. Word text remains
 * editable; original evidence is embedded as images, not misrepresented as
 * editable source text. Raster failure aborts rather than losing a source page. */
export async function generatePortfolioDocx(
  documents: readonly DocumentRecord[], info: PortfolioExportInfo,
  report: OfficialReportView | null, program: string,
  fetchBytes: (key: string) => Promise<Buffer>,
  observe?: ExportObserver,
  template?: PortfolioTemplate,
): Promise<Buffer> {
  const deadline = Date.now() + EXPORT_TIME_LIMIT_MS;
  const effectiveTemplate = template ?? resolveEffectiveTemplate(EFFECTIVE_PORTFOLIO_TEMPLATE, info.templateOverrides);
  if (documents.length > MAX_PORTFOLIO_DOCUMENTS) throw tooLarge();
  const sections = planPortfolioSections(documents, effectiveTemplate, info.creativeTitles, report !== null, Boolean(info.assessmentList?.length));
  const declaredSize = sections.flatMap((s) => s.subsections.flatMap((sub) => sub.items.flatMap((item) => item.attachments)))
    .reduce((sum, a) => sum + a.sizeBytes, 0);
  if (declaredSize > MAX_PORTFOLIO_TOTAL_SOURCE_BYTES) throw tooLarge();
  const typography = effectiveTemplate.typography;
  const pkg = new DocxPackage({
    fontName: PORTFOLIO_FONT_NAMES[typography.fontFamily], serif: typography.fontFamily === 'tinos', size: typography.fontSize,
    line: { default: 360, single: 240, 'one-half': 360, double: 480 }[typography.lineSpacing],
  });
  for (const bold of [false, true]) {
    await measureExport('fonts', observe, async () => pkg.font(await portfolioFontBytes(bold, typography.fontFamily), bold));
  }
  for (const font of ['poppins-regular', 'poppins-bold', 'pinyon-script'] as const) {
    pkg.font(await displayFontBytes(font), font === 'poppins-bold', DISPLAY_FONT_NAMES[font], false);
  }
  const body: string[] = [];
  const titlePage = effectiveTemplate.titlePage;
  const headerProgram = titlePage.showProgram ? program.trim() : '';
  // Same faces as the PDF, only to measure what fits.
  const ruler = await PDFDocument.create();
  const fonts = await loadPortfolioFonts(ruler, typography), display = await loadDisplayFonts(ruler);
  const plan = await planStandardTitlePages(ruler, info, fonts, display, program, titlePage);
  if (plan.length > 1) throw new AppError(422, 'PORTFOLIO_TITLE_TOO_LONG', 'Shorten the title-page fields or profile program so the complete title page fits on one Letter page.');
  const half = (points: number) => `<w:sz w:val="${Math.round(points * 2)}"/>`;
  const script = usesScript(titlePage.institution) && fontSupports(display.script, titlePage.institution);
  const headerText = p(titlePage.institution, 'TitleRow', '', script
    ? `<w:rFonts w:ascii="Pinyon Script" w:hAnsi="Pinyon Script" w:cs="Pinyon Script"/>${half(INSTITUTION_SIZE)}` : `<w:b/>${half(14)}`) +
    (headerProgram ? p(headerProgram, 'TitleRow') : '');
  if (titlePage.showSeal) {
    // A seal at each margin with the school between them, as in the PDF.
    const cell = (width: number, content: string) => `<w:tc><w:tcPr><w:tcW w:w="${width}" w:type="dxa"/><w:vAlign w:val="center"/></w:tcPr>${content}</w:tc>`;
    const sealId = pkg.image(await officialNeuSealPng());
    const seal = () => `<w:p><w:pPr><w:pStyle w:val="TitleRow"/></w:pPr>${pkg.drawing(sealId, SEAL_SIZE, SEAL_SIZE, 'Official New Era University seal')}</w:p>`;
    body.push(`<w:tbl><w:tblPr><w:tblW w:w="8640" w:type="dxa"/><w:tblInd w:w="0" w:type="dxa"/><w:tblLayout w:type="fixed"/><w:tblCellMar><w:top w:w="0" w:type="dxa"/><w:left w:w="0" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="0" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid><w:gridCol w:w="1200"/><w:gridCol w:w="6240"/><w:gridCol w:w="1200"/></w:tblGrid><w:tr><w:trPr><w:cantSplit/></w:trPr>${cell(1200, seal())}${cell(6240, headerText)}${cell(1200, seal())}</w:tr></w:tbl>`);
  } else {
    body.push(headerText);
  }
  // Word sets lines slightly taller, so a full page gives up a little more space.
  const squeeze = plan[0]!.squeeze < 1 ? plan[0]!.squeeze * 0.85 : 1;
  for (const row of titlePageRows(info, titlePage)) {
    body.push(p(row.text, 'TitleRow', `<w:spacing w:before="${Math.round(row.gap * squeeze * 20)}" w:after="0" w:line="240" w:lineRule="auto"/>`,
      `${row.bold ? '<w:b/>' : ''}${half(row.size * typography.fontSize / 12)}`));
  }
  let coverId = '';
  const chapter = async (page: ChapterPage) => {
    coverId ||= pkg.image(await chapterCoverJpeg(), 'jpg');
    const opens = page.level === 'chapter';
    // Characters Poppins lacks fall back to the body font, as in the PDF.
    const bodyFont = (text: string, bold: boolean) => fontSupports(bold ? display.bold : display.regular, text) ? ''
      : `<w:rFonts w:ascii="${PORTFOLIO_FONT_NAMES[typography.fontFamily]}" w:hAnsi="${PORTFOLIO_FONT_NAMES[typography.fontFamily]}" w:cs="${PORTFOLIO_FONT_NAMES[typography.fontFamily]}"/>`;
    const face = (text: string, bold: boolean) => bodyFont(text, bold) ? (bold ? fonts.bold : fonts.regular) : (bold ? display.bold : display.regular);
    const heading = fitChapterHeading(page.heading, face(page.heading, opens));
    const kickerSize = opens ? 24 : 15, line = Math.round(heading.size * 1.05 * 20);
    const kickerLines = wrapPortfolioText(page.kicker, face(page.kicker, !opens), COVER_TEXT_WIDTH, kickerSize).length;
    const height = kickerLines * kickerSize * 1.5 + 8 + heading.lines.length * heading.size * 1.05 + (page.label ? 40 : 0);
    body.push(pkg.pagePicture(coverId, { x: 0, y: 0, width: L.width, height: L.height }, 'Chapter page background'),
      spacer((COVER_CARD.top + COVER_CARD.bottom) / 2 - height / 2 - L.top),
      p(opens ? `\u00a0${page.kicker}\u00a0` : page.kicker, opens ? 'ChapterKicker' : 'FolderKicker', '', bodyFont(page.kicker, !opens) + (opens ? '<w:shd w:val="clear" w:color="auto" w:fill="F07DAE"/>' : '')),
      p(page.heading, opens ? 'ChapterTitle' : 'FolderTitle', `<w:spacing w:before="0" w:after="0" w:line="${line}" w:lineRule="exact"/>`, bodyFont(page.heading, opens) + half(heading.size)));
    if (page.label) body.push(p(page.label, 'ChapterLabel', '', bodyFont(page.label, false)));
  };

  let sourceBytes = 0, mediaBytes = 0, evidencePages = 0;
  /** `inline` pictures sit among the text; the rest fill a page of their own,
   * and a cover fills it to the edges. Sizes are in points. */
  type Placing = 'inline' | 'page' | 'cover';
  const addMedia = (data: Buffer, width: number, height: number, description: string, placing: Placing, extension: 'png' | 'jpg' = 'png') => {
    if (++evidencePages > MAX_PORTFOLIO_TOTAL_PAGES) throw tooLarge();
    mediaBytes += data.length;
    if (mediaBytes > MAX_PORTFOLIO_TOTAL_SOURCE_BYTES) throw tooLarge();
    const id = pkg.image(data, extension);
    if (placing === 'inline') {
      const scale = Math.min(432 / width, 528 / height, 1);
      body.push(`<w:p><w:pPr><w:spacing w:before="60" w:after="60" w:line="240" w:lineRule="auto"/><w:jc w:val="center"/></w:pPr>${pkg.drawing(id, width * scale, height * scale, description)}</w:p>`);
      return;
    }
    const room = L.height - (placing === 'cover' ? 0 : FULL_PAGE_BOTTOM);
    const scale = Math.min(L.width / width, room / height, placing === 'cover' ? Infinity : 1);
    body.push(pkg.pagePicture(id, { x: (L.width - width * scale) / 2, y: (room - height * scale) / 2, width: width * scale, height: height * scale }, description));
  };
  const addImage = async (bytes: Buffer, description: string, placing: Placing) => {
    // failOn 'error' still rejects broken files but accepts the minor warnings
    // many phone cameras write, which PDF export (and every viewer) accepts.
    const { data, info: size } = await sharp(bytes, { limitInputPixels: MAX_IMAGE_INPUT_PIXELS, failOn: 'error' })
      .rotate().resize({ width: 1440, height: 1800, fit: 'inside', withoutEnlargement: true }).png().toBuffer({ resolveWithObject: true });
    addMedia(data, size.width, size.height, description, placing);
  };
  /** `creativeSection` names the section when this PDF is its Creative Title.
   * `open` starts each page once the page count, and so its placing, is known. */
  const pdfPages = async (bytes: Buffer, name: string, creativeSection: string | null, inline: (pages: number) => boolean, open: (placing: Placing) => void) => {
    // Flatten entered form values before rasterizing. Unsupported dynamic forms
    // fail actionably using the same guard as PDF export.
    const source = await PDFDocument.load(bytes);
    const flattened = flattenExportForm(source);
    if (creativeSection !== null && source.getPageCount() !== 1) throw new AppError(422, 'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS',
      creativeTitlePagesMessage(name, creativeSection, source.getPageCount()));
    if (!source.getPageCount() || evidencePages + source.getPageCount() > MAX_PORTFOLIO_TOTAL_PAGES) throw tooLarge();
    const task = getDocument({ data: flattened ? await source.save() : new Uint8Array(bytes), useSystemFonts: true, verbosity: VerbosityLevel.ERRORS,
      // Stopping at errors returns a blank page without failing.
      stopAtErrors: false, ...PDFJS_RESOURCES });
    const timer = setTimeout(() => { void task.destroy().catch(() => undefined); }, Math.max(0, deadline - Date.now()));
    try {
      const pdf = await task.promise;
      const factory = pdf.canvasFactory as {
        create(w: number, h: number): { canvas: HTMLCanvasElement & { toBuffer(type: 'image/jpeg', quality: number): Buffer }; context: CanvasRenderingContext2D };
        destroy(target: { canvas: HTMLCanvasElement; context: CanvasRenderingContext2D }): void;
      };
      for (let n = 1; n <= pdf.numPages; n++) {
        if (Date.now() >= deadline) throw tookTooLong(name);
        const page = await pdf.getPage(n);
        const natural = page.getViewport({ scale: 1 });
        const viewport = page.getViewport({ scale: Math.min(2, 1440 / Math.max(natural.width, natural.height)) });
        const target = factory.create(Math.ceil(viewport.width), Math.ceil(viewport.height));
        try {
          await page.render({ canvas: target.canvas, canvasContext: target.context, viewport }).promise;
          const placing = creativeSection !== null ? 'cover' : inline(pdf.numPages) ? 'inline' : 'page';
          open(placing);
          // Canvas output is already oriented and bounded, so it skips sharp.
          addMedia(target.canvas.toBuffer('image/jpeg', PDF_PAGE_JPEG_QUALITY), natural.width, natural.height, `${name}, PDF page ${n} of ${pdf.numPages}`, placing, 'jpg');
        } finally { factory.destroy(target); page.cleanup(); }
      }
    } finally { clearTimeout(timer); await task.destroy(); }
  };
  // The contents page links to every chapter, folder and file.
  const contents: { readonly title: string; readonly level: number; readonly anchor: string }[] = [];
  let bookmarks = 0;
  const mark = (title: string, level: number) => {
    const id = bookmarks++, anchor = `entry${id}`;
    contents.push({ title, level, anchor });
    return tinyParagraph(`<w:bookmarkStart w:id="${id}" w:name="${anchor}"/><w:bookmarkEnd w:id="${id}"/>`);
  };
  const prose = (text: string) => {
    for (const raw of text.split(/\r?\n/)) {
      if (!raw.trim()) continue;
      const words = raw.replace(PROSE_BULLET, '').trim();
      if (words !== raw.trim()) {
        body.push(`<w:p><w:pPr><w:pStyle w:val="Prose"/><w:tabs><w:tab w:val="left" w:pos="720"/></w:tabs><w:spacing w:after="0"/><w:ind w:left="720" w:hanging="360"/></w:pPr><w:r><w:t>•</w:t><w:tab/><w:t xml:space="preserve">${xml(words)}</w:t></w:r></w:p>`);
      } else body.push(p(words, 'Prose', wrapPortfolioText(words, fonts.regular).length > 1 ? '<w:ind w:firstLine="720"/>' : ''));
    }
  };
  const sectionContent = async (section: (typeof sections)[number], index: number) => {
    // Marks wait for the page they belong to, so links land after its break.
    let marks = mark(chapterTitle(index, section.name), 0);
    const nextPage = () => { body.push(pageBreak, marks); marks = ''; };
    // Same chapter pages as the PDF.
    const opening = chapterPage(section, index, effectiveTemplate.includeSectionHeaders);
    if (opening) { nextPage(); await chapter(opening); }
    for (const sub of section.subsections) {
      const named = isNamedFolder(section, sub), cover = sub.key === 'creative-title';
      if (listedFolder(section, sub)) marks += mark(sub.name, 1);
      if (named && effectiveTemplate.includeSectionHeaders) { nextPage(); await chapter(folderPage(section, index, sub)); }
      let folderTitle = named ? folderHeading(section, sub) : '';
      if (opensWithAssessmentList(section, sub, info)) { folderTitle = ''; nextPage(); body.push(assessmentListDocx(info.assessmentList!)); }
      for (const item of sub.items) {
        const doc = item.document, listed = doc.title !== section.name && doc.title !== sub.name;
        if (listed) marks += mark(doc.title, 2);
        if (opensWithProjectPage(section, sub, effectiveTemplate.includeSectionHeaders)) {
          nextPage();
          body.push(spacer(240), p(doc.title, 'TitleRow', '', `<w:b/>${half(typography.fontSize * 2)}`), p('Project', 'TitleRow', '', half(typography.fontSize * 1.4)));
        }
        let writing = false;
        const openText = () => {
          if (writing) return;
          writing = true;
          nextPage();
          if (folderTitle) { body.push(p(folderTitle, 'Heading1')); folderTitle = ''; }
          if (listed && !cover && section.key !== 'curriculum-vitae') body.push(p(itemHeading(sub, doc.title), 'Heading2'));
        };
        const open = (placing: Placing) => { if (placing === 'inline') openText(); else { writing = false; nextPage(); } };
        for (const [position, a] of item.attachments.entries()) {
          const bytes = await measureExport('storage', observe, () => fetchBytes(a.objectKey));
          sourceBytes += bytes.length;
          if (sourceBytes > MAX_PORTFOLIO_TOTAL_SOURCE_BYTES) throw tooLarge();
          try {
            if (a.fileKind === 'pdf') await measureExport('pdf-raster', observe, () => pdfPages(bytes, doc.title, cover ? section.name : null,
              pages => placesPdfInline(section.key, sub.key, pages), open));
            else if (a.fileKind === 'image') {
              const placing = cover ? 'cover' : 'inline';
              open(placing);
              await measureExport('image-evidence', observe, () => addImage(bytes, `${doc.title}, image ${position + 1}`, placing));
            } else {
              throw new AppError(422, 'PORTFOLIO_ARTIFACT_UNSUPPORTED',
                'DOCX evidence must be an image or PDF. Convert the unsupported source file and upload it again. No evidence was omitted.');
            }
          } catch (error) {
            if (error instanceof AppError) throw error;
            // Destroying a PDF that ran out of time surfaces as a render error.
            throw Date.now() >= deadline ? tookTooLong(doc.title) : corrupt(doc.title, error);
          }
        }
        for (const [label, text] of [['Description:', exportDescription(doc)], ['Reflection:', doc.reflection?.trim()]] as const) {
          if (text) { openText(); body.push(p(label, 'Heading2')); prose(text); }
        }
      }
    }
    if (section.key === 'college-report' && report) { nextPage(); body.push(await measureExport('questionnaire', observe, () => collegeReportDocx(report, effectiveTemplate.collegeReport))); }
    if (marks) nextPage();
  };
  const contentsAt = body.length;
  for (const [index, section] of sections.entries()) await sectionContent(section, index);
  if (effectiveTemplate.includeTableOfContents) {
    // Page numbers are Word fields. Word fills them in when fields are updated
    // (Ctrl+A, F9); until then the dotted lines end blank, never wrong.
    const row = (entry: (typeof contents)[number]) => `<w:p><w:pPr><w:pStyle w:val="Contents${entry.level + 1}"/></w:pPr><w:hyperlink w:anchor="${entry.anchor}"><w:r><w:t xml:space="preserve">${xml(entry.title)}</w:t></w:r></w:hyperlink><w:r><w:tab/></w:r><w:r><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:instrText xml:space="preserve"> PAGEREF ${entry.anchor} \\h </w:instrText></w:r><w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t></w:t></w:r><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>`;
    body.splice(contentsAt, 0, pageBreak, p('Table of Contents', 'ContentsTitle'), ...contents.map(row));
  }
  return measureExport('docx-package', observe, () => pkg.finish(body.join('')));
}

const PROSE_BULLET = /^\s*[-*•●▪◦]\s+/;

function collegeReportDocx(report: OfficialReportView, format: CollegeReportFormat): string {
  const run = (text: string, properties: string) => `<w:r><w:rPr>${properties}</w:rPr><w:t xml:space="preserve">${xml(text)}</w:t></w:r>`;
  // Title and instructions share a line, and prompts are italic after a bold
  // number, as on the printed questionnaire.
  const body = [`<w:p><w:pPr><w:pStyle w:val="Normal"/></w:pPr>${run(OFFICIAL_COLLEGE_REPORT.title, '<w:b/>')}${run(`      ${OFFICIAL_COLLEGE_REPORT.instructions}`, '<w:i/>')}</w:p>`];
  const answers = new Map(report.answers.map((a) => [a.questionKey, a.value]));
  for (const s of formatCollegeReportSections(format)) {
    body.push(`<w:p><w:pPr><w:pStyle w:val="Prompt"/></w:pPr>${run(s.label, '<w:b/><w:i w:val="0"/>')}<w:r><w:tab/></w:r>${run(s.prompt, '')}</w:p>`);
    if (s.note && s.responseType !== 'text') body.push(p(s.note, 'Normal', '<w:keepNext/><w:spacing w:after="60" w:line="240" w:lineRule="auto"/>'));
    if (s.options.length) {
      const width = s.options.length <= 3 ? 1040 : s.options.length === 4 ? 1000 : s.options.length === 5 ? 800 : 640;
      const widths = [460, 8640 - 460 - width * s.options.length, ...s.options.map(() => width)];
      body.push(questionnaireTable([['', '', ...s.options.map(o => o.label)], ...s.questions.map(q =>
        [q.label, q.label ? q.text : '', ...s.options.map(o => answers.get(q.key) === o.value ? '/' : '')])], widths));
      continue;
    }
    for (const q of s.questions) {
      if (q.label || q.text !== s.prompt) body.push(p(`${q.label} ${q.text}`.trim(), 'Response', '<w:keepNext/>', '<w:b/>'));
      body.push(p(String(answers.get(q.key) ?? 'Unanswered'), 'Response'));
    }
  }
  if (report.essay.trim()) body.push(p('Student-written essay / objectives', 'Heading2'), p(report.essay, 'Response'));
  body.push(p('Reference:', 'Response', '<w:keepNext/>', '<w:i/>'), p(OFFICIAL_COLLEGE_REPORT.reference, 'Response', '<w:ind w:left="720"/>', '<w:i/>'));
  return body.join('');
}
