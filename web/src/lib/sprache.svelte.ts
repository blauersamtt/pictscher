/**
 * Sprache der Oberfläche: Deutsch (Quelle), Französisch und Englisch.
 * Die deutschen Texte sind zugleich die Schlüssel: {t('Neuer Ordner')}, t('{n} Dateien', { n: 3 }).
 * Weil t() den Zustand liest, zeichnen sich Komponenten beim Sprachwechsel von selbst neu.
 */
import { en } from './sprache/en';
import { fr } from './sprache/fr';

export type Sprache = 'de' | 'fr' | 'en';
/** Gespeicherte Wahl: «auto» heisst Sprache des Browsers. */
export type SprachWahl = 'auto' | Sprache;

/** Name jeder Sprache in ihr selbst (für die Auswahl). */
export const sprachNamen: Record<Sprache, string> = { de: 'Deutsch', fr: 'Français', en: 'English' };

const SCHLUESSEL = 'pz-sprache';
const WOERTER: Record<Sprache, Record<string, string> | null> = { de: null, fr, en };
const GEBIETE: Record<Sprache, string> = { de: 'de-CH', fr: 'fr-CH', en: 'en-GB' };

function istSprache(s: unknown): s is Sprache {
	return s === 'de' || s === 'fr' || s === 'en';
}

/** Erste Browsersprache, die wir können; sonst Deutsch. */
export function browserSprache(): Sprache {
	if (typeof navigator === 'undefined') return 'de';
	const liste = navigator.languages?.length ? navigator.languages : [navigator.language];
	for (const l of liste) {
		const k = (l ?? '').slice(0, 2).toLowerCase();
		if (istSprache(k)) return k;
	}
	return 'de';
}

function gespeicherteWahl(): SprachWahl {
	try {
		const w = localStorage.getItem(SCHLUESSEL);
		if (w === 'auto' || istSprache(w)) return w;
	} catch {
		/* kein Speicher: automatisch */
	}
	return 'auto';
}

const startWahl = gespeicherteWahl();
export const spracheZustand = $state({
	wahl: startWahl as SprachWahl,
	aktuell: (startWahl === 'auto' ? browserSprache() : startWahl) as Sprache
});

function htmlSprache() {
	if (typeof document !== 'undefined') document.documentElement.lang = spracheZustand.aktuell;
}
htmlSprache();

if (typeof window !== 'undefined') {
	// Bei «automatisch» mitgehen, wenn die Browsersprache wechselt
	window.addEventListener('languagechange', () => {
		if (spracheZustand.wahl === 'auto') {
			spracheZustand.aktuell = browserSprache();
			htmlSprache();
		}
	});
}

/** Neue Wahl übernehmen (sofort, ohne Neuladen) und speichern. */
export function spracheEinstellen(wahl: SprachWahl) {
	spracheZustand.wahl = wahl;
	spracheZustand.aktuell = wahl === 'auto' ? browserSprache() : wahl;
	try {
		localStorage.setItem(SCHLUESSEL, wahl);
	} catch {
		/* dann gilt sie nur bis zum Neuladen */
	}
	htmlSprache();
}

/** Gebietsschema für Intl (Datum, Zahlen): de-CH, fr-CH oder en-GB. */
export function gebiet(): string {
	return GEBIETE[spracheZustand.aktuell];
}

/**
 * Anzeigename eines Bereichs oder Wurzelordners. Nur «Meine Fotos» (der eigene Bereich) ist ein
 * Systemname, den wir übersetzen; alle anderen Namen sind echte Ordnernamen und bleiben, wie sie sind.
 */
export function bereichName(b: { art?: string; name: string }): string {
	return b.art === 'eigen' ? t('Meine Fotos') : b.name;
}

const PLATZHALTER = /\{(\w+)\}/g;

/**
 * Übersetzt einen deutschen Text in die aktuelle Sprache und setzt {name}-Platzhalter aus `werte` ein.
 * Fehlt eine Übersetzung, bleibt der deutsche Text.
 */
export function t(deutsch: string, werte?: Record<string, string | number>): string {
	const text = WOERTER[spracheZustand.aktuell]?.[deutsch] ?? deutsch;
	if (!werte) return text;
	return text.replace(PLATZHALTER, (ganz, name: string) => (name in werte ? String(werte[name]) : ganz));
}
