import { einstellungLesen, einstellungSchreiben } from '../db/db.js';

/**
 * Arbeitstempo der Hintergrundarbeit (Vorschaubilder, Videos, KI). Damit das NAS beim Einlesen
 * grosser Sammlungen nicht stundenlang unter Volllast steht und heiss läuft:
 *  - sanft:  tagsüber nur ein Auftrag gleichzeitig und nach jedem eine Pause (3× so lang wie die Arbeit,
 *            also höchstens etwa ein Viertel der Zeit am Rechnen); nachts (1–7 Uhr) zügiger.
 *  - normal: tagsüber kurze Pausen, nachts ohne Pause.
 *  - voll:   ohne Pausen (z. B. für das erste Einlesen, wenn die Last egal ist).
 */
export const TEMPI = ['sanft', 'normal', 'voll'] as const;
export type Tempo = (typeof TEMPI)[number];

export const NACHT_VON = 1;
export const NACHT_BIS = 7;

function gueltig(t: unknown): t is Tempo {
  return typeof t === 'string' && (TEMPI as readonly string[]).includes(t);
}

const vorgabe: Tempo = gueltig(process.env.PZ_TEMPO) ? process.env.PZ_TEMPO : 'sanft';
let aktuell: Tempo = vorgabe;

export async function tempoLaden(): Promise<Tempo> {
  const gespeichert = await einstellungLesen<unknown>('tempo', vorgabe);
  aktuell = gueltig(gespeichert) ? gespeichert : vorgabe;
  return aktuell;
}

export async function tempoSetzen(t: Tempo): Promise<void> {
  await einstellungSchreiben('tempo', t);
  aktuell = t;
}

export function tempo(): Tempo {
  return aktuell;
}

export function istNacht(jetzt = new Date()): boolean {
  const h = jetzt.getHours();
  return h >= NACHT_VON && h < NACHT_BIS;
}

/** Pause nach einem Auftrag = Arbeitszeit × Faktor. */
export function pausenFaktor(t: Tempo = aktuell, jetzt = new Date()): number {
  if (t === 'voll') return 0;
  const nacht = istNacht(jetzt);
  if (t === 'normal') return nacht ? 0 : 0.5;
  return nacht ? 0.5 : 3;
}

/** Wie viele Aufträge einer Art gleichzeitig laufen dürfen. */
export function parallelGrenze(max: number, t: Tempo = aktuell, jetzt = new Date()): number {
  return t === 'sanft' && !istNacht(jetzt) ? Math.min(1, max) : max;
}

/** Nach getaner Arbeit kurz durchatmen lassen (höchstens eine Minute am Stück). */
export async function atempause(arbeitMs: number): Promise<void> {
  const ms = Math.min(60_000, Math.round(arbeitMs * pausenFaktor()));
  if (ms >= 20) await new Promise((fertig) => setTimeout(fertig, ms));
}
