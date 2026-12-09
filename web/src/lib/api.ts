/** Verbindung zum Pictscher-Server. Alle Antworten sind JSON, Fehler haben { fehler, code }. */
import { t } from './sprache.svelte';

export class ApiFehler extends Error {
	constructor(
		public status: number,
		message: string,
		public code?: string
	) {
		super(message);
	}
}

let beiAbmeldung: () => void = () => {};
/** Wird aufgerufen, wenn der Server sagt "nicht angemeldet" (Sitzung abgelaufen). */
export function beiAbmeldungAufrufen(fn: () => void) {
	beiAbmeldung = fn;
}

export async function api<T = unknown>(pfad: string, optionen: { methode?: string; daten?: unknown } = {}): Promise<T> {
	const methode = optionen.methode ?? (optionen.daten === undefined ? 'GET' : 'POST');
	let r: Response;
	try {
		r = await fetch('/api' + pfad, {
			method: methode,
			headers: optionen.daten === undefined ? {} : { 'content-type': 'application/json' },
			body: optionen.daten === undefined ? undefined : JSON.stringify(optionen.daten),
			credentials: 'same-origin'
		});
	} catch {
		throw new ApiFehler(0, t('Pictscher ist gerade nicht erreichbar. Läuft der Server?'), 'offline');
	}
	const text = await r.text();
	let j: { fehler?: string; code?: string } | null = null;
	try {
		j = text ? JSON.parse(text) : null;
	} catch {
		/* keine JSON-Antwort */
	}
	if (!r.ok) {
		if (r.status === 401 && j?.code === 'nicht_angemeldet') beiAbmeldung();
		throw new ApiFehler(r.status, j?.fehler ?? t('Fehler {status}', { status: r.status }), j?.code);
	}
	return j as T;
}

export const get = <T>(pfad: string) => api<T>(pfad);
export const post = <T>(pfad: string, daten: unknown = {}) => api<T>(pfad, { methode: 'POST', daten });
export const patch = <T>(pfad: string, daten: unknown) => api<T>(pfad, { methode: 'PATCH', daten });
export const put = <T>(pfad: string, daten: unknown) => api<T>(pfad, { methode: 'PUT', daten });
export const loeschen = <T>(pfad: string) => api<T>(pfad, { methode: 'DELETE' });

/** Vorschaubild-Adresse. ?v= sorgt dafür, dass der Browser es für immer zwischenspeichern darf. */
export function vorschauUrl(m: { id: string; aktualisiert_am?: string }, groesse: 'klein' | 'gross' | 'uhd' = 'klein') {
	const v = m.aktualisiert_am ? Date.parse(m.aktualisiert_am) : 0;
	return `/api/medien/${m.id}/vorschau/${groesse}?v=${v}`;
}

export const originalUrl = (id: string, herunterladen = false) => `/api/medien/${id}/original${herunterladen ? '?herunterladen=1' : ''}`;
export const videoUrl = (id: string) => `/api/medien/${id}/video`;
export const gesichtUrl = (id: number) => `/api/gesichter/${id}/bild`;

/** Grosse Bildschirme (4K-Fernseher, Beamer, Retina): dort lohnt sich die 4K-Fassung. */
export function grosserBildschirm(): boolean {
	if (typeof window === 'undefined') return false;
	const d = window.devicePixelRatio || 1;
	return Math.max(screen.width, screen.height) * d > 2300;
}
