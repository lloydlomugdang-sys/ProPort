import { Buffer } from 'node:buffer';
import type { Types } from 'mongoose';
import { PDFDocument, PDFDict, PDFName, rgb } from 'pdf-lib';
import { AppError } from '../../common/errors/app-error.js';
import type { DocumentRecord } from '../../database/repositories/document.repository.js';
import { createRepositories } from '../../database/repositories/index.js';
import { CATEGORY_SEEDS } from '../../database/seeds/categories.seed.js';
import type { DatabaseConnection } from '../../infrastructure/database/database-connection.js';
import type { ObjectStorage } from '../../infrastructure/storage/object-storage.js';
import { CollegeReportService, type OfficialReportView } from '../college-report/college-report.service.js';
import { collegeReportPages, drawCollegeReportPage, type QuestionnairePage } from '../college-report/college-report.pdf.js';
import { generatePortfolioDocx } from './portfolio-docx.js';
import { exportDescription } from '../documents/description-source.js';
import {
  EFFECTIVE_PORTFOLIO_TEMPLATE,
  normalizeCreativeTitles,
  resolveEffectiveTemplate,
  type CreativeTitles,
  type PortfolioSectionRule,
  type PortfolioTemplate,
  type PortfolioTemplateOverride,
} from './portfolio-template.js';
import { measureExport, type ExportObserver } from './export-metrics.js';
import { flattenExportForm } from './flatten-export-form.js';
import { assessmentListPages, type AssessmentList } from './assessment-list.js';
import { drawStandardTitlePage, planStandardTitlePages, type StandardTitlePagePlan } from './portfolio-title-page.js';
import { drawChapterPage, embedChapterCover, loadDisplayFonts, type ChapterPage } from './portfolio-chapter-page.js';
import { PortfolioFlow, artifactSize, drawArtifact, drawFlowPage, type Artifact, type FlowPage } from './portfolio-flow.js';
import {
  CONTENT_WIDTH, PORTFOLIO_LAYOUT as L,
  loadPortfolioFallbackFonts, loadPortfolioFonts, textLinesPerPage, wrapPortfolioText,
  type PortfolioFontLoader, type TextLine,
} from './portfolio-layout.js';

export const MAX_PORTFOLIO_TOTAL_SOURCE_BYTES = 50 * 1024 * 1024;
export const MAX_PORTFOLIO_TOTAL_PAGES = 150;
export const MAX_PORTFOLIO_DOCUMENTS = 500;
const MAX_ARTIFACT_FILE_BYTES = 15 * 1024 * 1024;
/** Page number in the bottom margin. */
const NUMBER_SIZE = 10;
const NUMBER_Y = 24;
/** Whole source pages leave this strip free for the page number. */
export const FULL_PAGE_BOTTOM = 40;

export interface PortfolioExportInfo {
  readonly fullName: string;
  readonly yearAndSection: string;
  readonly schedule: string;
  readonly instructorName: string;
  readonly course?: string;
  readonly courseCode?: string;
  readonly semesterAndYear?: string;
  readonly creativeTitles?: CreativeTitles;
  readonly templateOverrides?: PortfolioTemplateOverride | null;
  readonly assessmentList?: AssessmentList;
}

type Attachment = Pick<DocumentRecord, 'objectKey' | 'fileKind' | 'sizeBytes'>;
interface Item { readonly document: DocumentRecord; readonly attachments: readonly Attachment[] }
interface Subsection { readonly key: string; readonly name: string; readonly items: Item[] }
interface Section { readonly key: string; readonly name: string; readonly rule: PortfolioSectionRule; readonly creativeTitle: string; readonly subsections: Subsection[] }
type PlannedPage =
  | StandardTitlePagePlan
  | { readonly kind: 'questionnaire'; readonly plan: QuestionnairePage }
  | { readonly kind: 'text'; readonly lines: readonly TextLine[] }
  | { readonly kind: 'chapter'; readonly plan: ChapterPage }
  | { readonly kind: 'project'; readonly title: string }
  | { readonly kind: 'flow'; readonly items: FlowPage }
  /** One source page or picture filling the sheet; a cover has no page number. */
  | { readonly kind: 'full'; readonly artifact: Artifact; readonly cover: boolean };
interface TocEntry { readonly title: string; readonly pageIndex: number; readonly level: number }
interface TocLine extends TextLine { readonly target?: number }

const FOLDER_NAMES: Readonly<Record<string, string>> = {
  'unofficial-tor-with-reflections': "Unofficial TOR - Bachelor's Degree with Reflection",
};
/** Folder names on their own chapter page, where they read better in full. */
const FOLDER_PAGE_NAMES: Readonly<Record<string, string>> = { seminars: 'Seminars Attended' };

/** Folders that get their own page and lettered heading ("A. Seminars"):
 * always in Certificates and Accomplishments, elsewhere only when there are several. */
export function isNamedFolder(section: Pick<Section, 'key' | 'subsections'>, sub: Pick<Subsection, 'key'>): boolean {
  return sub.key !== 'creative-title' &&
    (section.key === 'certificates' || section.key === 'accomplishments' || section.subsections.filter(s => s.key !== 'creative-title').length > 1);
}
/** Folders with their own line in the contents. */
export const listedFolder = (section: Pick<Section, 'key' | 'subsections'>, sub: Pick<Subsection, 'key'>): boolean =>
  isNamedFolder(section, sub) || FOLDER_NAMES[sub.key] !== undefined;
export function folderHeading(section: Section, sub: Subsection): string {
  const index = section.subsections.filter(s => s.key !== 'creative-title').indexOf(sub);
  return `${String.fromCharCode(65 + index)}. ${sub.name}`;
}

export const chapterTitle = (index: number, name: string): string => `Chapter ${index + 1}: ${name}`;
/** The page that opens a section, or null when chapter pages are off and there
 * is no typed Creative Title. With them on, every section gets one, even when
 * an uploaded Creative Title file follows it (lloyd, Dec 2026: every content
 * type must be clearly labelled). A typed Creative Title becomes the heading,
 * with the section name under it. */
export function chapterPage(section: Pick<Section, 'name' | 'creativeTitle'>, index: number, includeSectionHeaders: boolean): ChapterPage | null {
  if (!section.creativeTitle && !includeSectionHeaders) return null;
  return { level: 'chapter', kicker: `CHAPTER ${index + 1}`, heading: section.creativeTitle || section.name,
    ...(section.creativeTitle && includeSectionHeaders ? { label: section.name } : {}) };
}
export function folderPage(section: Pick<Section, 'name'>, index: number, sub: Pick<Subsection, 'key' | 'name'>): ChapterPage {
  return { level: 'folder', kicker: chapterTitle(index, section.name), heading: FOLDER_PAGE_NAMES[sub.key] ?? sub.name };
}
/** Heading over a file: "Topic: ..." for seminars, otherwise its title. */
export function itemHeading(sub: Pick<Subsection, 'key'>, title: string): string {
  return sub.key === 'seminars' || sub.key === 'other-seminars' ? `Topic: ${title}` : title;
}
/** A one-page PDF in these sections is a scanned certificate or award, so it is
 * placed like a picture, with its title and write-up on the same page. */
export function placesPdfInline(sectionKey: string, folderKey: string, pages: number): boolean {
  return pages === 1 && folderKey !== 'creative-title' && (sectionKey === 'certificates' || sectionKey === 'other-achievements');
}
/** Projects open with their own title page, as multi-part work needs. */
export function opensWithProjectPage(section: Pick<Section, 'key'>, sub: Pick<Subsection, 'key'>, includeSectionHeaders: boolean): boolean {
  return includeSectionHeaders && section.key === 'accomplishments' && sub.key === 'projects';
}

/** Names the file so the student knows which Creative Title to fix. */
export function creativeTitlePagesMessage(title: string, sectionName: string, pages: number): string {
  return `"${title}" in ${sectionName} › Creative Title has ${pages} pages. A Creative Title must be one page. ` +
    'Move the file to another folder or upload a one-page title.';
}

function tooLarge(detail: string): AppError {
  return new AppError(413, 'PORTFOLIO_TOO_LARGE',
    `Your portfolio is too large to generate in one export. ${detail}`);
}

const ASSESSMENT_LIST_FOLDER = { categoryKey: 'accomplishments', folderKey: 'assessments' } as const;
/** Whether the typed assessment list is printed at the start of this folder. */
export function opensWithAssessmentList(section: { readonly key: string }, sub: { readonly key: string }, info: PortfolioExportInfo): boolean {
  return Boolean(info.assessmentList?.length) &&
    section.key === ASSESSMENT_LIST_FOLDER.categoryKey && sub.key === ASSESSMENT_LIST_FOLDER.folderKey;
}

/** Uses the existing taxonomy; legacy folders stay under their known category. */
export function planPortfolioSections(documents: readonly DocumentRecord[], template: PortfolioTemplate = EFFECTIVE_PORTFOLIO_TEMPLATE,
  creativeTitles: CreativeTitles = {}, hasReport = false, hasAssessmentList = false): Section[] {
  const titles = normalizeCreativeTitles(creativeTitles);
  const sections: Section[] = template.sections.filter(s => s.enabled).map(rule => ({
    key: rule.key, name: rule.label, rule,
    creativeTitle: rule.generateCreativeTitle ? titles[rule.key] ?? '' : '', subsections: [],
  }));
  for (const document of documents) {
    const categoryKey = document.categoryKey === 'cv' ? 'curriculum-vitae' : document.categoryKey;
    const category = CATEGORY_SEEDS.find((value) => value.key === categoryKey);
    if (!category) {
      // Originals remain untouched. Refuse an incomplete/misclassified export.
      throw new AppError(422, 'PORTFOLIO_CATEGORY_UNSUPPORTED',
        'A document has an unsupported category. Review its category before exporting; no source files have been changed.');
    }
    const sectionKey = categoryKey;
    const section = sections.find((value) => value.key === sectionKey);
    if (!section || (document.folderKey === 'creative-title' && !section.rule.generateCreativeTitle)) continue;
    let subsection = section.subsections.find((value) => value.key === document.folderKey);
    if (!subsection) {
      const folder = category.folders.find((value) => value.key === document.folderKey);
      subsection = {
        key: document.folderKey,
        name: FOLDER_NAMES[document.folderKey] ?? folder?.name ?? document.folderKey.split('-').map((part) =>
            part.charAt(0).toUpperCase() + part.slice(1)).join(' '),
        items: [],
      };
      section.subsections.push(subsection);
    }
    subsection.items.push({
      document,
      attachments: document.attachments?.length
        ? [...document.attachments].sort((a, b) => a.order - b.order)
        : [document],
    });
  }
  // The typed list opens the Assessments folder, even when no file is in it.
  const accomplishments = hasAssessmentList ? sections.find(s => s.key === ASSESSMENT_LIST_FOLDER.categoryKey) : undefined;
  if (accomplishments && !accomplishments.subsections.some(s => s.key === ASSESSMENT_LIST_FOLDER.folderKey)) {
    accomplishments.subsections.push({ key: ASSESSMENT_LIST_FOLDER.folderKey, name: 'Assessments', items: [] });
  }
  for (const section of sections) {
    const creative = section.subsections.find(s => s.key === 'creative-title');
    if (creative && (section.creativeTitle || creative.items.length !== 1 || creative.items[0]!.attachments.length !== 1)) {
      const files = creative.items.map(item => `"${item.document.title}"`).join(', ');
      throw new AppError(422, 'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS', section.creativeTitle
        ? `You typed a Creative Title for ${section.name} and also have ${files} in ${section.name} › Creative Title. Use only one: clear the typed title, or move the file to another folder.`
        : `${section.name} › Creative Title must hold one single-page file, but it has ${files}. Keep one single-page title there and move the rest to another folder.`);
    }
    const folders = CATEGORY_SEEDS.find((value) => value.key === section.key)?.folders ?? [];
    const rank = (key: string) => key === 'creative-title' ? -1 : folders.find((value) => value.key === key)?.sortOrder ?? Number.MAX_SAFE_INTEGER;
    section.subsections.sort((a, b) => rank(a.key) - rank(b.key) || a.key.localeCompare(b.key));
    for (const subsection of section.subsections) {
      subsection.items.sort((a, b) =>
        new Date(a.document.documentDate).getTime() - new Date(b.document.documentDate).getTime() ||
        new Date(a.document.createdAt).getTime() - new Date(b.document.createdAt).getTime() ||
        a.document._id.toString().localeCompare(b.document._id.toString()));
    }
  }
  return sections.filter(s => s.subsections.length > 0 || s.creativeTitle || (s.key === 'college-report' && hasReport));
}

export class PortfolioGeneratorService {
  constructor(
    private readonly database: DatabaseConnection | undefined,
    private readonly storage: ObjectStorage,
    private readonly loadFonts: PortfolioFontLoader = loadPortfolioFallbackFonts,
    private readonly observe?: ExportObserver,
    private readonly template: PortfolioTemplate = EFFECTIVE_PORTFOLIO_TEMPLATE,
  ) {}

  async generate(ownerId: Types.ObjectId, info: PortfolioExportInfo, format: 'pdf' | 'docx' = 'pdf'): Promise<Buffer> {
    const recordStart = performance.now();
    const repositories = this.repositories();
    const repository = repositories.documents;
    // Header facts come from the authenticated owner, never request fields or
    // another user's portfolio. Existing seven-field API/persistence is unchanged.
    const user = await repositories.users.findById(ownerId);
    const documents: DocumentRecord[] = [];
    let afterId: Types.ObjectId | undefined;
    for (;;) {
      const batch = await repository.listPortfolioBatchForOwner(ownerId, afterId);
      documents.push(...batch);
      if (documents.length > MAX_PORTFOLIO_DOCUMENTS) {
        throw tooLarge(`At most ${MAX_PORTFOLIO_DOCUMENTS} documents can be exported at once.`);
      }
      if (batch.length < 100) break;
      afterId = batch[batch.length - 1]!._id;
    }
    const effectiveTemplate = resolveEffectiveTemplate(this.template, info.templateOverrides);
    const reportEnabled = effectiveTemplate.sections.some(s => s.key === 'college-report' && s.enabled);
    const report = reportEnabled ? (await new CollegeReportService(this.database!).current(ownerId)).report : null;
    this.observe?.('records', performance.now() - recordStart);
    if (format === 'docx') return generatePortfolioDocx(documents, info, report, user?.program ?? '',
      (key) => this.fetchArtifactBytes(key), this.observe, effectiveTemplate);
    return this.generateFromDocuments(documents, info, report, user?.program ?? '', effectiveTemplate);
  }

  async generateFromDocuments(documents: readonly DocumentRecord[], info: PortfolioExportInfo, collegeReport: OfficialReportView | null = null, program = '', template?: PortfolioTemplate): Promise<Buffer> {
    if (documents.length > MAX_PORTFOLIO_DOCUMENTS) {
      throw tooLarge(`At most ${MAX_PORTFOLIO_DOCUMENTS} documents can be exported at once.`);
    }
    const effectiveTemplate = template ?? resolveEffectiveTemplate(this.template, info.templateOverrides);
    const sections = planPortfolioSections(documents, effectiveTemplate, info.creativeTitles, collegeReport !== null, Boolean(info.assessmentList?.length));
    const sourceBytes = sections.flatMap((s) => s.subsections.flatMap((sub) =>
      sub.items.flatMap((item) => item.attachments))).reduce((sum, att) => sum + att.sizeBytes, 0);
    if (sourceBytes > MAX_PORTFOLIO_TOTAL_SOURCE_BYTES) {
      throw tooLarge('Reduce source file sizes to a combined 50 MiB or less.');
    }
    const pdf = await PDFDocument.create();
    pdf.setTitle('GradPort Academic Portfolio');
    pdf.setAuthor(info.fullName);
    pdf.setCreator('GradPort Portfolio Builder');
    const fonts = await measureExport('fonts', this.observe, () => loadPortfolioFonts(pdf, effectiveTemplate.typography, this.loadFonts));
    const display = await loadDisplayFonts(pdf);
    const TEXT_LINES_PER_PAGE = textLinesPerPage(fonts.lineHeight);
    const pages: PlannedPage[] = [];
    const entries: TocEntry[] = [];
    let actualBytes = 0;

    const addPage = (page: PlannedPage) => {
      pages.push(page);
      if (pages.length > MAX_PORTFOLIO_TOTAL_PAGES) {
        throw tooLarge('The maximum is 150 pages including front matter. Reduce the document/page count.');
      }
    };
    const addFlow = (flow: PortfolioFlow) => { for (const items of flow.pages) addPage({ kind: 'flow', items }); };
    // Pass 1: measure all text and artifact pages using the same fonts as rendering.
    for (const page of await planStandardTitlePages(pdf, info, fonts, display, program, effectiveTemplate.titlePage)) addPage(page);

    const planSection = async (section: Section, chapter: number) => {
      entries.push({ title: chapterTitle(chapter, section.name), pageIndex: pages.length, level: 0 });
      // Each section opens on its own chapter page (lloyd, Dec 2026); an
      // uploaded Creative Title file comes right after it.
      const opening = chapterPage(section, chapter, effectiveTemplate.includeSectionHeaders);
      if (opening) addPage({ kind: 'chapter', plan: opening });
      for (const sub of section.subsections) {
        const named = isNamedFolder(section, sub), cover = sub.key === 'creative-title';
        if (listedFolder(section, sub)) entries.push({ title: sub.name, pageIndex: pages.length, level: 1 });
        if (named && effectiveTemplate.includeSectionHeaders) addPage({ kind: 'chapter', plan: folderPage(section, chapter, sub) });
        // Printed once, over the first file that has a page of our own.
        let folderTitle = named ? folderHeading(section, sub) : '';
        if (opensWithAssessmentList(section, sub, info)) {
          folderTitle = '';
          for (const list of assessmentListPages(info.assessmentList!, fonts)) addPage({ kind: 'text', lines: list });
        }
        for (const item of sub.items) {
          const doc = item.document;
          const titled = !cover && section.key !== 'curriculum-vitae' && doc.title !== section.name && doc.title !== sub.name;
          if (doc.title !== section.name && doc.title !== sub.name) entries.push({ title: doc.title, pageIndex: pages.length, level: 2 });
          if (opensWithProjectPage(section, sub, effectiveTemplate.includeSectionHeaders)) addPage({ kind: 'project', title: doc.title });
          let flow: PortfolioFlow | null = null;
          const openFlow = (): PortfolioFlow => {
            if (flow) return flow;
            flow = new PortfolioFlow(fonts);
            if (folderTitle) { flow.heading(folderTitle, { size: fonts.size + 3 }); flow.space(fonts.lineHeight); folderTitle = ''; }
            if (titled) { flow.heading(itemHeading(sub, doc.title)); flow.space(6); }
            return flow;
          };
          const closeFlow = () => { if (flow) addFlow(flow); flow = null; };
          let placed = false;
          const place = (artifact: Artifact, inline: boolean) => {
            if (inline) { const target = openFlow(); if (placed) target.space(12); target.artifact(artifact); placed = true; return; }
            closeFlow();
            addPage({ kind: 'full', artifact, cover });
          };
          for (const attachment of item.attachments) {
            const bytes = await measureExport('storage', this.observe, () => this.fetchArtifactBytes(attachment.objectKey));
            const artifactStart = performance.now();
            actualBytes += bytes.length;
            if (actualBytes > MAX_PORTFOLIO_TOTAL_SOURCE_BYTES) {
              throw tooLarge('Reduce source file sizes to a combined 50 MiB or less.');
            }
            if (attachment.fileKind === 'pdf') {
              try {
                const source = await PDFDocument.load(bytes);
                flattenExportForm(source);
                if (source.getPageCount() === 0) throw new Error('Empty PDF');
                if (sub.key === 'creative-title' && source.getPageCount() !== 1) throw new AppError(422,
                  'PORTFOLIO_CREATIVE_TITLE_AMBIGUOUS', creativeTitlePagesMessage(doc.title, section.name, source.getPageCount()));
                if (pages.length + source.getPageCount() > MAX_PORTFOLIO_TOTAL_PAGES) {
                  throw tooLarge('The maximum is 150 pages including front matter. Reduce the document/page count.');
                }
                for (const page of source.getPages()) {
                  // Embedding page content does not paint annotation appearances.
                  // Do not silently lose entered form answers, stamps or ink.
                  const hasVisibleAnnotations = page.node.Annots()?.asArray().some((ref) => {
                    const annotation = source.context.lookup(ref);
                    // Flatteners can leave dangling references to removed widgets.
                    // Only surviving dictionaries can have visible appearances.
                    return annotation instanceof PDFDict &&
                      annotation.get(PDFName.of('Subtype'))?.toString() !== '/Link';
                  });
                  if (hasVisibleAnnotations) {
                    throw new AppError(422, 'PORTFOLIO_ARTIFACT_UNSUPPORTED',
                      'A PDF contains unsupported annotations. Open it in a PDF reader, print to PDF with visible annotations, and upload that copy. Your original file is unchanged.');
                  }
                  // Preserve the source's visible page boundary, including a
                  // pre-existing CropBox, rather than revealing hidden margins.
                  const media = page.getMediaBox();
                  const crop = page.getCropBox();
                  const left = Math.max(media.x, crop.x);
                  const bottom = Math.max(media.y, crop.y);
                  const right = Math.min(media.x + media.width, crop.x + crop.width);
                  const top = Math.min(media.y + media.height, crop.y + crop.height);
                  if (right <= left || top <= bottom) throw new Error('Invalid page boundary');
                  const embedded = await pdf.embedPage(page, {
                    left, bottom, right, top,
                  });
                  place({ kind: 'pdf', page: embedded, rotation: ((page.getRotation().angle % 360) + 360) % 360 },
                    placesPdfInline(section.key, sub.key, source.getPageCount()));
                }
              } catch (error) {
                if (error instanceof AppError) throw error;
                throw new AppError(422, 'PORTFOLIO_ARTIFACT_CORRUPT', 'This portfolio file could not be processed.');
              }
            } else {
              try {
                const normalized = new Uint8Array(bytes);
                const image = bytes.subarray(0, 4).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47]))
                  ? await pdf.embedPng(normalized) : await pdf.embedJpg(normalized);
                place({ kind: 'image', image }, !cover);
              } catch (error) {
                if (error instanceof AppError) throw error;
                throw new AppError(422, 'PORTFOLIO_ARTIFACT_CORRUPT', 'This portfolio file could not be processed.');
              }
            }
            this.observe?.(attachment.fileKind === 'pdf' ? 'pdf-evidence' : 'image-evidence', performance.now() - artifactStart);
          }
          const description = exportDescription(doc), reflection = doc.reflection?.trim();
          for (const [label, text] of [['Description:', description], ['Reflection:', reflection]] as const) {
            if (!text) continue;
            const target = openFlow();
            target.space(fonts.lineHeight);
            target.heading(label);
            target.prose(text);
          }
          closeFlow();
        }
      }
    };
    const tocIndex = pages.length;
    for (const [index, section] of sections.entries()) {
      await planSection(section, index);
      if (section.key === 'college-report' && collegeReport) {
        for (const plan of await measureExport('questionnaire-plan', this.observe, () => collegeReportPages(collegeReport, fonts, effectiveTemplate.collegeReport))) addPage({ kind: 'questionnaire', plan });
      }
    }

    // Wrapped TOC rows reserve a fixed page-number column. Page-number digits do
    // not affect wrapping, so the resulting page count is stable in two passes.
    const TOC_INDENT = 36, tocHeading = 2, tocCapacity = TEXT_LINES_PER_PAGE - tocHeading;
    const tocPages: TocLine[][] = effectiveTemplate.includeTableOfContents ? [[]] : [];
    for (const entry of effectiveTemplate.includeTableOfContents ? entries : []) {
      const indent = entry.level * TOC_INDENT, bold = entry.level === 0;
      const rows = wrapPortfolioText(entry.title, bold ? fonts.bold : fonts.regular, CONTENT_WIDTH - indent - 36, fonts.size);
      let page = tocPages[tocPages.length - 1]!;
      const gap = entry.level === 0 && page.length ? 1 : 0;
      // Keep a wrapped title together, and a chapter with its first entry.
      const following = entry.level === 0 ? 1 : 0;
      if (page.length && page.length + gap + rows.length + following > tocCapacity && rows.length + following <= tocCapacity) tocPages.push(page = []);
      else if (gap) page.push({ text: '', bold: false, indent: 0 });
      for (const [index, text] of rows.entries()) {
        if (page.length >= tocCapacity) tocPages.push(page = []);
        page.push({ text, bold, indent, ...(index === rows.length - 1 ? { target: entry.pageIndex } : {}) });
      }
    }
    if (pages.length + tocPages.length > MAX_PORTFOLIO_TOTAL_PAGES) {
      throw tooLarge('The maximum is 150 pages including front matter. Reduce the document/page count.');
    }

    // Pass 2: insert the measured TOC after Standard Title; each Creative Title
    // remains inside its category immediately before that category's evidence.
    const black = rgb(0, 0, 0);
    type Page = ReturnType<PDFDocument['addPage']>;
    const drawLines = (page: Page, content: readonly TextLine[], top: number = L.height - L.top) => content.forEach((line, index) => {
      const y = top - fonts.size - index * fonts.lineHeight;
      if (line.marker) page.drawText(line.marker, { x: L.left + (line.markerIndent ?? 0), y, size: fonts.size, font: fonts.regular, color: black });
      page.drawText(line.text, { x: L.left + line.indent, y, size: fonts.size, font: line.bold ? fonts.bold : fonts.regular, color: black });
    });
    const drawCentered = (page: Page, text: string, y: number, size: number, bold: boolean) => {
      const font = bold ? fonts.bold : fonts.regular;
      page.drawText(text, { x: L.left + (CONTENT_WIDTH - font.widthOfTextAtSize(text, size)) / 2, y, size, font, color: black });
    };
    const drawProjectPage = (page: Page, title: string) => {
      const lines = wrapPortfolioText(title, fonts.bold, CONTENT_WIDTH, fonts.size * 2), advance = fonts.size * 2.4;
      let y = L.height / 2 + (lines.length * advance) / 2;
      for (const line of lines) { y -= advance; drawCentered(page, line, y, fonts.size * 2, true); }
      drawCentered(page, 'Project', y - fonts.size * 2, fonts.size * 1.4, false);
    };
    /** Contents pages, chapter pages and covers stay clean, like the title page. */
    const pageNumber = (page: Page) => {
      const label = String(pdf.getPageCount());
      page.drawText(label, { x: page.getWidth() - L.right - fonts.regular.widthOfTextAtSize(label, NUMBER_SIZE), y: NUMBER_Y, size: NUMBER_SIZE, font: fonts.regular, color: black });
    };
    const cover = pages.some(page => page.kind === 'chapter') ? await embedChapterCover(pdf) : null;
    for (let index = 0; index <= pages.length; index++) {
      if (index === tocIndex) {
        for (const tocLines of tocPages) {
          const page = pdf.addPage([L.width, L.height]);
          drawCentered(page, 'Table of Contents', L.height - L.top - fonts.size, fonts.size, true);
          const top = L.height - L.top - tocHeading * fonts.lineHeight;
          drawLines(page, tocLines, top);
          tocLines.forEach((line, row) => {
            if (line.target === undefined) return;
            const target = String(line.target + 1 + (line.target >= tocIndex ? tocPages.length : 0));
            const y = top - fonts.size - row * fonts.lineHeight;
            const numberX = L.width - L.right - fonts.regular.widthOfTextAtSize(target, fonts.size);
            page.drawText(target, { x: numberX, y, size: fonts.size, font: fonts.regular, color: black });
            // Dot leaders from the entry to its page number.
            const textEnd = L.left + line.indent + (line.bold ? fonts.bold : fonts.regular).widthOfTextAtSize(line.text, fonts.size);
            const dot = fonts.regular.widthOfTextAtSize('.', fonts.size), right = L.width - L.right - 30;
            const count = Math.floor((right - (textEnd + 8)) / dot);
            if (count >= 3) page.drawText('.'.repeat(count), { x: right - count * dot, y, size: fonts.size, font: fonts.regular, color: black });
          });
        }
      }
      const planned = pages[index];
      if (!planned) break;
      if (planned.kind === 'full') {
        const size = artifactSize(planned.artifact);
        const page = pdf.addPage(size.width > size.height ? [L.height, L.width] : [L.width, L.height]);
        const bottom = planned.cover ? 0 : FULL_PAGE_BOTTOM, room = page.getHeight() - bottom;
        // Pages are never enlarged; a cover fills its sheet.
        const scale = Math.min(page.getWidth() / size.width, room / size.height, planned.cover ? Infinity : 1);
        const width = size.width * scale, height = size.height * scale;
        drawArtifact(page, planned.artifact, { x: (page.getWidth() - width) / 2, y: bottom + (room - height) / 2, width, height });
        if (!planned.cover) pageNumber(page);
        continue;
      }
      const page = pdf.addPage([L.width, L.height]);
      if (planned.kind === 'title') drawStandardTitlePage(page, planned);
      else if (planned.kind === 'chapter') drawChapterPage(page, cover!, planned.plan, display, fonts);
      else if (planned.kind === 'project') drawProjectPage(page, planned.title);
      else {
        if (planned.kind === 'questionnaire') drawCollegeReportPage(page, planned.plan, fonts);
        else if (planned.kind === 'flow') drawFlowPage(page, planned.items);
        else drawLines(page, planned.lines);
        pageNumber(page);
      }
    }
    return Buffer.from(await measureExport('pdf-save', this.observe, () => pdf.save()));
  }

  private async fetchArtifactBytes(objectKey: string): Promise<Buffer> {
    try {
      const stream = await this.storage.get(objectKey);
      const chunks: Buffer[] = [];
      let total = 0;
      for await (const chunk of stream) {
        const buffer = Buffer.isBuffer(chunk) ? chunk :
          typeof chunk === 'string' || chunk instanceof Uint8Array ? Buffer.from(chunk) : null;
        if (!buffer) throw new Error('Unreadable stream');
        total += buffer.length;
        if (total > MAX_ARTIFACT_FILE_BYTES) throw tooLarge('Each source file must be 15 MiB or less.');
        chunks.push(buffer);
      }
      return Buffer.concat(chunks, total);
    } catch (error) {
      if (error instanceof AppError) throw error;
      throw new AppError(422, 'PORTFOLIO_ARTIFACT_MISSING', 'One of your portfolio files could not be retrieved.');
    }
  }

  private repositories() {
    const connection = this.database?.mongooseConnection;
    if (this.database?.status !== 'connected' || connection === undefined) {
      throw new AppError(503, 'DOCUMENT_UNAVAILABLE', 'Database is temporarily unavailable.');
    }
    return createRepositories(connection);
  }
}
