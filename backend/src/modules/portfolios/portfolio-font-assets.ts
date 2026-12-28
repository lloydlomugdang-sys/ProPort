import { readFile } from 'node:fs/promises';
import type { FontFamily } from './portfolio-template.js';

/** OFL-licensed fonts. Arimo and Tinos are metric-compatible with Arial and
 * Times New Roman, so prescribed formats naming those fonts lay out the same. */
export const PORTFOLIO_FONT_NAMES: Readonly<Record<FontFamily, string>> = {
  'noto-sans': 'Noto Sans', arimo: 'Arimo', tinos: 'Tinos',
};
const files: Readonly<Record<FontFamily, { readonly file: string; readonly dirs: readonly string[] }>> = {
  // Noto Sans also ships with the Flutter app, so it lives at the repository root.
  'noto-sans': { file: 'NotoSans', dirs: ['../../../../assets/fonts/', '../../../../../assets/fonts/'] },
  arimo: { file: 'Arimo', dirs: ['../../../assets/fonts/', '../../../../assets/fonts/'] },
  tinos: { file: 'Tinos', dirs: ['../../../assets/fonts/', '../../../../assets/fonts/'] },
};

/** Display faces (OFL) for the chapter pages and the school name. They are
 * part of the layout, not one of the student's body-font choices. */
export const DISPLAY_FONT_NAMES = {
  'poppins-regular': 'Poppins', 'poppins-bold': 'Poppins', 'pinyon-script': 'Pinyon Script',
} as const;
export type DisplayFont = keyof typeof DISPLAY_FONT_NAMES;
const displayFiles: Readonly<Record<DisplayFont, string>> = {
  'poppins-regular': 'Poppins-Regular.ttf', 'poppins-bold': 'Poppins-Bold.ttf', 'pinyon-script': 'PinyonScript-Regular.ttf',
};
export const displayFontBytes = (font: DisplayFont): Promise<Buffer> => backendAsset(`fonts/${displayFiles[font]}`);
/** Full Letter page: soft gradient with a white card. Original artwork. */
export const chapterCoverJpeg = (): Promise<Buffer> => backendAsset('images/chapter-cover.jpg');

const backendAssets = new Map<string, Promise<Buffer>>();
function backendAsset(path: string): Promise<Buffer> {
  let pending = backendAssets.get(path);
  if (!pending) {
    pending = readFile(new URL(`../../../assets/${path}`, import.meta.url))
      .catch(() => readFile(new URL(`../../../../assets/${path}`, import.meta.url)));
    backendAssets.set(path, pending);
    void pending.catch(() => backendAssets.delete(path));
  }
  return pending;
}

// Only immutable licensed assets are cached; no owner/evidence data crosses requests.
const fonts = new Map<string, Promise<Buffer>>();
export function portfolioFontBytes(bold: boolean, family: FontFamily = 'noto-sans'): Promise<Buffer> {
  const cacheKey = `${family}:${bold}`;
  let pending = fonts.get(cacheKey);
  if (!pending) {
    const { file, dirs } = files[family];
    const name = `${file}-${bold ? 'Bold' : 'Regular'}.ttf`;
    pending = readFile(new URL(`${dirs[0]}${name}`, import.meta.url))
      .catch(() => readFile(new URL(`${dirs[1]}${name}`, import.meta.url)));
    fonts.set(cacheKey, pending);
    void pending.catch(() => fonts.delete(cacheKey));
  }
  return pending;
}
