import { get } from './api';
import { bereichName } from './sprache.svelte';
import type { Benutzer, Bereich } from './typen';

/** Was die ganze Oberfläche wissen muss: wer angemeldet ist und welche Bereiche es gibt. */
export const zustand = $state({
	benutzer: null as Benutzer | null,
	bereiche: [] as Bereich[],
	/** Wird hochgezählt, wenn sich Ordner/Fotos geändert haben (z. B. nach dem Hochladen). Seiten laden dann neu. */
	aenderung: 0
});

/** Anzeigename eines Ordners: Wurzeln von Bereichen wie «Meine Fotos» in der gewählten Sprache. */
export function ordnerName(id: string, name: string): string {
	const b = zustand.bereiche.find((x) => x.ordnerId === id);
	return b ? bereichName(b) : name;
}

export async function bereicheLaden() {
	const r = await get<{ bereiche: Bereich[] }>('/bereiche');
	zustand.bereiche = r.bereiche;
}

export function geaendert() {
	zustand.aenderung++;
}

// ── Kurze Meldungen unten am Bildschirm ──
export interface Meldung {
	id: number;
	text: string;
	art: 'info' | 'fehler';
}
export const meldungen = $state<Meldung[]>([]);
let naechste = 1;

export function melden(text: string, art: Meldung['art'] = 'info') {
	const id = naechste++;
	meldungen.push({ id, text, art });
	setTimeout(() => {
		const i = meldungen.findIndex((m) => m.id === id);
		if (i >= 0) meldungen.splice(i, 1);
	}, art === 'fehler' ? 7000 : 3500);
}

export function fehlerMelden(f: unknown) {
	melden(f instanceof Error ? f.message : String(f), 'fehler');
}
