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
