// Erzeugt alle Logo-Dateien von Pictscher aus einer Quelle: dem p mit der Blende.
// Aufruf im Projektordner: node brand/erzeugen.mjs
// Schreibt SVGs nach brand/assets und web/static, PNGs für die Android-App.

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import sharp from 'sharp';

const wurzel = join(dirname(fileURLToPath(import.meta.url)), '..');
const NIGHT = '#0B0D10';
const PAPER = '#F2F3EF';

/** Die sechs Blendenfarben, im Uhrzeigersinn ab oben: Sonne, Bernstein, Koralle, Magenta, Blau, Türkis. */
export const SPEKTRUM = ['#FFB547', '#FF8A3D', '#FF4F6D', '#C24FE0', '#5468FF', '#18C2B0'];

const z = (n) => +n.toFixed(2);

/**
 * Lamellen einer Blende: n Lamellen um eine n-eckige Öffnung (Radius r) im Kreis R.
 * Jede Lamelle liegt zwischen der Verlängerung zweier Kanten der Öffnung.
 */
function lamellen({ cx, cy, R, r, n = 6, dreh = -90 }) {
  const ecke = (k) => {
    const a = ((dreh + (360 * k) / n) * Math.PI) / 180;
    return [cx + r * Math.cos(a), cy + r * Math.sin(a)];
  };
  // Von der Ecke k+1 aus die Kante k verlängern, bis sie den Aussenkreis trifft
  const aussen = (k) => {
    const [x0, y0] = ecke(k), [x1, y1] = ecke(k + 1);
    let dx = x1 - x0, dy = y1 - y0;
    const l = Math.hypot(dx, dy); dx /= l; dy /= l;
    const fx = x1 - cx, fy = y1 - cy;
    const b = fx * dx + fy * dy, c = fx * fx + fy * fy - R * R;
    const t = -b + Math.sqrt(b * b - c);
    return [x1 + t * dx, y1 + t * dy];
  };
  return Array.from({ length: n }, (_, k) => {
    const [vx, vy] = ecke(k + 1), [ax, ay] = aussen(k), [bx, by] = aussen(k + 1);
    return `M${z(vx)} ${z(vy)}L${z(ax)} ${z(ay)}A${R} ${R} 0 0 1 ${z(bx)} ${z(by)}Z`;
  });
}

/**
 * Die Blende als SVG-Gruppe. Die Spalten zwischen den Lamellen sind ausgestanzt (Maske),
 * darum passt sie auf jeden Hintergrund.
 */
function blende(id, { cx, cy, R, r, n = 6, dreh = -90, farben = SPEKTRUM, spalt = 1.6, tiefe = true, ring = 0 }) {
  // Lamelle k = n-2 liegt oben; dort beginnt die erste Farbe
  const farbe = (k) => farben[(k + 2) % n % farben.length];
  const wege = lamellen({ cx, cy, R, r, n, dreh });
  const maske = `<mask id="${id}m" maskUnits="userSpaceOnUse"><rect x="${cx - R - 2}" y="${cy - R - 2}" width="${2 * R + 4}" height="${2 * R + 4}" fill="#fff"/>${wege.map((d) => `<path d="${d}" fill="none" stroke="#000" stroke-width="${spalt}" stroke-linejoin="round"/>`).join('')}</mask>`;
  const schatten = tiefe
    ? `<radialGradient id="${id}t" cx="${cx}" cy="${cy}" r="${R}" gradientUnits="userSpaceOnUse"><stop offset="${z(r / R)}" stop-color="#000" stop-opacity=".34"/><stop offset=".78" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#fff" stop-opacity=".10"/></radialGradient>`
    : '';
  const flaechen = wege.map((d, k) => `<path d="${d}" fill="${farbe(k)}"/>`).join('');
  const ueber = tiefe ? `<circle cx="${cx}" cy="${cy}" r="${R}" fill="url(#${id}t)"/>` : '';
  const ringSvg = ring ? `<circle cx="${cx}" cy="${cy}" r="${z(R + ring * 1.6)}" fill="none" stroke="${PAPER}" stroke-width="${ring}"/>` : '';
  return `<defs>${maske}${schatten}</defs><g mask="url(#${id}m)">${flaechen}${ueber}</g>${ringSvg}`;
}

const svg = (vb, inhalt, titel = 'pictscher') =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vb}"><title>${titel}</title>${inhalt}</svg>\n`;
const kachel = (s = 64, farbe = NIGHT) => `<rect width="${s}" height="${s}" rx="${s / 4}" fill="${farbe}"/>`;

/**
 * Die Marke im 64er-Raster: ein kleines p. Stiel und Rahmen gleich dick (5.5),
 * im Bauch die Blende mit sechs farbigen Lamellen.
 * hell = Farbe von Stiel und Rahmen, farben = Lamellen.
 */
const P = { stiel: 5.5, x: 15, oben: 16, unten: 52, cx: 35, cy: 31, rahmen: 16, R: 11.6, r: 3.87 };
function marke(id, { hell = PAPER, farben = SPEKTRUM, spalt = 1.3, tiefe = true } = {}) {
  return `<rect x="${P.x}" y="${P.oben}" width="${P.stiel}" height="${P.unten - P.oben}" rx="${P.stiel / 2}" fill="${hell}"/>` +
    `<circle cx="${P.cx}" cy="${P.cy}" r="${P.rahmen}" fill="none" stroke="${hell}" stroke-width="${P.stiel}"/>` +
    blende(id, { cx: P.cx, cy: P.cy, R: P.R, r: P.r, spalt, farben, tiefe });
}
// Marke in einem anderen Raster: Mitte des p (33, 34) auf (mx, my), Grösse s (1 = 64er-Raster)
const versetzt = (inhalt, mx, my, s) => `<g transform="translate(${z(mx - 33 * s)} ${z(my - 34 * s)}) scale(${s})">${inhalt}</g>`;

const wortmarke = (farbe) =>
  `<text x="80" y="45" font-family="Geist, system-ui, -apple-system, Segoe UI, sans-serif" font-weight="600" font-size="40" letter-spacing="-1.2" fill="${farbe}">pictscher</text>`;

const dateien = {
  'brand/assets/mark.svg': svg('0 0 64 64', kachel() + marke('a')),
  'brand/assets/favicon.svg': svg('0 0 64 64', kachel() + versetzt(marke('a', { spalt: 1.8, tiefe: false }), 32, 32, 1.12)),
  'brand/assets/glyph.svg': svg('12 13 42 42', marke('a', { hell: 'currentColor' })),
  'brand/assets/logo.svg': svg('0 0 268 64', kachel() + marke('a') + wortmarke(NIGHT)),
  'brand/assets/logo-negativ.svg': svg('0 0 268 64', kachel(64, '#1F2329') + marke('a') + wortmarke(PAPER)),
  // App-Icon: Vordergrund bleibt im sicheren Kreis (66 von 108)
  'brand/assets/app-icon/vordergrund.svg': svg('0 0 108 108', versetzt(marke('a'), 54, 54, 1.12)),
  'brand/assets/app-icon/hintergrund.svg': svg('0 0 108 108', `<rect width="108" height="108" fill="${NIGHT}"/>`),
  'brand/assets/app-icon/monochrom.svg': svg('0 0 108 108', versetzt(marke('a', { hell: '#fff', farben: ['#fff'], spalt: 1.8, tiefe: false }), 54, 54, 1.12)),
  'brand/assets/app-icon/app-icon.svg': svg('0 0 108 108', `<rect width="108" height="108" fill="${NIGHT}"/>` + versetzt(marke('a'), 54, 54, 1.12)),
  // Konstruktion fürs Brandbook
  'brand/assets/konstruktion.svg': svg('0 0 64 64', kachel() + marke('a', { tiefe: false }) +
    `<g fill="none" stroke="#fff" stroke-opacity=".75" stroke-width=".35" stroke-dasharray="1 1">` +
    `<circle cx="${P.cx}" cy="${P.cy}" r="${P.rahmen + P.stiel / 2}"/><circle cx="${P.cx}" cy="${P.cy}" r="${P.R}"/><circle cx="${P.cx}" cy="${P.cy}" r="${P.r}"/>` +
    `<line x1="0" y1="${P.cy}" x2="64" y2="${P.cy}"/><line x1="${P.cx}" y1="0" x2="${P.cx}" y2="64"/>` +
    `<line x1="${P.x}" y1="0" x2="${P.x}" y2="64"/><line x1="0" y1="${P.oben}" x2="64" y2="${P.oben}"/><line x1="0" y1="${P.unten}" x2="64" y2="${P.unten}"/></g>`, 'Konstruktion'),
  // Entwürfe (Herleitung)
  'brand/assets/entwuerfe/a-spektrum.svg': svg('0 0 64 64', kachel() + blende('a', { cx: 32, cy: 32, R: 22, r: 7.2 }), 'Entwurf A'),
  'brand/assets/entwuerfe/b-ordner-blende.svg': svg('0 0 64 64', kachel() +
    `<path d="M12 20a4 4 0 0 1 4-4h9l4 4.5h19a4 4 0 0 1 4 4V45a4 4 0 0 1-4 4H16a4 4 0 0 1-4-4z" fill="${PAPER}"/><circle cx="32" cy="34.6" r="12" fill="${NIGHT}"/>` +
    blende('a', { cx: 32, cy: 34.6, R: 10.6, r: 3.6, spalt: 1.2 }), 'Entwurf B'),
  'brand/assets/entwuerfe/c-p-blende.svg': svg('0 0 64 64', kachel() + `<rect x="13" y="17" width="8" height="35" rx="4" fill="${PAPER}"/>` + blende('a', { cx: 35, cy: 31, R: 15, r: 5, spalt: 1.4 }), 'Entwurf C'),
  'brand/assets/entwuerfe/d-p-rahmen.svg': svg('0 0 64 64', kachel() + marke('a'), 'Entwurf D'),
};
// Die Weboberfläche nutzt dieselben Dateien
dateien['web/static/mark.svg'] = dateien['brand/assets/mark.svg'];
dateien['web/static/favicon.svg'] = dateien['brand/assets/favicon.svg'];

for (const [pfad, inhalt] of Object.entries(dateien)) {
  const ziel = join(wurzel, pfad);
  mkdirSync(dirname(ziel), { recursive: true });
  writeFileSync(ziel, inhalt);
}

// PNGs
const png = (svgText, groesse, ziel) => {
  const pfad = join(wurzel, ziel);
  mkdirSync(dirname(pfad), { recursive: true });
  return sharp(Buffer.from(svgText), { density: 72 * Math.max(1, groesse / 64) * 2 })
    .resize(groesse, groesse).png().toFile(pfad);
};
const res = 'app/android/app/src/main/res';
const dichten = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
const aufgaben = [
  png(dateien['brand/assets/mark.svg'], 256, 'brand/assets/app-icon/pictscher-256.png'),
  png(dateien['brand/assets/mark.svg'], 192, 'app/assets/zeichen.png'),
];
for (const [name, f] of Object.entries(dichten)) {
  aufgaben.push(png(dateien['brand/assets/mark.svg'], 48 * f, `${res}/mipmap-${name}/ic_launcher.png`));
  aufgaben.push(png(dateien['brand/assets/app-icon/vordergrund.svg'], 108 * f, `${res}/mipmap-${name}/ic_launcher_foreground.png`));
  aufgaben.push(png(dateien['brand/assets/app-icon/monochrom.svg'], 108 * f, `${res}/mipmap-${name}/ic_launcher_monochrome.png`));
}
// Banner für Android TV
const banner = svg('0 0 320 180', `<rect width="320" height="180" fill="${NIGHT}"/>` + versetzt(marke('b'), 84, 90, 2.1) +
  `<text x="140" y="104" font-family="Geist, Segoe UI, system-ui, sans-serif" font-weight="600" font-size="38" letter-spacing="-1.2" fill="${PAPER}">pictscher</text>`);
aufgaben.push(sharp(Buffer.from(banner), { density: 144 }).resize(320, 180).flatten({ background: NIGHT }).png().toFile(join(wurzel, `${res}/drawable-xhdpi/banner.png`)));
await Promise.all(aufgaben);
console.log(`${Object.keys(dateien).length} SVGs und ${aufgaben.length} PNGs geschrieben.`);
