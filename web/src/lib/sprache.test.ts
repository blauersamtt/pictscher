/**
 * Prüft die Übersetzungen: Jeder deutsche Text, der im Code mit t('…') steht (und jede Form aus
 * anzahl(n, 'Foto', 'Fotos')), muss auf Französisch und Englisch da sein, mit denselben {Platzhaltern}.
 * Wörter, die nirgends mehr gebraucht werden, sollen aus den Wörterbüchern verschwinden.
 */
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { en } from './sprache/en';
import { fr } from './sprache/fr';

const SRC = join(import.meta.dirname, '..');

function dateien(ordner: string): string[] {
	return readdirSync(ordner).flatMap((name) => {
		const pfad = join(ordner, name);
		if (statSync(pfad).isDirectory()) return name === 'sprache' ? [] : dateien(pfad);
		return /\.(svelte|ts)$/.test(name) && !name.endsWith('.test.ts') ? [pfad] : [];
	});
}

/** Kommentare weg, damit Beispiele in Kommentaren nicht als Schlüssel zählen. */
function ohneKommentare(text: string): string {
	return text
		.replace(/\/\*[\s\S]*?\*\//g, '')
		.replace(/<!--[\s\S]*?-->/g, '')
		.replace(/(^|\s)\/\/.*$/gm, '$1');
}

function entschluesseln(s: string): string {
	return s.replace(/\\(.)/g, '$1');
}

const T_AUFRUF = /\bt\(\s*(?:'((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\$]|\\.)*)`)/g;
const ANZAHL = /\banzahl\((?:[^()]|\([^()]*\))*?,\s*'([^']*)',\s*'([^']*)'\s*\)/g;

const gefunden = new Map<string, string>(); // Schlüssel → erste Fundstelle
for (const pfad of dateien(SRC)) {
	const text = ohneKommentare(readFileSync(pfad, 'utf8'));
	const ort = pfad.slice(SRC.length + 1);
	for (const m of text.matchAll(T_AUFRUF)) {
		const schluessel = entschluesseln(m[1] ?? m[2] ?? m[3]);
		if (!gefunden.has(schluessel)) gefunden.set(schluessel, ort);
	}
	for (const m of text.matchAll(ANZAHL)) {
		const [, einzahl, mehrzahl] = m;
		const formen = einzahl === mehrzahl ? [`{n} ${einzahl} (Einzahl)`, `{n} ${mehrzahl}`] : [`{n} ${einzahl}`, `{n} ${mehrzahl}`];
		for (const f of formen) if (!gefunden.has(f)) gefunden.set(f, ort);
	}
}

const platzhalter = (s: string) => [...s.matchAll(/\{(\w+)\}/g)].map((m) => m[1]).sort();

describe.each([
	['fr', fr],
	['en', en]
] as const)('Wörterbuch %s', (_name, woerter) => {
	it('findet Texte im Code', () => {
		expect(gefunden.size).toBeGreaterThan(100);
	});

	it('hat jeden Text aus dem Code', () => {
		const fehlend = [...gefunden].filter(([k]) => !(k in woerter)).map(([k, ort]) => `${ort}: ${k}`);
		expect(fehlend).toEqual([]);
	});

	it('hat dieselben Platzhalter', () => {
		const anders = Object.entries(woerter)
			.filter(([k, v]) => platzhalter(k).join() !== platzhalter(v).join())
			.map(([k, v]) => `${k} → ${v}`);
		expect(anders).toEqual([]);
	});

	it('hat keine ungebrauchten Wörter', () => {
		const ungebraucht = Object.keys(woerter).filter((k) => !gefunden.has(k));
		expect(ungebraucht).toEqual([]);
	});

	it('hat keine leeren Übersetzungen', () => {
		expect(Object.entries(woerter).filter(([, v]) => !v.trim())).toEqual([]);
	});
});
