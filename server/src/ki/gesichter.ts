import { createHash } from 'node:crypto';
import fs from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
import type { InferenceSession } from 'onnxruntime-node';
import { pfade } from '../config.js';
import type { GefundenesGesicht } from './client.js';

/**
 * Gesichter finden und erkennen direkt im Server, ohne den KI-Dienst.
 * Rechnet wie der KI-Dienst (dieselben Modelle YuNet und SFace),
 * damit die Vektoren zusammenpassen: Wer später die KI dazunimmt, behält Personen und Namen.
 */

/**
 * Das Modell nimmt hier nur 640×640 an (der KI-Dienst rechnet über OpenCV mit 1280). Darum sucht der Server
 * gröber: sehr kleine Gesichter in Gruppenfotos findet nur der KI-Dienst, dafür geht es viermal schneller.
 * Die Mindestgrösse ist im Verhältnis gleich wie beim KI-Dienst (32 von 1280).
 */
const DETEKTION = 640;
const MIN_GESICHT = 16;
const SCHWELLE = 0.75;
const UEBERLAPPUNG = 0.3;
const HOECHSTENS = 50;
const SCHRITTE = [8, 16, 32];

const HF = 'https://huggingface.co/opencv';
const MODELLE = {
  finder: {
    datei: 'gesicht/yunet.onnx',
    url: `${HF}/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx`,
    sha256: '8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4',
  },
  erkenner: {
    datei: 'gesicht/sface.onnx',
    url: `${HF}/face_recognition_sface/resolve/main/face_recognition_sface_2021dec.onnx`,
    sha256: '0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79',
  },
};

/** Lage der fünf Merkpunkte (Augen, Nase, Mundwinkel) im ausgerichteten 112×112-Ausschnitt, wie in OpenCV. */
const ZIEL: [number, number][] = [[38.2946, 51.6963], [73.5318, 51.5014], [56.0252, 71.7366], [41.5493, 92.3655], [70.7299, 92.2041]];

async function sha256(datei: string): Promise<string> {
  return createHash('sha256').update(await fs.readFile(datei)).digest('hex');
}

/** Holt ein Modell beim ersten Gebrauch und prüft die Prüfsumme (nie ein unbekanntes Modell laden). */
async function modellDatei(m: (typeof MODELLE)[keyof typeof MODELLE]): Promise<string> {
  const ziel = path.join(pfade.modelle, m.datei);
  if (await fs.access(ziel).then(() => true, () => false)) return ziel;
  await fs.mkdir(path.dirname(ziel), { recursive: true });
  const r = await fetch(m.url, { signal: AbortSignal.timeout(10 * 60_000) });
  if (!r.ok) throw new Error(`Gesichtsmodell konnte nicht geladen werden (${r.status})`);
  const temp = `${ziel}.${process.pid}.laden`;
  await fs.writeFile(temp, Buffer.from(await r.arrayBuffer()));
  if ((await sha256(temp)) !== m.sha256) {
    await fs.rm(temp, { force: true });
    throw new Error('Gesichtsmodell: Prüfsumme stimmt nicht, Datei verworfen');
  }
  await fs.rename(temp, ziel);
  return ziel;
}

let sitzungen: Promise<{ ort: typeof import('onnxruntime-node'); finder: InferenceSession; erkenner: InferenceSession }> | null = null;

function laden() {
  sitzungen ??= (async () => {
    const ort = await import('onnxruntime-node');
    // Sparsam rechnen: das NAS soll nebenbei noch Filme abspielen können
    const optionen: InferenceSession.SessionOptions = { logSeverityLevel: 3, intraOpNumThreads: 2, interOpNumThreads: 1, executionMode: 'sequential' };
    const [f, e] = await Promise.all([modellDatei(MODELLE.finder), modellDatei(MODELLE.erkenner)]);
    return { ort, finder: await ort.InferenceSession.create(f, optionen), erkenner: await ort.InferenceSession.create(e, optionen) };
  })().catch((f) => {
    sitzungen = null;
    throw f;
  });
  return sitzungen;
}

interface Fund {
  x: number;
  y: number;
  b: number;
  h: number;
  score: number;
  punkte: number[]; // 5 × (x, y)
}

function ueberlappung(a: Fund, b: Fund): number {
  const x1 = Math.max(a.x, b.x);
  const y1 = Math.max(a.y, b.y);
  const x2 = Math.min(a.x + a.b, b.x + b.b);
  const y2 = Math.min(a.y + a.h, b.y + b.h);
  const schnitt = Math.max(0, x2 - x1) * Math.max(0, y2 - y1);
  const vereinigt = a.b * a.h + b.b * b.h - schnitt;
  return vereinigt > 0 ? schnitt / vereinigt : 0;
}

/** Wertet die Ausgaben von YuNet aus (wie OpenCV FaceDetectorYN). */
export function funde(ausgaben: Record<string, { data: unknown }>, groesse: number): Fund[] {
  const alle: Fund[] = [];
  for (const s of SCHRITTE) {
    const cls = ausgaben[`cls_${s}`].data as Float32Array;
    const obj = ausgaben[`obj_${s}`].data as Float32Array;
    const box = ausgaben[`bbox_${s}`].data as Float32Array;
    const kps = ausgaben[`kps_${s}`].data as Float32Array;
    const spalten = Math.floor(groesse / s);
    const zeilen = Math.floor(groesse / s);
    for (let r = 0; r < zeilen; r++) {
      for (let c = 0; c < spalten; c++) {
        const i = r * spalten + c;
        const score = Math.sqrt(Math.min(1, Math.max(0, cls[i])) * Math.min(1, Math.max(0, obj[i])));
        if (score < SCHWELLE) continue;
        const cx = (c + box[i * 4]) * s;
        const cy = (r + box[i * 4 + 1]) * s;
        const b = Math.exp(box[i * 4 + 2]) * s;
        const h = Math.exp(box[i * 4 + 3]) * s;
        const punkte: number[] = [];
        for (let n = 0; n < 5; n++) punkte.push((kps[i * 10 + 2 * n] + c) * s, (kps[i * 10 + 2 * n + 1] + r) * s);
        alle.push({ x: cx - b / 2, y: cy - h / 2, b, h, score, punkte });
      }
    }
  }
  // Doppelte Funde desselben Gesichts zusammenfassen
  alle.sort((a, b) => b.score - a.score);
  const behalten: Fund[] = [];
  for (const f of alle) {
    if (behalten.length >= HOECHSTENS) break;
    if (behalten.every((k) => ueberlappung(k, f) <= UEBERLAPPUNG)) behalten.push(f);
  }
  return behalten;
}

/** Ähnlichkeitsabbildung (Drehen, Skalieren, Verschieben), die die Merkpunkte bestmöglich auf ZIEL legt. */
export function ausrichtung(punkte: number[]): [number, number, number, number] {
  let mxs = 0, mys = 0, mxd = 0, myd = 0;
  for (let n = 0; n < 5; n++) {
    mxs += punkte[2 * n] / 5;
    mys += punkte[2 * n + 1] / 5;
    mxd += ZIEL[n][0] / 5;
    myd += ZIEL[n][1] / 5;
  }
  let zaehlerA = 0, zaehlerB = 0, nenner = 0;
  for (let n = 0; n < 5; n++) {
    const xs = punkte[2 * n] - mxs, ys = punkte[2 * n + 1] - mys;
    const xd = ZIEL[n][0] - mxd, yd = ZIEL[n][1] - myd;
    zaehlerA += xs * xd + ys * yd;
    zaehlerB += xs * yd - ys * xd;
    nenner += xs * xs + ys * ys;
  }
  const a = zaehlerA / nenner;
  const b = zaehlerB / nenner;
  // Ziel = [a -b; b a] · Quelle + t
  return [a, b, mxd - (a * mxs - b * mys), myd - (b * mxs + a * mys)];
}

/** Schneidet das Gesicht ausgerichtet auf 112×112 aus (bilinear, wie cv2.warpAffine), als RGB-Ebenen für SFace. */
function ausschneiden(rgb: Buffer, breite: number, hoehe: number, punkte: number[]): Float32Array {
  const [a, b, tx, ty] = ausrichtung(punkte);
  const det = a * a + b * b;
  const ebene = 112 * 112;
  const aus = new Float32Array(3 * ebene);
  for (let v = 0; v < 112; v++) {
    for (let u = 0; u < 112; u++) {
      // Umkehrung: Quelle = [a b; -b a] · (Ziel − t) / det
      const du = u - tx, dv = v - ty;
      const x = (a * du + b * dv) / det;
      const y = (-b * du + a * dv) / det;
      const x0 = Math.floor(x), y0 = Math.floor(y);
      const fx = x - x0, fy = y - y0;
      for (let k = 0; k < 3; k++) {
        const wert = (xx: number, yy: number) =>
          xx < 0 || yy < 0 || xx >= breite || yy >= hoehe ? 0 : rgb[(yy * breite + xx) * 3 + k];
        aus[k * ebene + v * 112 + u] =
          wert(x0, y0) * (1 - fx) * (1 - fy) + wert(x0 + 1, y0) * fx * (1 - fy) +
          wert(x0, y0 + 1) * (1 - fx) * fy + wert(x0 + 1, y0 + 1) * fx * fy;
      }
    }
  }
  return aus;
}

function normal(v: Float32Array): number[] {
  let n = 0;
  for (const x of v) n += x * x;
  n = Math.sqrt(n) || 1;
  return Array.from(v, (x) => Math.round((x / n) * 1e6) / 1e6);
}

/** Lädt die Modelle (beim ersten Mal aus dem Internet). Wirft, wenn das nicht geht. */
export async function gesichterBereit(): Promise<void> {
  await laden();
}

let warteschlange: Promise<unknown> = Promise.resolve();

/** Findet die Gesichter in einem Bild. Box relativ zur Bildgrösse (0..1), Vektor wie beim KI-Dienst. */
export function gesichterFinden(bild: Buffer): Promise<GefundenesGesicht[]> {
  // Immer nur ein Bild gleichzeitig: schont das NAS und den Speicher
  const arbeit = warteschlange.then(() => finden(bild));
  warteschlange = arbeit.catch(() => {});
  return arbeit;
}

async function finden(bild: Buffer): Promise<GefundenesGesicht[]> {
  const { ort, finder, erkenner } = await laden();
  const { data: rgb, info } = await sharp(bild).removeAlpha().toColourspace('srgb')
    .resize({ width: DETEKTION, height: DETEKTION, fit: 'inside', withoutEnlargement: true })
    .raw().toBuffer({ resolveWithObject: true });
  const { width: b, height: h } = info;

  // Auf ein schwarzes Quadrat legen, in BGR-Ebenen ohne Normierung (so erwartet es YuNet)
  const ebene = DETEKTION * DETEKTION;
  const eingabe = new Float32Array(3 * ebene);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < b; x++) {
      const q = (y * b + x) * 3;
      const z = y * DETEKTION + x;
      eingabe[z] = rgb[q + 2];
      eingabe[ebene + z] = rgb[q + 1];
      eingabe[2 * ebene + z] = rgb[q];
    }
  }
  const ausgaben = await finder.run({ [finder.inputNames[0]]: new ort.Tensor('float32', eingabe, [1, 3, DETEKTION, DETEKTION]) });

  const ergebnis: GefundenesGesicht[] = [];
  for (const f of funde(ausgaben, DETEKTION)) {
    if (Math.min(f.b, f.h) < MIN_GESICHT) continue;
    const ausschnitt = ausschneiden(rgb, b, h, f.punkte);
    const r = await erkenner.run({ [erkenner.inputNames[0]]: new ort.Tensor('float32', ausschnitt, [1, 3, 112, 112]) });
    const vektor = r[erkenner.outputNames[0]].data as Float32Array;
    const x0 = Math.max(0, f.x), y0 = Math.max(0, f.y);
    const rund = (z: number) => Math.round(z * 1e5) / 1e5;
    ergebnis.push({
      box: [rund(x0 / b), rund(y0 / h), rund(Math.min(f.b, b - x0) / b), rund(Math.min(f.h, h - y0) / h)],
      score: Math.round(f.score * 1e4) / 1e4,
      vektor: normal(vektor),
    });
  }
  return ergebnis;
}
