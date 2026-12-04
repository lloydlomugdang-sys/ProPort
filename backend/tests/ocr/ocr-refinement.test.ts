import { describe, expect, it } from 'vitest';
import { cleanOcrText, isDecorativeNoise, type OcrLineInfo } from '../../src/infrastructure/ocr/local-ocr-engine.js';
import {
  applyNameReading,
  chooseConsensusReading,
  collapseLetterSpacing,
  findNameLineRegion,
  normalizeNameReading,
  stripJunkWords,
} from '../../src/infrastructure/ocr/ocr-refinement.js';

const word = (text: string, confidence: number) => ({ text, confidence });

describe('OCR refinement', () => {
  describe('stripJunkWords', () => {
    it('drops a logo mark read as a letter in front of the organisation name', () => {
      const line = {
        text: 'a Nebula Corporation',
        confidence: 70,
        words: [word('a', 48), word('Nebula', 90), word('Corporation', 93)],
      };
      expect(stripJunkWords(line).text).toBe('Nebula Corporation');
    });

    it('drops "©" and "QO" logo marks', () => {
      expect(
        stripJunkWords({ text: '© lumen', confidence: 70, words: [word('©', 60), word('lumen', 93)] }).text,
      ).toBe('lumen');
      expect(
        stripJunkWords({ text: 'QO lumen', confidence: 71, words: [word('QO', 50), word('lumen', 93)] }).text,
      ).toBe('lumen');
    });

    it('drops short unsure tokens beside signatories but keeps the column gap', () => {
      const line = {
        text: 'Jamie Chung        EN        Andrew Dalton',
        confidence: 72,
        words: [word('Jamie', 95), word('Chung', 94), word('EN', 41), word('Andrew', 96), word('Dalton', 95)],
      };
      const stripped = stripJunkWords(line);
      expect(stripped.text).toBe('Jamie Chung        Andrew Dalton');
      expect(stripped.words?.map((w) => w.text)).toEqual(['Jamie', 'Chung', 'Andrew', 'Dalton']);
    });

    it('drops symbol-only tokens from signature strokes', () => {
      const line = { text: '=“', confidence: 30, words: [word('=“', 30)] };
      expect(stripJunkWords(line).text).toBe('');
    });

    it('keeps confident short words, numbers and lines without word data', () => {
      const good = {
        text: 'Level 1 of 2',
        confidence: 90,
        words: [word('Level', 95), word('1', 55), word('of', 92), word('2', 50)],
      };
      expect(stripJunkWords(good)).toBe(good);
      const noWords = { text: 'x EN', confidence: 20 };
      expect(stripJunkWords(noWords)).toBe(noWords);
    });

    it('leaves the line alone when words and text do not line up', () => {
      const line = { text: 'Kit Seven', confidence: 60, words: [word('Kit', 40)] };
      expect(stripJunkWords(line)).toBe(line);
    });
  });

  describe('cleanOcrText with word data', () => {
    it('removes the junk lines seen on a scanned certificate', () => {
      const lines: OcrLineInfo[] = [
        { text: 'causaly', confidence: 88, words: [word('causaly', 88)] },
        { text: 'CERTIFICATE OF COMPLETION', confidence: 95, words: [word('CERTIFICATE', 95), word('OF', 95), word('COMPLETION', 95)] },
        { text: 'Jamie Chung', confidence: 93, words: [word('Jamie', 93), word('Chung', 93)] },
        { text: 'EN', confidence: 55, words: [word('EN', 55)] },
        { text: 'Director of Commercial Enablement      nd', confidence: 80, words: [word('Director', 95), word('of', 94), word('Commercial', 93), word('Enablement', 92), word('nd', 40)] },
        { text: '=“', confidence: 20, words: [word('=“', 20)] },
        { text: 'Andrew Dalton', confidence: 94, words: [word('Andrew', 94), word('Dalton', 94)] },
      ];
      const cleaned = cleanOcrText(lines.map((l) => l.text).join('\n'), lines);
      expect(cleaned.split('\n')).toEqual([
        'causaly',
        'CERTIFICATE OF COMPLETION',
        'Jamie Chung',
        'Director of Commercial Enablement',
        'Andrew Dalton',
      ]);
    });

    it('never drops a rescued name line', () => {
      const rescued: OcrLineInfo = { text: 'Xq Zzv', confidence: 41, rescued: true };
      expect(isDecorativeNoise(rescued, 41)).toBe(false);
    });
  });

  describe('findNameLineRegion', () => {
    const anchor = { text: 'This certificate is presented to', confidence: 95, bbox: { x0: 700, y0: 480, x1: 1160, y1: 510 } };

    it('targets a tall (script) name line under "presented to"', () => {
      const lines = [
        anchor,
        { text: 'Deacon Goddired', confidence: 80, bbox: { x0: 620, y0: 520, x1: 1300, y1: 600 } },
        { text: 'This award is designed', confidence: 95, bbox: { x0: 440, y0: 690, x1: 1450, y1: 720 } },
      ];
      expect(findNameLineRegion(lines, 2000, 1400)).toEqual({
        anchorIndex: 0,
        replaceIndex: 1,
        bbox: { x0: 620, y0: 520, x1: 1300, y1: 600 },
      });
    });

    it('targets a low-confidence name line of normal height', () => {
      const lines = [
        anchor,
        { text: 'Stella Sorward', confidence: 59, bbox: { x0: 700, y0: 520, x1: 1000, y1: 550 } },
      ];
      expect(findNameLineRegion(lines, 2000, 1400)?.replaceIndex).toBe(1);
    });

    it('targets the empty band when Tesseract skipped the name entirely', () => {
      const lines = [
        { text: 'is hereby awarded to', confidence: 96, bbox: { x0: 860, y0: 436, x1: 1140, y1: 468 } },
        { text: 'for his active participation', confidence: 96, bbox: { x0: 324, y0: 648, x1: 1677, y1: 677 } },
      ];
      const region = findNameLineRegion(lines, 2000, 1400);
      expect(region?.replaceIndex).toBeNull();
      expect(region?.bbox.y0).toBeGreaterThan(468);
      expect(region?.bbox.y1).toBeLessThan(648);
      expect(region?.bbox.x0).toBe(324);
      expect(region?.bbox.x1).toBe(1677);
    });

    it('leaves a confidently read name alone', () => {
      const lines = [
        anchor,
        { text: 'Juan Dela Cruz', confidence: 92, bbox: { x0: 700, y0: 520, x1: 1000, y1: 552 } },
      ];
      expect(findNameLineRegion(lines, 2000, 1400)).toBeNull();
    });

    it('needs an anchor phrase and line geometry', () => {
      expect(findNameLineRegion([{ text: 'Certificate', confidence: 90 }], 100, 100)).toBeNull();
      expect(findNameLineRegion([{ text: 'presented to', confidence: 90 }, { text: 'X', confidence: 20 }], 100, 100)).toBeNull();
    });
  });

  describe('chooseConsensusReading', () => {
    it('picks the reading several re-reads agree on over one confident outlier', () => {
      const result = chooseConsensusReading([
        { text: 'Deacon Godderd', confidence: 70 },
        { text: 'Deacon Goddard', confidence: 60 },
        { text: 'Deacon Goddard.', confidence: 56 },
        { text: 'Deacon Goddard', confidence: 65 },
      ]);
      expect(result).toEqual({ text: 'Deacon Goddard', confidence: 60.333333333333336, votes: 3 });
    });

    it('returns null without agreement or when agreement is only on noise', () => {
      expect(chooseConsensusReading([{ text: 'Stella Forward', confidence: 90 }])).toBeNull();
      expect(
        chooseConsensusReading([
          { text: '~ ~', confidence: 80 },
          { text: '~ ~', confidence: 80 },
        ]),
      ).toBeNull();
      expect(
        chooseConsensusReading([
          { text: 'Oil w', confidence: 10 },
          { text: 'Oil w', confidence: 12 },
        ]),
      ).toBeNull();
    });

    it('normalizes stray edge marks', () => {
      expect(normalizeNameReading('| Juan Miguel Dela Cruz.')).toBe('Juan Miguel Dela Cruz');
      expect(normalizeNameReading('{ 1 id hea Ol)illanueva')).toBe('');
    });
  });

  it('inserts or replaces the rescued name line', () => {
    const lines = [{ text: 'presented to', confidence: 95 }, { text: 'Body', confidence: 95 }];
    const bbox = { x0: 0, y0: 0, x1: 10, y1: 10 };
    const inserted = applyNameReading(lines, { anchorIndex: 0, replaceIndex: null, bbox }, { text: 'Ana Reyes', confidence: 61 });
    expect(inserted.map((l) => l.text)).toEqual(['presented to', 'Ana Reyes', 'Body']);
    expect(inserted[1]?.rescued).toBe(true);
    const replaced = applyNameReading(lines, { anchorIndex: 0, replaceIndex: 1, bbox }, { text: 'Ana Reyes', confidence: 61 });
    expect(replaced.map((l) => l.text)).toEqual(['presented to', 'Ana Reyes']);
  });

  it('joins letter-spaced PDF headings but keeps initials and words', () => {
    expect(collapseLetterSpacing('B R I G H T P A T H   T R A I N I N G')).toBe('BRIGHTPATH   TRAINING');
    expect(collapseLetterSpacing('J R Cruz and A B C')).toBe('J R Cruz and A B C');
    expect(collapseLetterSpacing('Certificate of Recognition')).toBe('Certificate of Recognition');
  });
});
