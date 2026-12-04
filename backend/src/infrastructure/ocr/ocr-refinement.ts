/**
 * Classical (rule-based) clean-up of Tesseract output. No models are trained
 * or added here: these helpers only use word confidences, bounding boxes and
 * plain string rules to drop artifacts and re-read the recipient-name line.
 */

export interface RefinementBBox {
  readonly x0: number;
  readonly y0: number;
  readonly x1: number;
  readonly y1: number;
}

export interface RefinementWord {
  readonly text: string;
  readonly confidence: number;
  readonly bbox?: RefinementBBox | undefined;
}

export interface RefinementLine {
  readonly text: string;
  readonly confidence: number;
  readonly bbox?: RefinementBBox | undefined;
  readonly words?: readonly RefinementWord[] | undefined;
  /** Set when the text came from a dedicated re-read of the name line. */
  readonly rescued?: boolean | undefined;
}

const HAS_LETTER_OR_DIGIT = /[\p{L}\p{N}]/u;

/**
 * Words Tesseract invents from logos, signatures, seals and ruling lines:
 * symbol-only tokens ("=“", "~~", "—"), and very short tokens it was unsure of
 * ("EN", "nd", a stray "a" or "©" in front of a company name).
 */
export function isJunkWord(word: RefinementWord, index: number, words: readonly RefinementWord[]): boolean {
  const text = word.text.trim();
  if (text.length === 0) return true;
  const confidence = word.confidence;
  if (!HAS_LETTER_OR_DIGIT.test(text)) return confidence < 85;
  const isNumber = /^\p{N}+[.,)]?$/u.test(text);
  if (!isNumber && text.length <= 2 && confidence < 60) return true;
  if (text.length <= 4 && confidence < 35) return true;
  // A logo mark read as a letter in front of the organisation name,
  // e.g. "a Nebula Corporation", "© lumen", "QO lumen".
  if (index === 0 && text.length <= 2 && confidence < 75 && words.length > 1) {
    const next = words[1]!;
    const nextText = next.text.trim();
    if (next.confidence >= 80 && nextText.length >= 3 && HAS_LETTER_OR_DIGIT.test(nextText)) {
      return true;
    }
  }
  return false;
}

/**
 * Removes junk words from a line while keeping its original spacing, so wide
 * gaps between signatory columns still split into separate lines later.
 * Lines without word data are returned unchanged.
 */
export function stripJunkWords<T extends RefinementLine>(line: T): T {
  const words = line.words;
  if (!words || words.length === 0 || line.rescued) return line;
  const trimmed = line.text.trim();
  if (trimmed.length === 0) return line;
  // split with a capture group alternates token, separator, token, ...
  const parts = trimmed.split(/(\s+)/);
  const tokens: string[] = [];
  const separators: string[] = [];
  for (let i = 0; i < parts.length; i += 2) {
    tokens.push(parts[i]!);
    separators.push(parts[i + 1] ?? '');
  }
  if (tokens.length !== words.length) return line;

  const keep = words.map((word, index) => !isJunkWord(word, index, words));
  if (keep.every(Boolean)) return line;

  let text = '';
  let pendingSeparator = '';
  for (let i = 0; i < tokens.length; i += 1) {
    if (keep[i]) {
      if (text.length > 0) text += pendingSeparator;
      text += tokens[i];
      pendingSeparator = separators[i] ?? '';
    } else if ((separators[i] ?? '').length > pendingSeparator.length) {
      // Keep the widest gap so a dropped token between columns still leaves
      // the columns apart.
      pendingSeparator = separators[i] ?? '';
    }
  }
  const keptWords = words.filter((_, index) => keep[index]);
  return { ...line, text, words: keptWords };
}

const NAME_ANCHOR =
  /\b(?:presented|awarded|given|granted|conferred|bestowed|issued)\s+(?:to|upon|on)\b|\bcertif(?:y|ies)\s+that\b|\bthis\s+is\s+to\s+certify\b/i;

export interface NameLineRegion {
  /** Index of the line holding the anchor phrase ("presented to"). */
  readonly anchorIndex: number;
  /** Index of the existing name line to replace, or null when Tesseract skipped it. */
  readonly replaceIndex: number | null;
  readonly bbox: RefinementBBox;
}

/**
 * Finds the line under "This certificate is presented to" (and similar
 * phrases). Script/cursive names there are the hardest text on a certificate
 * and the one students care about most. Returns null when the name line was
 * already read confidently or the layout gives no usable geometry.
 */
export function findNameLineRegion(
  lines: readonly RefinementLine[],
  imageWidth: number,
  imageHeight: number,
): NameLineRegion | null {
  const anchorIndex = lines.findIndex((line) => NAME_ANCHOR.test(line.text.trim()));
  if (anchorIndex < 0) return null;
  const anchor = lines[anchorIndex]!;
  if (!anchor.bbox) return null;
  const anchorHeight = Math.max(1, anchor.bbox.y1 - anchor.bbox.y0);
  const next = lines[anchorIndex + 1];

  const clamp = (box: RefinementBBox): RefinementBBox | null => {
    const x0 = Math.max(0, Math.floor(box.x0));
    const y0 = Math.max(0, Math.floor(box.y0));
    const x1 = Math.min(imageWidth, Math.ceil(box.x1));
    const y1 = Math.min(imageHeight, Math.ceil(box.y1));
    if (x1 - x0 < 8 || y1 - y0 < 8) return null;
    return { x0, y0, x1, y1 };
  };

  if (next?.bbox) {
    const gap = next.bbox.y0 - anchor.bbox.y1;
    const nextHeight = next.bbox.y1 - next.bbox.y0;
    if (gap > anchorHeight * 1.5) {
      // Tesseract found nothing in the space where the name is written.
      const x0 = Math.min(anchor.bbox.x0, next.bbox.x0);
      const x1 = Math.max(anchor.bbox.x1, next.bbox.x1);
      const box = clamp({ x0, y0: anchor.bbox.y1 + anchorHeight * 0.15, x1, y1: next.bbox.y0 - anchorHeight * 0.15 });
      return box ? { anchorIndex, replaceIndex: null, bbox: box } : null;
    }
    const looksLikeScript = nextHeight >= anchorHeight * 1.4;
    if (looksLikeScript || next.confidence < 75) {
      const box = clamp(next.bbox);
      return box ? { anchorIndex, replaceIndex: anchorIndex + 1, bbox: box } : null;
    }
    return null;
  }
  return null;
}

export interface LineReading {
  readonly text: string;
  readonly confidence: number;
}

/** Tidies one candidate reading of a name line; returns '' when it is not plausible text. */
export function normalizeNameReading(text: string): string {
  const cleaned = text
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/^[^\p{L}]+/u, '')
    .replace(/[^\p{L}.]+$/u, '')
    .replace(/\.$/, '')
    .trim();
  const letters = cleaned.match(/\p{L}/gu)?.length ?? 0;
  if (letters < 3) return '';
  // Names hold letters, spaces and a few joiners (Ma. Dela Cruz, O'Neil,
  // Santos-Reyes); digits or brackets mean Tesseract misread the script.
  if (!/^[\p{L}\p{M}][\p{L}\p{M}\s.'’-]*$/u.test(cleaned)) return '';
  return cleaned;
}

/**
 * Picks the reading that several differently-scaled re-reads agree on.
 * Each reading votes with its confidence; a single high-confidence outlier
 * cannot beat two agreeing readings. Returns null without agreement.
 */
export interface ConsensusReading extends LineReading {
  /** How many re-reads produced this exact text. */
  readonly votes: number;
}

export function chooseConsensusReading(readings: readonly LineReading[]): ConsensusReading | null {
  const tally = new Map<string, { count: number; total: number; text: string }>();
  for (const reading of readings) {
    const text = normalizeNameReading(reading.text);
    if (text.length === 0) continue;
    const key = text.toLowerCase();
    const entry = tally.get(key) ?? { count: 0, total: 0, text };
    entry.count += 1;
    entry.total += Math.max(0, reading.confidence);
    tally.set(key, entry);
  }
  let best: { count: number; total: number; text: string } | null = null;
  for (const entry of tally.values()) {
    if (best === null || entry.total > best.total) best = entry;
  }
  if (best === null || best.count < 2) return null;
  const average = best.total / best.count;
  if (average < 40) return null;
  return { text: best.text, confidence: average, votes: best.count };
}

/** Line heights (in px) the name-line crop is resized to for re-reading. */
export const NAME_RESCUE_HEIGHTS = [40, 60, 90] as const;
export const NAME_RESCUE_FILTERS = ['none', 'blur', 'median'] as const;

/**
 * Applies a rescued name reading to the line list: replaces the weak line, or
 * inserts the name after the anchor when Tesseract skipped it entirely.
 */
export function applyNameReading<T extends RefinementLine>(
  lines: readonly T[],
  region: NameLineRegion,
  reading: LineReading,
): RefinementLine[] {
  const rescued: RefinementLine = {
    text: reading.text,
    confidence: Math.round(reading.confidence),
    bbox: region.bbox,
    rescued: true,
  };
  const result: RefinementLine[] = [...lines];
  if (region.replaceIndex === null) {
    result.splice(region.anchorIndex + 1, 0, rescued);
  } else {
    result[region.replaceIndex] = rescued;
  }
  return result;
}

/**
 * Joins letter-spaced headings that PDF text layers report one glyph at a
 * time ("B R I G H T P A T H" -> "BRIGHTPATH"). Needs four or more single
 * letters in a row, so initials like "J. R. Cruz" are left alone.
 */
export function collapseLetterSpacing(text: string): string {
  return text
    .split('\n')
    .map((line) =>
      line.replace(/(?<![\p{L}\p{N}])\p{L}(?: \p{L}){3,}(?![\p{L}\p{N}])/gu, (run) => run.replaceAll(' ', '')),
    )
    .join('\n');
}
