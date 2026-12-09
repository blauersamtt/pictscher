import { config } from '../config.js';

/**
 * Verbindung zu den KI-Diensten. Mehrere sind möglich (PZ_KI_URL, durch Komma getrennt):
 * Der erste erreichbare gewinnt. So übernimmt der KI-Helfer auf dem starken PC, wenn er läuft,
 * und sonst rechnet der KI-Container im NAS.
 */
export interface KiStatus {
  url: string;
  version: string;
  geraet: string;
  geladen: string[];
  laedt: string | null;
  fehler: string | null;
}

export interface GefundenesGesicht {
  box: [number, number, number, number];
  score: number;
  vektor: number[];
}

export interface Analyse {
  clip?: number[];
  gesichter?: GefundenesGesicht[];
  text?: string;
}

export class KiNichtErreichbar extends Error {}

let gewaehlt: KiStatus | null = null;
let geprueftAm = 0;
const PRUEFABSTAND = 60_000;

function kopf(extra: Record<string, string> = {}): Record<string, string> {
  return config.kiSchluessel ? { ...extra, 'x-pictscher-schluessel': config.kiSchluessel } : extra;
}

async function statusVon(url: string): Promise<KiStatus | null> {
  try {
    const r = await fetch(`${url}/status`, { headers: kopf(), signal: AbortSignal.timeout(3000) });
    if (!r.ok) return null;
    const s = (await r.json()) as Omit<KiStatus, 'url'> & { dienst?: string };
    if (s.dienst !== 'pictscher-ki') return null;
    return { url, version: s.version, geraet: s.geraet, geladen: s.geladen, laedt: s.laedt, fehler: s.fehler };
  } catch {
    return null;
  }
}

/** Der beste erreichbare Dienst (zwischengespeichert für eine Minute). */
export async function kiDienst(neuPruefen = false): Promise<KiStatus | null> {
  if (!config.kiUrls.length) return null;
  if (!neuPruefen && Date.now() - geprueftAm < PRUEFABSTAND) return gewaehlt;
  geprueftAm = Date.now();
  const alle = await Promise.all(config.kiUrls.map(statusVon));
  gewaehlt = alle.find((s) => s !== null) ?? null;
  return gewaehlt;
}

async function anfrage<T>(pfad: string, init: RequestInit, zeit: number): Promise<T> {
  const dienst = await kiDienst();
  if (!dienst) throw new KiNichtErreichbar('KI-Dienst nicht erreichbar');
  let r: Response;
  try {
    r = await fetch(`${dienst.url}${pfad}`, { ...init, signal: AbortSignal.timeout(zeit) });
  } catch (f) {
    // Beim nächsten Mal neu wählen (vielleicht ist der Helfer-PC eingeschlafen)
    geprueftAm = 0;
    throw new KiNichtErreichbar(`KI-Dienst antwortet nicht: ${(f as Error).message}`);
  }
  if (!r.ok) {
    const text = await r.text().catch(() => '');
    const fehler = new Error(`KI-Dienst: ${r.status} ${text.slice(0, 200)}`) as Error & { status: number };
    fehler.status = r.status;
    throw fehler;
  }
  return (await r.json()) as T;
}

/** Bild analysieren. Beim ersten Mal lädt der Dienst seine Modelle, darum grosszügige Wartezeit. */
export function analysieren(bild: Buffer, was = 'clip,gesichter,text'): Promise<Analyse> {
  return anfrage<Analyse>(`/analyse?was=${encodeURIComponent(was)}`, {
    method: 'POST',
    headers: kopf({ 'content-type': 'application/octet-stream' }),
    body: new Uint8Array(bild),
  }, 10 * 60_000);
}

const textCache = new Map<string, Float32Array>();

/** Suchbegriff → Vektor (die letzten 200 Begriffe bleiben im Speicher). */
export async function textVektor(text: string): Promise<Float32Array> {
  const schluessel = text.trim().toLowerCase();
  const da = textCache.get(schluessel);
  if (da) return da;
  const r = await anfrage<{ clip: number[][] }>('/text', {
    method: 'POST',
    headers: kopf({ 'content-type': 'application/json' }),
    body: JSON.stringify({ texte: [text.trim()] }),
  }, 5 * 60_000);
  const v = Float32Array.from(r.clip[0]);
  textCache.set(schluessel, v);
  if (textCache.size > 200) textCache.delete(textCache.keys().next().value!);
  return v;
}
