/** Anzeige-Hilfen in der gewählten Sprache (Schweizer Deutsch, Französisch, Englisch). */
import { gebiet, spracheZustand, t } from './sprache.svelte';

/** Erster Buchstabe gross (französische Monatsnamen beginnen klein). */
function gross(s: string): string {
	return s.charAt(0).toLocaleUpperCase(gebiet()) + s.slice(1);
}

/**
 * Aufnahmezeiten sind "Wanduhrzeit, als UTC gespeichert" (so wie die Kamera sie zeigte).
 * Darum immer mit den UTC-Teilen arbeiten, nie in die Zeitzone des Browsers umrechnen.
 */
export function datum(iso: string | null): string {
	if (!iso) return '';
	return new Date(iso).toLocaleDateString(gebiet(), { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });
}

export function datumZeit(iso: string | null): string {
	if (!iso) return '';
	const d = new Date(iso);
	return `${datum(iso)}, ${String(d.getUTCHours()).padStart(2, '0')}:${String(d.getUTCMinutes()).padStart(2, '0')}`;
}

/** Zeitpunkte, die der Server selbst gesetzt hat (echte Zeitpunkte, nicht Wanduhr). */
export function zeitpunkt(iso: string | null): string {
	if (!iso) return '–';
	return new Date(iso).toLocaleString(gebiet(), { dateStyle: 'medium', timeStyle: 'short' });
}

/** Schlüssel "2026-03" → "März 2026" */
export function monat(schluessel: string): string {
	const [j, m] = schluessel.split('-').map(Number);
	return gross(new Date(Date.UTC(j, m - 1, 1)).toLocaleDateString(gebiet(), { month: 'long', year: 'numeric', timeZone: 'UTC' }));
}

/** Gruppen-Schlüssel "JJJJ-MM"; ohne Datum der feste Schlüssel 'Ohne Datum' (Anzeige mit t()). */
export function monatVon(iso: string | null): string {
	if (!iso) return 'Ohne Datum';
	const d = new Date(iso);
	return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

export function zahl(n: number): string {
	return n.toLocaleString(gebiet());
}

export function bytes(n: number): string {
	if (n < 1024) return `${n} ${t('B')}`;
	const e = [t('KB'), t('MB'), t('GB'), t('TB')];
	let i = -1;
	do {
		n /= 1024;
		i++;
	} while (n >= 1024 && i < e.length - 1);
	return `${n.toLocaleString(gebiet(), { maximumFractionDigits: n < 10 ? 1 : 0 })} ${e[i]}`;
}

export function dauer(ms: number | null): string {
	if (!ms) return '';
	const s = Math.round(ms / 1000);
	const h = Math.floor(s / 3600);
	const m = Math.floor((s % 3600) / 60);
	const r = String(s % 60).padStart(2, '0');
	return h ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`;
}

/**
 * "1 Foto", "3 Fotos". Übersetzt wird über die Schlüssel "{n} Foto" und "{n} Fotos";
 * welche Form gilt, sagt Intl (im Französischen ist auch 0 Einzahl).
 * Sind beide deutschen Formen gleich (Ordner, Treffer), heisst der Einzahl-Schlüssel "{n} Ordner (Einzahl)".
 */
export function anzahl(n: number, einzahl: string, mehrzahl: string): string {
	const eins = new Intl.PluralRules(gebiet()).select(n) === 'one';
	const form = eins ? einzahl : mehrzahl;
	if (spracheZustand.aktuell === 'de') return `${zahl(n)} ${form}`;
	return t(eins && einzahl === mehrzahl ? `{n} ${form} (Einzahl)` : `{n} ${form}`, { n: zahl(n) });
}
