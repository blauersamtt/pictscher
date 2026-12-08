import type { MediumArt } from '../db/db.js';

const BILD: Record<string, string> = {
  jpg: 'image/jpeg', jpeg: 'image/jpeg', jpe: 'image/jpeg', png: 'image/png', gif: 'image/gif',
  webp: 'image/webp', avif: 'image/avif', heic: 'image/heic', heif: 'image/heif', hif: 'image/heif',
  tif: 'image/tiff', tiff: 'image/tiff', bmp: 'image/bmp', jxl: 'image/jxl',
};
const RAW: Record<string, string> = {
  dng: 'image/x-adobe-dng', cr2: 'image/x-canon-cr2', cr3: 'image/x-canon-cr3', crw: 'image/x-canon-crw',
  nef: 'image/x-nikon-nef', nrw: 'image/x-nikon-nrw', arw: 'image/x-sony-arw', srf: 'image/x-sony-srf', sr2: 'image/x-sony-sr2',
  orf: 'image/x-olympus-orf', rw2: 'image/x-panasonic-rw2', raf: 'image/x-fuji-raf', pef: 'image/x-pentax-pef',
  srw: 'image/x-samsung-srw', '3fr': 'image/x-hasselblad-3fr', iiq: 'image/x-phaseone-iiq', x3f: 'image/x-sigma-x3f',
  erf: 'image/x-epson-erf', kdc: 'image/x-kodak-kdc', mrw: 'image/x-minolta-mrw', rwl: 'image/x-leica-rwl',
};
const VIDEO: Record<string, string> = {
  mp4: 'video/mp4', m4v: 'video/mp4', mov: 'video/quicktime', qt: 'video/quicktime', mkv: 'video/x-matroska',
  webm: 'video/webm', avi: 'video/x-msvideo', mts: 'video/mp2t', m2ts: 'video/mp2t', '3gp': 'video/3gpp',
  wmv: 'video/x-ms-wmv', mpg: 'video/mpeg', mpeg: 'video/mpeg', flv: 'video/x-flv',
};

export function endung(dateiname: string): string {
  const i = dateiname.lastIndexOf('.');
  return i < 0 ? '' : dateiname.slice(i + 1).toLowerCase();
}

/** Welche Art Medium ist diese Datei? null = keine Mediendatei (z. B. .xmp, .txt), wird ignoriert. */
export function artVon(dateiname: string): { art: MediumArt; mime: string } | null {
  const e = endung(dateiname);
  if (BILD[e]) return { art: 'bild', mime: BILD[e] };
  if (RAW[e]) return { art: 'raw', mime: RAW[e] };
  if (VIDEO[e]) return { art: 'video', mime: VIDEO[e] };
  return null;
}

/** Formate, die alle Browser direkt anzeigen können. */
export function browserTauglichesBild(mime: string | null): boolean {
  return mime === 'image/jpeg' || mime === 'image/png' || mime === 'image/gif' || mime === 'image/webp' || mime === 'image/avif';
}
