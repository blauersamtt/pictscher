/** Anzeige-Hilfen auf Schweizer Deutsch. */

const MONATE = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];

/**
 * Aufnahmezeiten sind "Wanduhrzeit, als UTC gespeichert" (so wie die Kamera sie zeigte).
 * Darum immer mit den UTC-Teilen arbeiten, nie in die Zeitzone des Browsers umrechnen.
 */
export function datum(iso: string | null): string {
	if (!iso) return '';
	const d = new Date(iso);
	return `${d.getUTCDate()}. ${MONATE[d.getUTCMonth()]} ${d.getUTCFullYear()}`;
}

export function datumZeit(iso: string | null): string {
	if (!iso) return '';
	const d = new Date(iso);
	return `${datum(iso)}, ${String(d.getUTCHours()).padStart(2, '0')}:${String(d.getUTCMinutes()).padStart(2, '0')}`;
}

/** Zeitpunkte, die der Server selbst gesetzt hat (echte Zeitpunkte, nicht Wanduhr). */
export function zeitpunkt(iso: string | null): string {
	if (!iso) return '–';
	return new Date(iso).toLocaleString('de-CH', { dateStyle: 'medium', timeStyle: 'short' });
}

export function monat(schluessel: string): string {
	const [j, m] = schluessel.split('-').map(Number);
	return `${MONATE[m - 1]} ${j}`;
}

export function monatVon(iso: string | null): string {
	if (!iso) return 'Ohne Datum';
	const d = new Date(iso);
	return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
}

export function bytes(n: number): string {
	if (n < 1024) return `${n} B`;
	const e = ['KB', 'MB', 'GB', 'TB'];
	let i = -1;
	do {
		n /= 1024;
		i++;
	} while (n >= 1024 && i < e.length - 1);
	return `${n.toLocaleString('de-CH', { maximumFractionDigits: n < 10 ? 1 : 0 })} ${e[i]}`;
}

export function dauer(ms: number | null): string {
	if (!ms) return '';
	const s = Math.round(ms / 1000);
	const h = Math.floor(s / 3600);
	const m = Math.floor((s % 3600) / 60);
	const r = String(s % 60).padStart(2, '0');
	return h ? `${h}:${String(m).padStart(2, '0')}:${r}` : `${m}:${r}`;
}

export function anzahl(n: number, einzahl: string, mehrzahl: string): string {
	return `${n.toLocaleString('de-CH')} ${n === 1 ? einzahl : mehrzahl}`;
}
