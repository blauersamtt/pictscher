import fs from 'node:fs';
import path from 'node:path';
import { sql } from 'kysely';
import { db } from '../db/db.js';

/**
 * Ortsnamen aus GPS, ganz ohne Internet: nächster Ort aus der GeoNames-Liste (orte.tsv, CC BY 4.0).
 * Läuft im Server selbst, also auch ohne KI-Dienst.
 */
const ORTE_DATEI = process.env.PZ_ORTE ?? path.resolve(import.meta.dirname, '..', '..', 'orte.tsv');
/** Weiter weg als das: kein Ortsname (z. B. auf dem Meer oder in den Bergen). */
const MAX_KM_ORT = 25;

interface Orte {
  namen: string[];
  land: string[];
  breite: Float32Array;
  laenge: Float32Array;
  raster: Map<number, number[]>;
}

let orte: Orte | null | undefined;

function zelle(br: number, la: number): number {
  return (Math.floor(br) + 90) * 400 + (Math.floor(la) + 180);
}

function laden(): Orte | null {
  if (orte !== undefined) return orte;
  if (!fs.existsSync(ORTE_DATEI)) {
    orte = null;
    return null;
  }
  const zeilen = fs.readFileSync(ORTE_DATEI, 'utf8').split('\n').filter(Boolean);
  const o: Orte = {
    namen: new Array(zeilen.length), land: new Array(zeilen.length),
    breite: new Float32Array(zeilen.length), laenge: new Float32Array(zeilen.length), raster: new Map(),
  };
  zeilen.forEach((z, i) => {
    const [name, br, la, cc] = z.split('\t');
    // „Zürich (Kreis 1)“ → „Zürich“: Stadtteile zählen als die Stadt
    o.namen[i] = name.replace(/\s*\([^)]*\)\s*$/, '');
    o.land[i] = cc;
    o.breite[i] = Number(br);
    o.laenge[i] = Number(la);
    const k = zelle(o.breite[i], o.laenge[i]);
    const liste = o.raster.get(k);
    if (liste) liste.push(i);
    else o.raster.set(k, [i]);
  });
  orte = o;
  return o;
}

export function orteVerfuegbar(): boolean {
  return laden() !== null;
}

/** Nächster Ort zu einer Koordinate, oder null. */
export function ortFinden(br: number, la: number): { ort: string | null; land: string } | null {
  const o = laden();
  if (!o) return null;
  let beste = -1;
  let besteKm = Infinity;
  const fb = Math.floor(br);
  const fl = Math.floor(la);
  const cosB = Math.cos((br * Math.PI) / 180);
  for (let db_ = -1; db_ <= 1; db_++) {
    for (let dl = -1; dl <= 1; dl++) {
      const liste = o.raster.get(zelle(fb + db_, ((fl + dl + 180 + 360) % 360) - 180));
      if (!liste) continue;
      for (const i of liste) {
        const x = (o.laenge[i] - la) * cosB;
        const y = o.breite[i] - br;
        const km = Math.sqrt(x * x + y * y) * 111.2;
        if (km < besteKm) {
          besteKm = km;
          beste = i;
        }
      }
    }
  }
  if (beste < 0) return null;
  return { ort: besteKm <= MAX_KM_ORT ? o.namen[beste] : null, land: o.land[beste] };
}

const laenderNamen = new Intl.DisplayNames(['de'], { type: 'region' });
export function landName(code: string | null): string | null {
  if (!code) return null;
  try {
    return laenderNamen.of(code) ?? code;
  } catch {
    return code;
  }
}

/** Bestimmt Ortsnamen für Fotos mit GPS, die noch keinen haben (in Portionen). */
export async function orteNachtragen(): Promise<number> {
  if (!orteVerfuegbar()) return 0;
  let gesamt = 0;
  for (;;) {
    const zeilen = await db.selectFrom('medium').select(['id', 'breitengrad', 'laengengrad'])
      .where('ort_geprueft', '=', false).where('breitengrad', 'is not', null).where('laengengrad', 'is not', null)
      .limit(1000).execute();
    if (!zeilen.length) return gesamt;
    const ids: string[] = [];
    const namen: (string | null)[] = [];
    const laender: (string | null)[] = [];
    for (const z of zeilen) {
      const f = ortFinden(z.breitengrad!, z.laengengrad!);
      ids.push(z.id);
      namen.push(f?.ort ?? null);
      laender.push(f?.land ?? null);
    }
    await sql`update medium m set ort = u.ort, land = u.land, ort_geprueft = true
      from unnest(${ids}::uuid[], ${namen}::text[], ${laender}::text[]) as u(id, ort, land)
      where m.id = u.id`.execute(db);
    gesamt += zeilen.length;
  }
}

let wecker: NodeJS.Timeout | null = null;
let laeuft = false;
/** Nach neuen Fotos: Ortsnamen bald nachtragen (gesammelt, damit es bei 1000 Fotos nicht 1000-mal läuft). */
export function orteWecken(): void {
  if (wecker || !orteVerfuegbar()) return;
  wecker = setTimeout(async () => {
    wecker = null;
    if (laeuft) return;
    laeuft = true;
    try {
      await orteNachtragen();
    } catch {
      /* der regelmässige Lauf versucht es wieder */
    } finally {
      laeuft = false;
    }
  }, 5000);
  wecker.unref();
}
