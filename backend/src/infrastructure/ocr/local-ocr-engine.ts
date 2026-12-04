import { createRequire } from 'node:module';
import { dirname, join, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  getDocument,
  PasswordResponses,
  VerbosityLevel,
} from 'pdfjs-dist/legacy/build/pdf.mjs';
import Tesseract from 'tesseract.js';
import sharp, { type Sharp } from 'sharp';
import {
  OcrEngineError,
  type OcrEngine,
  type OcrExtraction,
  type OcrInput,
  type OcrMemorySample,
  type OcrPageText,
  type OcrTiming,
} from './ocr-engine.js';
import {
  applyNameReading,
  chooseConsensusReading,
  collapseLetterSpacing,
  findNameLineRegion,
  NAME_RESCUE_FILTERS,
  NAME_RESCUE_HEIGHTS,
  stripJunkWords,
  type LineReading,
} from './ocr-refinement.js';

const require = createRequire(import.meta.url);
const englishData = require('@tesseract.js-data/eng') as {
  readonly langPath: string;
  readonly gzip: boolean;
};
const pdfPackageRoot = dirname(require.resolve('pdfjs-dist/package.json'));
const pdfCharacterMapsUrl = pathToFileURL(`${join(pdfPackageRoot, 'cmaps')}${sep}`).href;
const pdfStandardFontsUrl = pathToFileURL(
  `${join(pdfPackageRoot, 'standard_fonts')}${sep}`,
).href;

// Bound libvips memory and thread arenas on memory-constrained Render instances
sharp.cache(false);
sharp.concurrency(1);

export const OCR_PROCESSING_TIMEOUT_MS = 45_000;
// Dedicated PDF segmentation budget; ordinary image/document OCR stays at 45s.
export const COMPILED_ANALYSIS_TIMEOUT_MS = 90_000;
export const COMPILED_MAX_RASTER_DIMENSION = 1024;
export const OCR_MAX_IMAGE_PIXELS = 25_000_000;
export const OCR_MAX_PDF_PAGES = 100;
export const OCR_MAX_PDF_FALLBACK_PAGES = 10;
export const OCR_MAX_TEXT_LENGTH = 200_000;
export const OCR_MAX_WORKING_DIMENSION = 2000;
export const OCR_MIN_UPSCALE_DIMENSION = 1000;
/** Small images are enlarged up to this factor (towards OCR_MAX_WORKING_DIMENSION). */
export const OCR_MAX_UPSCALE_FACTOR = 4;
/** Enlargements smaller than this are skipped; they cost time without helping. */
export const OCR_MIN_UPSCALE_FACTOR = 1.25;

export interface ImageDimensions {
  readonly width: number;
  readonly height: number;
}

export interface OcrBBox {
  readonly x0: number;
  readonly y0: number;
  readonly x1: number;
  readonly y1: number;
}

export interface OcrWordInfo {
  readonly text: string;
  readonly confidence: number;
  readonly bbox?: OcrBBox | undefined;
}

export interface OcrLineInfo {
  readonly text: string;
  readonly confidence: number;
  readonly bbox?: OcrBBox | undefined;
  readonly words?: readonly OcrWordInfo[] | undefined;
  /** True when the text came from the dedicated name-line re-read. */
  readonly rescued?: boolean | undefined;
}

export interface OcrCandidate {
  readonly text: string;
  readonly confidence: number;
  readonly pass: 'auto' | 'color-aware' | 'sparse' | 'thresholded';
  readonly lines?: readonly OcrLineInfo[] | undefined;
}

interface WorkerWithOutput {
  recognize(
    image: Tesseract.ImageLike,
    options?: Record<string, unknown>,
    output?: Record<string, boolean>,
  ): Promise<{ data: { text: string; confidence: number; blocks?: unknown[] } }>;
}

function parseBBox(obj: unknown): OcrBBox | undefined {
  if (typeof obj !== 'object' || obj === null) return undefined;
  const b = obj as Record<string, unknown>;
  if (
    typeof b.x0 === 'number' &&
    typeof b.y0 === 'number' &&
    typeof b.x1 === 'number' &&
    typeof b.y1 === 'number'
  ) {
    return { x0: b.x0, y0: b.y0, x1: b.x1, y1: b.y1 };
  }
  return undefined;
}

function parseWords(words?: unknown[]): OcrWordInfo[] | undefined {
  if (!Array.isArray(words)) return undefined;
  const result: OcrWordInfo[] = [];
  for (const w of words) {
    if (typeof w !== 'object' || w === null) continue;
    const wObj = w as Record<string, unknown>;
    if (typeof wObj.text === 'string') {
      result.push({
        text: wObj.text,
        confidence: typeof wObj.confidence === 'number' ? wObj.confidence : 0,
        bbox: parseBBox(wObj.bbox),
      });
    }
  }
  return result.length > 0 ? result : undefined;
}

export function extractLinesInfo(blocks?: unknown[]): OcrLineInfo[] {
  if (!blocks || !Array.isArray(blocks)) return [];
  const lines: OcrLineInfo[] = [];
  for (const block of blocks) {
    if (typeof block !== 'object' || block === null) continue;
    const paragraphs = (block as { paragraphs?: unknown[] }).paragraphs;
    if (!Array.isArray(paragraphs)) continue;
    for (const paragraph of paragraphs) {
      if (typeof paragraph !== 'object' || paragraph === null) continue;
      const pLines = (paragraph as { lines?: unknown[] }).lines;
      if (!Array.isArray(pLines)) continue;
      for (const line of pLines) {
        if (typeof line !== 'object' || line === null) continue;
        const lineObj = line as Record<string, unknown>;
        if (typeof lineObj.text === 'string') {
          lines.push({
            text: lineObj.text,
            confidence: typeof lineObj.confidence === 'number' ? lineObj.confidence : 0,
            bbox: parseBBox(lineObj.bbox),
            words: parseWords(lineObj.words as unknown[]),
          });
        }
      }
    }
  }
  return lines;
}

export function cleanAnchorLine(lineText: string): string {
  const trimmed = lineText.trim();
  const anchorMatch = trimmed.match(
    /\b((?:Certificate\s+No\.?|Cert\.?\s+No\.?|ID|Ref(?:\.?|\s+No\.?)|Serial\s+No\.?)[:\s]+[A-Z0-9-]+)\b/i,
  );
  if (anchorMatch && anchorMatch[1]) {
    const anchor = anchorMatch[1].trim();
    if (trimmed !== anchor && trimmed.length > anchor.length) {
      return anchor;
    }
  }
  return trimmed;
}

export function isExemptLine(lineText: string): boolean {
  const trimmed = lineText.trim();
  if (trimmed.length === 0) return true;

  // 1. Dates (4-digit year, month names, numeric dates)
  if (/\b(19|20)\d{2}\b/.test(trimmed)) return true;
  if (
    /\b(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec)\b/i.test(
      trimmed,
    )
  ) {
    return true;
  }
  if (/\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b/.test(trimmed)) return true;

  // 2. IDs, serials, and reference numbers
  if (/\b(id|no|number|ref|reference|serial|code|cert|certificate no)\b/i.test(trimmed)) {
    return true;
  }
  if (/\b[A-Z0-9]{2,}-[A-Z0-9-]+\b/.test(trimmed)) return true;

  // 3. Legitimate Certificate / Academic / Professional Roles and Terms
  if (
    /\b(dean|president|director|registrar|chancellor|provost|chairman|chairperson|secretary|head|principal|instructor|professor|prof|dr|engr|atty|mr|ms|mrs|lead|manager|coordinator|supervisor|officer)\b/i.test(
      trimmed,
    )
  ) {
    return true;
  }
  if (
    /\b(certificate|diploma|completion|achievement|recognition|participation|attendance|award|conferred|honors|degree|bachelor|master|doctor|seminar|training|workshop|course|university|college|school|institute|presented|awarded|conducted|organized|sponsored|issued|certified)\b/i.test(
      trimmed,
    )
  ) {
    return true;
  }

  // 4. Strong Plausible Real Names:
  // Rule A: Honorific + Name
  if (/\b(Dr|Engr|Atty|Prof|Hon|Mr|Mrs|Ms)\.?\s+[A-Z][a-z]+(\s+[A-Z][a-z]+)*/i.test(trimmed)) {
    return true;
  }
  // Rule B: Structured 2-to-4 word TitleCase name
  const words = trimmed.split(/\s+/);
  if (words.length >= 2 && words.length <= 4) {
    const isStrictTitleCase = words.every(
      (w) => /^[A-Z][a-z]{1,20}$/.test(w) || /^[A-Z]\.?$/.test(w),
    );
    if (isStrictTitleCase) return true;

    // Rule C: Structured 2-to-4 word All-Caps name (e.g. JUAN DELA CRUZ)
    const isStrictAllCaps = words.every(
      (w) => /^[A-Z]{2,20}$/.test(w) || /^[A-Z]\.?$/.test(w),
    );
    if (isStrictAllCaps) return true;
  }

  return false;
}

export function isDecorativeNoise(
  lineOrText: string | OcrLineInfo,
  confidenceParam?: number,
  dimensions?: ImageDimensions,
): boolean {
  const lineText = typeof lineOrText === 'string' ? lineOrText : lineOrText.text;
  const confidence =
    typeof lineOrText === 'string'
      ? (confidenceParam ?? 0)
      : lineOrText.confidence;
  const lineObj = typeof lineOrText === 'object' ? lineOrText : undefined;
  if (lineObj?.rescued) return false;

  const cleaned = cleanAnchorLine(lineText);
  if (isExemptLine(cleaned)) return false;

  const trimmed = cleaned.trim();
  if (trimmed.length === 0) return false;

  // Short single/two-character lines that are not 2-4 digit numbers
  if (trimmed.length <= 2 && !/^\d{2,4}$/.test(trimmed)) {
    return true;
  }

  // Math or symbol artifacts commonly produced by decorative lines or cursive signatures
  const hasSymbolArtifact = /[=~_+*#<>|\\]/.test(trimmed);
  if (hasSymbolArtifact && !/\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b/.test(trimmed)) {
    return true;
  }

  // Alphanumeric ratio (< 50% alphanumeric when whitespace collapsed)
  const collapsed = trimmed.replace(/\s+/g, ' ');
  const alphanumericCount = (collapsed.match(/[a-zA-Z0-9]/g) || []).length;
  if (alphanumericCount === 0 || alphanumericCount / collapsed.length < 0.5) {
    return true;
  }

  // Outer margin check (outer 4% of image boundary)
  let isOuterMargin = false;
  if (lineObj?.bbox && dimensions && dimensions.width > 0 && dimensions.height > 0) {
    const bbox = lineObj.bbox;
    isOuterMargin =
      bbox.y1 < dimensions.height * 0.04 ||
      bbox.y0 > dimensions.height * 0.96 ||
      bbox.x1 < dimensions.width * 0.04 ||
      bbox.x0 > dimensions.width * 0.96;
    if (isOuterMargin && (trimmed.length < 15 || confidence < 75)) {
      return true;
    }
  }

  // Signature region check (lower 35% of page: y > 0.65 * H)
  if (lineObj?.bbox && dimensions && dimensions.height > 0) {
    const isLowerRegion = lineObj.bbox.y0 > dimensions.height * 0.65;
    if (isLowerRegion) {
      if (lineObj.words && lineObj.words.length > 0) {
        const avgWordConf =
          lineObj.words.reduce((sum, w) => sum + w.confidence, 0) / lineObj.words.length;
        if (avgWordConf < 70 && trimmed.length < 35) {
          return true;
        }
      } else if (confidence < 60 && trimmed.length < 35) {
        return true;
      }
    }
  }

  // Preserved if confidence is >= 50 unless symbol noise or margin geometry
  if (confidence >= 50) {
    if (isOuterMargin && trimmed.length < 15) {
      return true;
    }
    return false;
  }

  // Low confidence (< 50) and short line (< 35 chars)
  if (confidence < 45 && trimmed.length < 35) {
    return true;
  }

  return false;
}

export function cleanOcrText(
  rawText: string,
  linesInfo?: readonly OcrLineInfo[],
  dimensions?: ImageDimensions,
): string {
  // Normalize unprintable control characters
  const sanitized = rawText
    // eslint-disable-next-line no-control-regex
    .replace(/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/g, '')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n');

  let rawLines = sanitized.split('\n');

  // Filter decorative noise lines when line confidence information is available
  if (linesInfo && linesInfo.length > 0) {
    const filteredLines: string[] = [];
    for (const rawLine of linesInfo) {
      // Drop logo/signature artifacts word by word first ("a Nebula
      // Corporation", a stray "EN" beside a signatory) so the rest of the
      // line is judged on its real words.
      const line = stripJunkWords(rawLine);
      if (line.text.trim().length === 0) continue;
      if (!isDecorativeNoise(line, line.confidence, dimensions)) {
        filteredLines.push(cleanAnchorLine(line.text));
      }
    }
    if (filteredLines.length > 0) {
      rawLines = filteredLines.join('\n').split('\n');
    }
  }

  const cleanedLines: string[] = [];
  let i = 0;
  while (i < rawLines.length) {
    const current = rawLines[i]!;
    const anchorCleaned = cleanAnchorLine(current);
    const trimmed = anchorCleaned.trim();
    if (trimmed.length === 0) {
      cleanedLines.push('');
      i += 1;
      continue;
    }

    // Drop lines that contain only non-alphanumeric noise symbols
    const collapsedCurrent = trimmed.replace(/[\t ]+/g, ' ');
    const hasAlphaNumeric = /[a-zA-Z0-9]/.test(collapsedCurrent);
    if (!hasAlphaNumeric && collapsedCurrent.length < 10) {
      i += 1;
      continue;
    }

    // Multi-column signatory pairing
    // e.g. "Maria Santos       John Lloyd Lomugdang" followed by "Program Director       Project Lead"
    const columnParts = (line: string) =>
      line.split(/\s{3,}|\t+/).map((s) => s.trim()).filter((s) => /[\p{L}\p{N}]/u.test(s));
    const currentParts = columnParts(current);
    const nextLine = i + 1 < rawLines.length ? rawLines[i + 1] : undefined;
    const nextParts = nextLine ? columnParts(nextLine) : [];

    if (currentParts.length >= 2 && currentParts.length === nextParts.length) {
      for (let col = 0; col < currentParts.length; col += 1) {
        cleanedLines.push(currentParts[col]!);
        cleanedLines.push(nextParts[col]!);
      }
      i += 2;
      continue;
    }

    if (currentParts.length >= 2) {
      for (const part of currentParts) {
        cleanedLines.push(part);
      }
      i += 1;
      continue;
    }

    cleanedLines.push(collapsedCurrent);
    i += 1;
  }

  return cleanedLines
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

export function usableCharCount(text: string): number {
  return text.replace(/\s+/g, '').length;
}

export function selectBestCandidate(candidates: readonly OcrCandidate[]): OcrCandidate {
  if (candidates.length === 0) {
    throw new Error('No OCR candidates to select from');
  }
  if (candidates.length === 1) {
    return candidates[0]!;
  }

  const standardCand = candidates.find((c) => c.pass === 'auto');
  const colorCand = candidates.find((c) => c.pass === 'color-aware');

  if (standardCand && colorCand) {
    const stdChars = usableCharCount(standardCand.text);
    const colorChars = usableCharCount(colorCand.text);

    // Guard: If color-aware candidate lost more than 25% of usable characters,
    // legitimate colored text may have been suppressed. Fall back to standard!
    if (stdChars > 0 && colorChars < stdChars * 0.75) {
      return standardCand;
    }
  }

  let best = candidates[0]!;
  for (let i = 1; i < candidates.length; i++) {
    const next = candidates[i]!;
    const bestChars = usableCharCount(best.text);
    const nextChars = usableCharCount(next.text);

    if (bestChars === 0 && nextChars > 0) {
      best = next;
      continue;
    }
    if (nextChars === 0 && bestChars > 0) {
      continue;
    }

    const confDiff = next.confidence - best.confidence;
    if (confDiff > 3) {
      best = next;
    } else if (confDiff < -3) {
      continue;
    } else {
      if (nextChars > bestChars * 1.15 && nextChars - bestChars >= 10) {
        best = next;
      } else if (bestChars > nextChars * 1.15 && bestChars - nextChars >= 10) {
        continue;
      } else if (confDiff > 0) {
        best = next;
      }
    }
  }
  return best;
}

/**
 * Scale factor that brings an image to a size Tesseract reads well. Web
 * thumbnails and screenshots of certificates are often 400-900px wide, which
 * leaves body text only 5-8px tall; LSTM recognition is far more accurate
 * when the page is about 2000px on its longest edge (text roughly 20-30px).
 */
export function ocrWorkingScale(dimensions: ImageDimensions): number {
  const longestEdge = Math.max(dimensions.width, dimensions.height);
  if (longestEdge > OCR_MAX_WORKING_DIMENSION) return OCR_MAX_WORKING_DIMENSION / longestEdge;
  let scale = Math.min(OCR_MAX_UPSCALE_FACTOR, OCR_MAX_WORKING_DIMENSION / longestEdge);
  // Stay under the decoded pixel budget.
  const pixelLimitedScale = Math.sqrt(OCR_MAX_IMAGE_PIXELS / (dimensions.width * dimensions.height));
  scale = Math.min(scale, pixelLimitedScale);
  return scale >= OCR_MIN_UPSCALE_FACTOR ? scale : 1;
}

function resizeForOcr(pipeline: Sharp, dimensions: ImageDimensions): Sharp {
  const scale = ocrWorkingScale(dimensions);
  if (scale === 1) return pipeline;
  if (scale < 1) {
    return pipeline.resize({
      width: OCR_MAX_WORKING_DIMENSION,
      height: OCR_MAX_WORKING_DIMENSION,
      fit: 'inside',
      withoutEnlargement: true,
    });
  }
  // Lanczos keeps glyph edges crisp when enlarging; no extra sharpening is
  // applied afterwards because it amplified JPEG ringing into false strokes.
  // A square bounding box keeps this correct when EXIF rotation swaps width
  // and height (the header dimensions are pre-rotation).
  const target = Math.round(Math.max(dimensions.width, dimensions.height) * scale);
  return pipeline.resize({ width: target, height: target, fit: 'inside', kernel: 'lanczos3' });
}

export async function preprocessOcrImage(
  contents: Buffer,
  dimensions: ImageDimensions,
): Promise<Buffer> {
  return await resizeForOcr(sharp(contents).rotate(), dimensions)
    .grayscale()
    .normalize()
    .png()
    .toBuffer();
}

export async function preprocessOcrColorAware(
  contents: Buffer,
  dimensions: ImageDimensions,
): Promise<Buffer> {
  const pipeline = resizeForOcr(
    sharp(contents).rotate().removeAlpha().toColourspace('srgb'),
    dimensions,
  );

  const { data, info } = await pipeline.raw().toBuffer({ resolveWithObject: true });
  const channels = info.channels;
  const pixelCount = info.width * info.height;

  for (let i = 0; i < pixelCount; i += 1) {
    const idx = i * channels;
    const r = data[idx]!;
    const g = data[idx + 1]!;
    const b = data[idx + 2]!;

    const isDarkInk =
      (r <= 90 && g <= 90 && b <= 100) ||
      (b >= r && r <= 100) ||
      (g <= 90 && (r <= 140 || b <= 50));

    if (!isDarkInk) {
      const isWarmOrnament =
        r >= 130 &&
        g >= 100 &&
        r >= b + 35 &&
        g >= b + 15;

      if (isWarmOrnament) {
        data[idx] = 255;
        data[idx + 1] = 255;
        data[idx + 2] = 255;
      }
    }
  }

  return await sharp(data, {
    raw: {
      width: info.width,
      height: info.height,
      channels: info.channels,
    },
  })
    .grayscale()
    .normalize()
    .png()
    .toBuffer();
}

export async function binarizeOcrImage(preprocessedBuffer: Buffer): Promise<Buffer> {
  return await sharp(preprocessedBuffer).threshold(128).png().toBuffer();
}

interface OcrWorkerSession {
  getWorker(
    isTimedOut: () => boolean,
  ): Promise<Awaited<ReturnType<typeof Tesseract.createWorker>>>;
  terminate(): Promise<void>;
}

export class LocalOcrEngine implements OcrEngine {
  private activeJobs = 0;
  private readonly activeDocumentIds = new Set<string>();
  public lastExecutedPassCount = 0;
  public lastExecutedCandidates: readonly OcrCandidate[] = [];

  constructor(
    private readonly timeoutMs = OCR_PROCESSING_TIMEOUT_MS,
    private readonly maxConcurrentJobs = 1,
    private readonly onTiming?: (timing: OcrTiming) => void,
    private readonly onMemory?: (sample: OcrMemorySample) => void,
  ) {}

  private sampleMemory(
    phase: OcrMemorySample['phase'],
    startedAt: number,
    pageNumber?: number,
    passNumber?: number,
  ): void {
    if (!this.onMemory) return;
    const usage = process.memoryUsage();
    this.onMemory({
      phase,
      rss: usage.rss,
      heapUsed: usage.heapUsed,
      external: usage.external,
      arrayBuffers: usage.arrayBuffers ?? 0,
      pageNumber,
      passNumber,
      elapsedMs: Math.round(performance.now() - startedAt),
    });
  }

  isBusy(): boolean {
    return this.activeJobs >= this.maxConcurrentJobs;
  }

  async extract(input: OcrInput): Promise<OcrExtraction> {
    if (input.documentId && this.activeDocumentIds.has(input.documentId)) {
      throw new OcrEngineError('unavailable');
    }
    if (this.activeJobs >= this.maxConcurrentJobs) {
      throw new OcrEngineError('busy');
    }
    this.activeJobs += 1;
    if (input.documentId) {
      this.activeDocumentIds.add(input.documentId);
    }
    try {
      if (input.fileKind === 'image') return await this.extractImage(input.contents);
      return await this.extractPdf(input.contents, input.profile);
    } finally {
      this.activeJobs -= 1;
      if (input.documentId) {
        this.activeDocumentIds.delete(input.documentId);
      }
    }
  }

  protected async extractImage(
    inputContents: Buffer,
    timeoutMs = this.timeoutMs,
    onPass?: (ms: number) => void,
    profile?: OcrInput['profile'],
    pageNumber?: number,
    analysisStartedAt = performance.now(),
    workerSession?: OcrWorkerSession,
  ): Promise<OcrExtraction> {
    let rawContents: Buffer | null = inputContents;
    const deadline = Date.now() + timeoutMs;
    const dimensions = imageDimensions(rawContents);
    if (dimensions === null) throw new OcrEngineError('invalid-image');
    if (dimensions.width * dimensions.height > OCR_MAX_IMAGE_PIXELS) {
      throw new OcrEngineError('image-too-large');
    }

    let preprocessedBuffer: Buffer | null = null;
    try {
      // Compiled pages are already raster-bounded; do not upscale small pages
      // again using the full-quality image-upload preprocessing profile.
      preprocessedBuffer = profile === 'compiled-analysis'
        ? await sharp(rawContents).grayscale().normalize().sharpen().png().toBuffer()
        : await preprocessOcrImage(rawContents, dimensions);
      if (profile === 'compiled-analysis') {
        rawContents = null;
      }
    } catch (error) {
      rawContents = null;
      throw new OcrEngineError('invalid-image', { cause: error });
    }
    if (Date.now() >= deadline) {
      rawContents = null;
      preprocessedBuffer = null;
      throw new OcrEngineError('timeout');
    }
    // Tesseract reports boxes in the coordinates of the (possibly enlarged)
    // image it read, so geometry checks must use that image's size.
    const ocrDimensions = await workingDimensions(preprocessedBuffer, dimensions);
    // Kept for the name-line re-read; released as soon as OCR finishes.
    let nameRescueSource: Buffer | null = profile === 'compiled-analysis' ? null : preprocessedBuffer;

    let localWorker: Awaited<ReturnType<typeof Tesseract.createWorker>> | undefined;
    let timedOut = false;
    let localTerminated = false;
    const terminateOnAbort = async () => {
      if (workerSession !== undefined) {
        await workerSession.terminate();
        return;
      }
      if (localWorker === undefined || localTerminated) return;
      localTerminated = true;
      await localWorker.terminate().catch(() => undefined);
      this.sampleMemory('after-worker-cleanup', analysisStartedAt, pageNumber);
    };
    const terminateAfterPage = async () => {
      if (workerSession !== undefined) return;
      await terminateOnAbort();
    };
    const operation = (async () => {
      const worker = workerSession !== undefined
        ? await workerSession.getWorker(() => timedOut)
        : (localWorker = await Tesseract.createWorker('eng', Tesseract.OEM.LSTM_ONLY, {
            langPath: englishData.langPath,
            gzip: englishData.gzip,
            cacheMethod: 'none',
          }));
      if (timedOut) {
        await terminateOnAbort();
        throw new OcrEngineError('timeout');
      }

      await worker.setParameters({
        preserve_interword_spaces: '1',
        tessedit_pageseg_mode: Tesseract.PSM.AUTO,
      });
      if (timedOut) {
        await terminateOnAbort();
        throw new OcrEngineError('timeout');
      }

      const candidates: OcrCandidate[] = [];

      // Pass 1: PSM.AUTO on preprocessed image
      this.sampleMemory('before-ocr-pass', analysisStartedAt, pageNumber, 1);
      const pass1Started = performance.now();
      const result1 = await (worker as unknown as WorkerWithOutput).recognize(
        preprocessedBuffer as unknown as Tesseract.ImageLike,
        {},
        { text: true, blocks: true },
      );
      onPass?.(Math.round(performance.now() - pass1Started));
      this.sampleMemory('after-ocr-pass', analysisStartedAt, pageNumber, 1);
      if (timedOut) {
        await terminateOnAbort();
        throw new OcrEngineError('timeout');
      }
      const cand1: OcrCandidate = {
        text: result1.data.text,
        confidence: result1.data.confidence,
        pass: 'auto',
        lines: extractLinesInfo(result1.data.blocks),
      };
      candidates.push(cand1);

      // Fast path: Pass 1 is sufficient if confident, sufficient length, and has no decorative noise lines
      const cand1Lines = cand1.lines ?? [];
      const hasNoiseLines = cand1Lines.some((l) =>
        isDecorativeNoise(stripJunkWords(l), l.confidence, ocrDimensions),
      );
      const isPass1Sufficient = profile === 'compiled-analysis'
        ? hasSufficientCompiledCandidate(cand1, ocrDimensions)
        : cand1.confidence >= 85 && usableCharCount(cand1.text) >= 8 && !hasNoiseLines;

      if (isPass1Sufficient) {
        preprocessedBuffer = null;
        rawContents = null;
      } else if (profile === 'compiled-analysis') {
        // Segmentation needs readable boundary evidence, not every screenshot label.
        // Reuse the bounded raster for ONE targeted sparse-layout fallback. No
        // color suppression, repeated AUTO pass, or concatenation of alternatives.
        await worker.setParameters({ tessedit_pageseg_mode: Tesseract.PSM.SPARSE_TEXT });
        if (timedOut) {
          await terminateOnAbort();
          throw new OcrEngineError('timeout');
        }
        this.sampleMemory('before-ocr-pass', analysisStartedAt, pageNumber, 2);
        const passStarted = performance.now();
        const result = await (worker as unknown as WorkerWithOutput).recognize(
          preprocessedBuffer as unknown as Tesseract.ImageLike, {}, { text: true, blocks: true },
        );
        preprocessedBuffer = null;
        onPass?.(Math.round(performance.now() - passStarted));
        this.sampleMemory('after-ocr-pass', analysisStartedAt, pageNumber, 2);
        if (timedOut) {
          await terminateOnAbort();
          throw new OcrEngineError('timeout');
        }
        candidates.push({ text: result.data.text, confidence: result.data.confidence,
          pass: 'sparse', lines: extractLinesInfo(result.data.blocks) });
      } else {
        // Pass 2: Color-aware preprocessing with PSM.AUTO
        let colorAwareBuffer: Buffer;
        try {
          colorAwareBuffer = await preprocessOcrColorAware(rawContents!, dimensions);
        } catch {
          colorAwareBuffer = preprocessedBuffer!;
        } finally {
          rawContents = null;
        }
        if (colorAwareBuffer !== preprocessedBuffer) {
          preprocessedBuffer = null;
        }
        if (timedOut) {
          await terminateOnAbort();
          throw new OcrEngineError('timeout');
        }
        this.sampleMemory('before-ocr-pass', analysisStartedAt, pageNumber, 2);
        const pass2Started = performance.now();
        const result2 = await (worker as unknown as WorkerWithOutput).recognize(
          colorAwareBuffer as unknown as Tesseract.ImageLike,
          {},
          { text: true, blocks: true },
        );
        onPass?.(Math.round(performance.now() - pass2Started));
        this.sampleMemory('after-ocr-pass', analysisStartedAt, pageNumber, 2);
        if (timedOut) {
          await terminateOnAbort();
          throw new OcrEngineError('timeout');
        }
        const cand2: OcrCandidate = {
          text: result2.data.text,
          confidence: result2.data.confidence,
          pass: 'color-aware',
          lines: extractLinesInfo(result2.data.blocks),
        };
        candidates.push(cand2);

        const bestSoFar = selectBestCandidate(candidates);
        // Pass 3: PSM.SPARSE_TEXT only if prior candidates remain poor
        const remainPoor = bestSoFar.confidence < 60 || usableCharCount(bestSoFar.text) < 8;

        if (remainPoor) {
          await worker.setParameters({
            tessedit_pageseg_mode: Tesseract.PSM.SPARSE_TEXT,
          });
          if (timedOut) {
            await terminateOnAbort();
            throw new OcrEngineError('timeout');
          }
          const targetBuffer =
            bestSoFar.pass === 'color-aware' ? colorAwareBuffer : preprocessedBuffer;
          if (targetBuffer) {
            this.sampleMemory('before-ocr-pass', analysisStartedAt, pageNumber, 3);
            const pass3Started = performance.now();
            const result3 = await (worker as unknown as WorkerWithOutput).recognize(
              targetBuffer as unknown as Tesseract.ImageLike,
              {},
              { text: true, blocks: true },
            );
            preprocessedBuffer = null;
            onPass?.(Math.round(performance.now() - pass3Started));
            this.sampleMemory('after-ocr-pass', analysisStartedAt, pageNumber, 3);
            if (timedOut) {
              await terminateOnAbort();
              throw new OcrEngineError('timeout');
            }
            const cand3: OcrCandidate = {
              text: result3.data.text,
              confidence: result3.data.confidence,
              pass: 'sparse',
              lines: extractLinesInfo(result3.data.blocks),
            };
            candidates.push(cand3);
          }
        }
      }

      rawContents = null;
      preprocessedBuffer = null;

      const sufficient = profile === 'compiled-analysis'
        ? candidates.filter((candidate) => hasSufficientCompiledCandidate(candidate, ocrDimensions))
        : [];
      const winner = selectBestCandidate(sufficient.length > 0 ? sufficient : candidates);
      this.lastExecutedPassCount = candidates.length;
      // Retain only lightweight pass metadata; do not keep nested line/word bbox trees on the engine instance.
      this.lastExecutedCandidates = candidates.map(({ text, confidence, pass }) => ({
        text,
        confidence,
        pass,
      }));
      let winnerLines = winner.lines;
      const rescueImage = nameRescueSource;
      nameRescueSource = null;
      if (rescueImage !== null && winnerLines !== undefined && winnerLines.length > 0) {
        winnerLines = await rescueNameLine(
          worker,
          rescueImage,
          winnerLines,
          ocrDimensions,
          deadline,
          () => timedOut,
        );
        if (timedOut) {
          await terminateOnAbort();
          throw new OcrEngineError('timeout');
        }
      }
      return checkedText(winner.text, 'tesseract.js', winnerLines, ocrDimensions);
    })();

    let timer: NodeJS.Timeout | undefined;
    try {
      return await Promise.race([
        operation,
        new Promise<never>((_resolve, reject) => {
          timer = setTimeout(() => {
            timedOut = true;
            void terminateOnAbort();
            reject(new OcrEngineError('timeout'));
          }, Math.max(1, deadline - Date.now()));
        }),
      ]);
    } catch (error) {
      await terminateOnAbort();
      if (error instanceof OcrEngineError) throw error;
      throw new OcrEngineError('unavailable', { cause: error });
    } finally {
      rawContents = null;
      preprocessedBuffer = null;
      nameRescueSource = null;
      if (timer !== undefined) clearTimeout(timer);
      await terminateAfterPage();
    }
  }

  private async extractPdf(contents: Buffer, profile?: OcrInput['profile']): Promise<OcrExtraction> {
    const analysisStartedAt = performance.now();
    this.sampleMemory('analysis-start', analysisStartedAt);
    this.lastExecutedPassCount = 1;
    this.lastExecutedCandidates = [];
    const loadingTask = getDocument({
      data: new Uint8Array(contents),
      cMapUrl: pdfCharacterMapsUrl,
      cMapPacked: true,
      standardFontDataUrl: pdfStandardFontsUrl,
      useSystemFonts: false,
      disableAutoFetch: true,
      disableStream: true,
      verbosity: VerbosityLevel.ERRORS,
    });
    let timer: NodeJS.Timeout | undefined;
    let timedOut = false;
    const timeoutMs = profile === 'compiled-analysis' ? COMPILED_ANALYSIS_TIMEOUT_MS : this.timeoutMs;
    const deadline = Date.now() + timeoutMs;
    let activeRender: { cancel(): void } | undefined;
    let activePdf: { cleanup?: () => Promise<void> | void; destroy?: () => Promise<void> | void } | undefined;

    // One bounded Tesseract worker reused sequentially across fallback pages of
    // this PDF extraction, and guaranteed to terminate when the PDF finishes or aborts.
    let sharedWorker: Awaited<ReturnType<typeof Tesseract.createWorker>> | undefined;
    let workerPending: Promise<Awaited<ReturnType<typeof Tesseract.createWorker>>> | undefined;
    let workerClosed = false;
    const workerSession: OcrWorkerSession = {
      getWorker: async (isTimedOut) => {
        if (timedOut || isTimedOut() || workerClosed) {
          throw new OcrEngineError('timeout');
        }
        if (sharedWorker !== undefined) return sharedWorker;
        if (workerPending === undefined) {
          workerPending = Tesseract.createWorker('eng', Tesseract.OEM.LSTM_ONLY, {
            langPath: englishData.langPath,
            gzip: englishData.gzip,
            cacheMethod: 'none',
          });
        }
        const created = await workerPending;
        workerPending = undefined;
        if (timedOut || isTimedOut() || workerClosed) {
          workerClosed = true;
          sharedWorker = undefined;
          await created.terminate().catch(() => undefined);
          this.sampleMemory('after-worker-cleanup', analysisStartedAt);
          throw new OcrEngineError('timeout');
        }
        sharedWorker = created;
        return created;
      },
      terminate: async () => {
        workerClosed = true;
        const current = sharedWorker;
        const pending = workerPending;
        sharedWorker = undefined;
        workerPending = undefined;
        if (current !== undefined) {
          await current.terminate().catch(() => undefined);
          this.sampleMemory('after-worker-cleanup', analysisStartedAt);
        } else if (pending !== undefined) {
          await pending
            .then((w) => w.terminate())
            .catch(() => undefined);
          this.sampleMemory('after-worker-cleanup', analysisStartedAt);
        }
      },
    };

    // Race the entire extraction, not just PDF loading. A stuck text/render task
    // must not keep the request alive after its deadline.
    const operation = (async (): Promise<OcrExtraction> => {
      const pdf = await loadingTask.promise;
      activePdf = pdf as { cleanup?: () => Promise<void> | void; destroy?: () => Promise<void> | void };
      this.sampleMemory('after-pdf-load', analysisStartedAt);
      if (pdf.numPages > OCR_MAX_PDF_PAGES) {
        throw new OcrEngineError('pdf-too-many-pages');
      }

      const pages: string[] = [];
      const pageDetails: OcrPageText[] = [];
      let totalLength = 0;
      let fallbackPages = 0;
      for (let pageNumber = 1; pageNumber <= pdf.numPages; pageNumber += 1) {
        const pageStarted = performance.now();
        let rasterizationMs = 0;
        const ocrPassMs: number[] = [];
        let source: 'digital' | 'ocr' = 'digital';
        if (timedOut || Date.now() >= deadline) throw new OcrEngineError('timeout');
        const page = await pdf.getPage(pageNumber);
        let pageText = '';
        let pageCleaned = false;
        let result: OcrPageText;
        try {
          if (timedOut || Date.now() >= deadline) throw new OcrEngineError('timeout');
          const content = await page.getTextContent();
          if (timedOut || Date.now() >= deadline) throw new OcrEngineError('timeout');
          const pieces: string[] = [];
          for (const item of content.items) {
            if (!('str' in item) || typeof item.str !== 'string') continue;
            pieces.push(item.str);
            pieces.push(item.hasEOL ? '\n' : ' ');
          }
          // Private-use code points are glyphs the PDF never mapped to real
          // characters (often hyphens or colons in exported designs); showing
          // them as boxes is worse than leaving them out.
          pageText = normalizeText(
            collapseLetterSpacing(pieces.join(' ').replace(/[\uE000-\uF8FF]/g, '')),
          );
          if (hasUsableDigitalText(pageText)) {
            result = { pageNumber, text: pageText, source: 'digital', status: 'ready' };
          } else {
            source = 'ocr';
            fallbackPages++;
            if (fallbackPages > OCR_MAX_PDF_FALLBACK_PAGES) {
              throw new OcrEngineError('pdf-too-many-ocr-pages');
            }
            this.sampleMemory('before-fallback-page', analysisStartedAt, pageNumber);
            // PDF.js' existing Node canvas factory uses its installed native canvas.
            // Render one bounded page at a time, never the entire PDF into images.
            const natural = page.getViewport({ scale: 1 });
            const maxDimension = profile === 'compiled-analysis' ? COMPILED_MAX_RASTER_DIMENSION : OCR_MAX_WORKING_DIMENSION;
            const scale = Math.min(2, maxDimension / Math.max(natural.width, natural.height));
            const viewport = page.getViewport({ scale });
            if (!Number.isFinite(viewport.width) || !Number.isFinite(viewport.height) || viewport.width <= 0 || viewport.height <= 0) {
              throw new OcrEngineError('invalid-pdf');
            }
            const factory = pdf.canvasFactory as {
              create(width: number, height: number): { canvas: HTMLCanvasElement & { toBuffer(type: string): Buffer }; context: CanvasRenderingContext2D };
              destroy(target: { canvas: HTMLCanvasElement; context: CanvasRenderingContext2D }): void;
            };
            let png: Buffer | null = null;
            const target = factory.create(Math.ceil(viewport.width), Math.ceil(viewport.height));
            try {
              const rasterStarted = performance.now();
              const render = page.render({ canvas: target.canvas, canvasContext: target.context, viewport });
              activeRender = render;
              await render.promise;
              activeRender = undefined;
              png = target.canvas.toBuffer('image/png');
              rasterizationMs = Math.round(performance.now() - rasterStarted);
            } finally {
              // Destroy the native canvas surface and PDF.js page/document decoded image
              // caches immediately after extracting the PNG so they do not coexist with
              // sharp and Tesseract buffers during OCR.
              factory.destroy(target);
              page.cleanup();
              pageCleaned = true;
              await Promise.resolve(activePdf?.cleanup?.()).catch(() => undefined);
            }
            this.sampleMemory('after-rasterization', analysisStartedAt, pageNumber);
            const stats = await sharp(png).stats();
            // Only near-uniform white pages are blank; sparse/faint ink still needs OCR.
            const isBlank = stats.channels.slice(0, 3).every((channel) => channel.min >= 254);
            if (isBlank) {
              png = null;
              result = { pageNumber, text: pageText, source: 'blank', status: 'ready' };
            } else {
              const remaining = deadline - Date.now();
              if (remaining <= 0) {
                png = null;
                throw new OcrEngineError('timeout');
              }
              const pageBuffer = png;
              png = null;
              const extracted = await this.extractImage(
                pageBuffer,
                remaining,
                (ms) => ocrPassMs.push(ms),
                profile,
                pageNumber,
                analysisStartedAt,
                workerSession,
              );
              result = extracted.rawText.trim().length > 0
                ? { pageNumber, text: extracted.rawText, source: 'ocr', status: 'ready' }
                : { pageNumber, text: pageText, source: 'failed', status: 'unresolved' };
            }
          }
        } catch (error) {
          if (timedOut || Date.now() >= deadline) throw new OcrEngineError('timeout');
          if (error instanceof OcrEngineError && ['timeout', 'pdf-too-many-ocr-pages', 'text-too-large'].includes(error.reason)) throw error;
          result = { pageNumber, text: pageText, source: 'failed', status: 'unresolved' };
        } finally {
          if (!pageCleaned) {
            page.cleanup();
          }
          if (source === 'ocr') {
            await Promise.resolve(activePdf?.cleanup?.()).catch(() => undefined);
          }
          this.sampleMemory('after-page-cleanup', analysisStartedAt, pageNumber);
          this.onTiming?.({ pageNumber, source, rasterizationMs, ocrPassMs, pageMs: Math.round(performance.now() - pageStarted) });
        }
        if (timedOut || Date.now() >= deadline) throw new OcrEngineError('timeout');
        pageDetails.push(result);
        if (result.text.length > 0) pages.push(result.text);
        totalLength += result.text.length;
        if (totalLength > OCR_MAX_TEXT_LENGTH) {
          throw new OcrEngineError('text-too-large');
        }
      }
      const rawText = normalizeText(pages.join('\n\n'));
      if (rawText.length > OCR_MAX_TEXT_LENGTH) throw new OcrEngineError('text-too-large');
      return { rawText, engine: 'pdfjs', pages: pageDetails, totalPages: pdf.numPages };
    })();
    try {
      return await Promise.race([
        operation,
        new Promise<never>((_resolve, reject) => {
          timer = setTimeout(() => {
            timedOut = true;
            activeRender?.cancel();
            void workerSession.terminate();
            void loadingTask.destroy().catch(() => undefined);
            reject(new OcrEngineError('timeout'));
          }, timeoutMs);
        }),
      ]);
    } catch (error) {
      if (error instanceof OcrEngineError) throw error;
      if (timedOut) throw new OcrEngineError('timeout', { cause: error });
      if (isPasswordError(error)) {
        throw new OcrEngineError('protected-pdf', { cause: error });
      }
      throw new OcrEngineError('invalid-pdf', { cause: error });
    } finally {
      if (timer !== undefined) clearTimeout(timer);
      await workerSession.terminate();
      await Promise.resolve(activePdf?.cleanup?.()).catch(() => undefined);
      await Promise.resolve(activePdf?.destroy?.()).catch(() => undefined);
      await loadingTask.destroy().catch(() => undefined);
      this.sampleMemory('after-pdf-cleanup', analysisStartedAt);
      this.sampleMemory('analysis-end', analysisStartedAt);
    }
  }
}

async function workingDimensions(image: Buffer, fallback: ImageDimensions): Promise<ImageDimensions> {
  const metadata = await sharp(image).metadata().catch(() => null);
  if (metadata?.width && metadata.height) return { width: metadata.width, height: metadata.height };
  return fallback;
}

/** Skip the name re-read when less than this much of the OCR budget is left. */
export const NAME_RESCUE_MIN_REMAINING_MS = 6_000;

interface LineRecognizer {
  setParameters(params: Record<string, string>): Promise<unknown>;
  recognize(image: Tesseract.ImageLike): Promise<{ data: { text: string; confidence: number } }>;
}

/**
 * Re-reads the recipient-name line (under "presented to") on its own. Script
 * and cursive names are misread on a full page ("Deacon Goddired") but are
 * usually read correctly when the line is cropped and read as a single line
 * at a few text sizes; the reading most of those attempts agree on wins.
 * Plain image scaling and filtering only; no extra models.
 */
async function rescueNameLine(
  worker: LineRecognizer,
  image: Buffer,
  lines: readonly OcrLineInfo[],
  size: ImageDimensions,
  deadline: number,
  isTimedOut: () => boolean,
): Promise<OcrLineInfo[]> {
  const region = findNameLineRegion(lines, size.width, size.height);
  if (region === null || deadline - Date.now() < NAME_RESCUE_MIN_REMAINING_MS) return [...lines];
  const { bbox } = region;
  const pad = Math.round((bbox.y1 - bbox.y0) * 0.25);
  const left = Math.max(0, bbox.x0 - pad);
  const top = Math.max(0, bbox.y0 - pad);
  const crop = {
    left,
    top,
    width: Math.min(size.width, bbox.x1 + pad) - left,
    height: Math.min(size.height, bbox.y1 + pad) - top,
  };
  if (crop.width < 8 || crop.height < 8) return [...lines];

  const readings: LineReading[] = [];
  await worker.setParameters({ tessedit_pageseg_mode: String(Tesseract.PSM.SINGLE_LINE) });
  try {
    attempts: for (const height of NAME_RESCUE_HEIGHTS) {
      for (const filter of NAME_RESCUE_FILTERS) {
        if (isTimedOut() || deadline - Date.now() < 2_000) break attempts;
        let pipeline = sharp(image).extract(crop).resize({ height, kernel: 'lanczos3' });
        if (filter === 'blur') pipeline = pipeline.blur(1);
        else if (filter === 'median') pipeline = pipeline.median(3);
        const variant = await pipeline.png().toBuffer();
        const result = await worker.recognize(variant as unknown as Tesseract.ImageLike);
        readings.push({ text: result.data.text, confidence: result.data.confidence });
        if ((chooseConsensusReading(readings)?.votes ?? 0) >= 3) break attempts;
      }
    }
  } finally {
    if (!isTimedOut()) {
      await worker.setParameters({ tessedit_pageseg_mode: String(Tesseract.PSM.AUTO) }).catch(() => undefined);
    }
  }
  const consensus = chooseConsensusReading(readings);
  if (consensus === null) return [...lines];
  return applyNameReading(lines, region, consensus) as OcrLineInfo[];
}

function hasSufficientCompiledCandidate(candidate: OcrCandidate, dimensions: ImageDimensions): boolean {
  // Keep the digital sufficiency threshold (40 letters/digits, six words).
  // 60% confidence is also the existing engine's boundary for a poor candidate.
  return candidate.confidence >= 60 && hasUsableDigitalText(
    checkedText(candidate.text, 'tesseract.js', candidate.lines, dimensions).rawText,
  );
}

export function hasUsableDigitalText(text: string): boolean {
  const characters = text.match(/[\p{L}\p{N}]/gu)?.length ?? 0;
  const words = text.match(/[\p{L}\p{N}]{2,}/gu)?.length ?? 0;
  return characters >= 40 && words >= 6;
}

function checkedText(
  rawText: string,
  engine: OcrExtraction['engine'],
  linesInfo?: readonly OcrLineInfo[],
  dimensions?: ImageDimensions,
): OcrExtraction {
  const cleaned = cleanOcrText(rawText, linesInfo, dimensions);
  const normalized = normalizeText(cleaned);
  if (normalized.length > OCR_MAX_TEXT_LENGTH) {
    throw new OcrEngineError('text-too-large');
  }
  return { rawText: normalized, engine };
}

export function normalizePdfLigatures(value: string): string {
  return value
    // Repair common words where a leading ligature was separated by pdfjs text runs (e.g., "fi delity", "fi eld")
    .replace(
      /(?<![\p{L}])([Ff](?:fi|fl|f|i|l))[\t ]+(delit(?:y|ies)|elds?|les?|lenames?|rst|nal(?:ly|ize|ized)?|nanc(?:e|es|ial)|nd(?:ings?|s)?|gur(?:e|es|ed|ing)|lters?|nish(?:ed|ing)?)\b/gu,
      '$1$2',
    )
    // Repair words where an internal ligature was split on both sides (e.g., "Certi fi cates", "Re fl ection", "con fi guring")
    .replace(
      /\b(?!(?:in|on|at|to|of|or|as|be|by|do|go|he|if|is|it|me|my|no|so|up|us|we|an|the|and|for|not|but|are|was|has|had|can|all|one|out|who|his|her|its|our|two|new|now|old|see|way|may|day|get|use|wi|sci|hi|lo)\b)([\p{L}]{2,})[\t ]+(ffi|ffl|ff|fi|fl)[\t ]+([\p{Ll}]{2,})\b/gu,
      '$1$2$3',
    )
    // Repair 'o'/'e' prefixes split on both sides before a ligature + suffix (e.g., "o ffi cial", "e ff ective")
    .replace(
      /\b([OoEe])[\t ]+(ffi|ffl|ff|fi|fl)[\t ]+(ective(?:ly)?|orts?|ects?|icial(?:ly)?|ices?|icers?|er(?:ed|ing|s)?)\b/gu,
      '$1$2$3',
    );
}

function normalizeText(value: string): string {
  return normalizePdfLigatures(value)
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .split('\n')
    .map((line) => line.replace(/[\t ]+/g, ' ').trim())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function isPasswordError(error: unknown): boolean {
  if (typeof error !== 'object' || error === null || !('code' in error)) return false;
  const code = (error as { readonly code?: unknown }).code;
  return code === PasswordResponses.NEED_PASSWORD || code === PasswordResponses.INCORRECT_PASSWORD;
}

function imageDimensions(contents: Buffer): ImageDimensions | null {
  if (
    contents.length >= 24 &&
    contents.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))
  ) {
    return validDimensions(contents.readUInt32BE(16), contents.readUInt32BE(20));
  }
  if (contents.length < 4 || contents[0] !== 0xff || contents[1] !== 0xd8) return null;

  let offset = 2;
  while (offset + 3 < contents.length) {
    if (contents[offset] !== 0xff) {
      offset += 1;
      continue;
    }
    const marker = contents[offset + 1];
    if (marker === undefined) return null;
    offset += 2;
    if (marker === 0xd8 || marker === 0xd9 || (marker >= 0xd0 && marker <= 0xd7)) {
      continue;
    }
    if (offset + 1 >= contents.length) return null;
    const segmentLength = contents.readUInt16BE(offset);
    if (segmentLength < 2 || offset + segmentLength > contents.length) return null;
    if (isStartOfFrame(marker)) {
      if (segmentLength < 7) return null;
      return validDimensions(contents.readUInt16BE(offset + 5), contents.readUInt16BE(offset + 3));
    }
    offset += segmentLength;
  }
  return null;
}

function isStartOfFrame(marker: number): boolean {
  return (
    (marker >= 0xc0 && marker <= 0xc3) ||
    (marker >= 0xc5 && marker <= 0xc7) ||
    (marker >= 0xc9 && marker <= 0xcb) ||
    (marker >= 0xcd && marker <= 0xcf)
  );
}

function validDimensions(width: number, height: number): ImageDimensions | null {
  if (width <= 0 || height <= 0 || width > 65_535 || height > 65_535) return null;
  return { width, height };
}
