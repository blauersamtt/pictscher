import crypto from 'node:crypto';
import { hash, verify } from '@node-rs/argon2';
import type { FastifyReply, FastifyRequest } from 'fastify';
import { config } from '../config.js';
import { db, type Benutzer } from '../db/db.js';
import { HttpFehler } from '../lib/fehler.js';

/**
 * Anmeldung mit Benutzername + Passwort, Sitzungen als zufälliges Token.
 * In der Datenbank liegt nur der SHA-256 des Tokens: Ein Datenbank-Leck verrät keine Sitzungen.
 * Web: httpOnly-Cookie. App: "Authorization: Bearer <token>".
 * Sitzungen laufen nach 90 Tagen ohne Nutzung ab (jede Nutzung verlängert).
 */

export const COOKIE = 'pz_sitzung';
const LAUFZEIT_MS = 90 * 86_400_000;

export async function passwortHashen(passwort: string): Promise<string> {
  return hash(passwort, { memoryCost: 19_456, timeCost: 2, parallelism: 1 });
}

export async function passwortPruefen(hashWert: string, passwort: string): Promise<boolean> {
  try {
    return await verify(hashWert, passwort);
  } catch {
    return false;
  }
}

export function passwortGenug(passwort: string): void {
  if (passwort.length < 8) throw new HttpFehler(400, 'Das Passwort braucht mindestens 8 Zeichen.', 'passwort_kurz');
  if (passwort.length > 512) throw new HttpFehler(400, 'Das Passwort ist zu lang.', 'passwort_lang');
}

const tokenHash = (token: string) => crypto.createHash('sha256').update(token).digest();

export async function sitzungErstellen(benutzerId: string, geraet: string | null): Promise<string> {
  const token = crypto.randomBytes(32).toString('base64url');
  await db.insertInto('sitzung').values({
    token_hash: tokenHash(token), benutzer_id: benutzerId, geraet: geraet?.slice(0, 200) ?? null,
    laeuft_ab_am: new Date(Date.now() + LAUFZEIT_MS),
  }).execute();
  return token;
}

export async function sitzungBeenden(token: string): Promise<void> {
  await db.deleteFrom('sitzung').where('token_hash', '=', tokenHash(token)).execute();
}

export async function alleSitzungenBeenden(benutzerId: string): Promise<void> {
  await db.deleteFrom('sitzung').where('benutzer_id', '=', benutzerId).execute();
}

export function tokenAus(req: FastifyRequest): string | null {
  const kopf = req.headers.authorization;
  if (kopf?.startsWith('Bearer ')) return kopf.slice(7).trim() || null;
  return req.cookies?.[COOKIE] ?? null;
}

/** Zuletzt-Zeit nur alle paar Minuten schreiben, nicht bei jedem Vorschaubild. */
const zuletztGeschrieben = new Map<string, number>();

export async function benutzerAusAnfrage(req: FastifyRequest): Promise<Benutzer | null> {
  const token = tokenAus(req);
  if (!token) return null;
  const h = tokenHash(token);
  const zeile = await db.selectFrom('sitzung as s').innerJoin('benutzer as b', 'b.id', 's.benutzer_id')
    .selectAll('b').select('s.laeuft_ab_am')
    .where('s.token_hash', '=', h).executeTakeFirst();
  if (!zeile || zeile.laeuft_ab_am < new Date() || zeile.deaktiviert_am) return null;
  const schluessel = h.toString('hex');
  if (Date.now() - (zuletztGeschrieben.get(schluessel) ?? 0) > 5 * 60_000) {
    zuletztGeschrieben.set(schluessel, Date.now());
    void db.updateTable('sitzung').set({ zuletzt_am: new Date(), laeuft_ab_am: new Date(Date.now() + LAUFZEIT_MS) })
      .where('token_hash', '=', h).execute();
  }
  const { laeuft_ab_am: _, ...benutzer } = zeile;
  return benutzer;
}

export function cookieSetzen(antwort: FastifyReply, token: string): void {
  antwort.setCookie(COOKIE, token, {
    path: '/', httpOnly: true, sameSite: 'lax', secure: config.sicheresCookie, maxAge: LAUFZEIT_MS / 1000,
  });
}

export function cookieLoeschen(antwort: FastifyReply): void {
  antwort.clearCookie(COOKIE, { path: '/' });
}

/** Einfache Bremse gegen Passwort-Raten: pro IP+Benutzername max. 10 Fehlversuche in 15 Minuten. */
const fehlversuche = new Map<string, { anzahl: number; bis: number }>();

export function bremsePruefen(schluessel: string): void {
  const e = fehlversuche.get(schluessel);
  if (e && e.bis > Date.now() && e.anzahl >= 10) {
    throw new HttpFehler(429, 'Zu viele Versuche. Bitte in ein paar Minuten nochmals.', 'zu_viele_versuche');
  }
}

export function fehlversuchMerken(schluessel: string): void {
  const e = fehlversuche.get(schluessel);
  if (!e || e.bis < Date.now()) fehlversuche.set(schluessel, { anzahl: 1, bis: Date.now() + 15 * 60_000 });
  else e.anzahl++;
}

export function fehlversucheVergessen(schluessel: string): void {
  fehlversuche.delete(schluessel);
}

export async function abgelaufeneSitzungenLoeschen(): Promise<void> {
  await db.deleteFrom('sitzung').where('laeuft_ab_am', '<', new Date()).execute();
}
