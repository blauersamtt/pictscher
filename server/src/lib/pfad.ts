import path from 'node:path';
import { ungueltig } from './fehler.js';

/** Ordner, die nie zur Bibliothek gehören: unser eigener Bereich, NAS-Systemordner, Papierkörbe. */
const IGNORIERT = new Set(['@eaDir', '#recycle', '#snapshot', '$RECYCLE.BIN', 'System Volume Information', 'lost+found']);

export function wirdIgnoriert(name: string): boolean {
  return name.startsWith('.') || IGNORIERT.has(name);
}

/** Interner Bereich in jeder Bibliothek (Papierkorb, Zwischenablage beim Hochladen). Beginnt mit Punkt = wird nie gescannt. */
export const INTERN = '.pictscher';

/**
 * Prüft einen Ordner- oder Dateinamen, den ein Mensch eingibt.
 * Verboten sind Zeichen, die unter Windows/SMB nicht gehen, damit die Ordner im Explorer genauso funktionieren.
 */
export function nameGueltig(roh: string): string {
  const name = roh.normalize('NFC').trim();
  if (!name) throw ungueltig('Der Name darf nicht leer sein.');
  if (name === '.' || name === '..') throw ungueltig('Dieser Name ist nicht erlaubt.');
  if (name.startsWith('.')) throw ungueltig('Namen dürfen nicht mit einem Punkt beginnen: solche Ordner sind versteckt.');
  if (/[\\/:*?"<>|\u0000-\u001f]/.test(name)) throw ungueltig('Diese Zeichen gehen nicht in Namen: \\ / : * ? " < > |');
  if (name.endsWith('.')) throw ungueltig('Namen dürfen nicht mit einem Punkt enden.');
  if (Buffer.byteLength(name, 'utf8') > 240) throw ungueltig('Der Name ist zu lang.');
  if (IGNORIERT.has(name)) throw ungueltig('Dieser Name ist für das System reserviert.');
  return name;
}

/** Relativer Pfad mit / als Trenner, '' ist die Wurzel. */
export function relVerbinden(...teile: string[]): string {
  return teile.filter((t) => t !== '').join('/');
}

export function relEltern(rel: string): string {
  const i = rel.lastIndexOf('/');
  return i < 0 ? '' : rel.slice(0, i);
}

export function relName(rel: string): string {
  return rel.slice(rel.lastIndexOf('/') + 1);
}

/** Ist `kind` gleich `vorfahr` oder liegt darin? */
export function relLiegtIn(kind: string, vorfahr: string): boolean {
  return vorfahr === '' || kind === vorfahr || kind.startsWith(vorfahr + '/');
}

/** Absoluter Pfad auf der Festplatte; verhindert, dass ein relativer Pfad aus der Bibliothek ausbricht. */
export function absolut(wurzel: string, rel: string): string {
  const ziel = path.resolve(wurzel, ...rel.split('/').filter(Boolean));
  const basis = path.resolve(wurzel);
  if (ziel !== basis && !ziel.startsWith(basis + path.sep)) throw ungueltig('Ungültiger Pfad.');
  return ziel;
}
