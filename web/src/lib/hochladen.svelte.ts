import { t } from './sprache.svelte';
import { geaendert } from './zustand.svelte';

/**
 * Hochlade-Warteschlange. Jede Datei geht einzeln an den Server (so gibt es pro Datei
 * einen Fortschritt, und ein Fehler bricht nicht alles ab). Drei gleichzeitig.
 * Ganze Ordner: relpfad sagt, in welchen Unterordner die Datei gehört.
 */

export interface Auftrag {
	id: number;
	datei: File;
	zielId: string;
	relpfad: string;
	geladen: number;
	status: 'wartet' | 'laeuft' | 'fertig' | 'doppelt' | 'uebersprungen' | 'fehler';
	meldung?: string;
}

export const warteschlange = $state({ auftraege: [] as Auftrag[], offen: false });
let naechste = 1;
let laufend = 0;
const PARALLEL = 3;

export function dateienHochladen(zielId: string, dateien: { datei: File; relpfad: string }[]) {
	for (const d of dateien) {
		warteschlange.auftraege.push({ id: naechste++, datei: d.datei, zielId, relpfad: d.relpfad, geladen: 0, status: 'wartet' });
	}
	if (dateien.length) warteschlange.offen = true;
	weiter();
}

function weiter() {
	while (laufend < PARALLEL) {
		const a = warteschlange.auftraege.find((x) => x.status === 'wartet');
		if (!a) break;
		laufend++;
		a.status = 'laeuft';
		senden(a).finally(() => {
			laufend--;
			weiter();
			if (laufend === 0 && !warteschlange.auftraege.some((x) => x.status === 'wartet')) geaendert();
		});
	}
}

function senden(a: Auftrag): Promise<void> {
	return new Promise((fertig) => {
		const form = new FormData();
		form.append('relpfad', a.relpfad);
		form.append('datei', a.datei, a.datei.name);
		const xhr = new XMLHttpRequest();
		xhr.open('POST', `/api/ordner/${a.zielId}/hochladen`);
		xhr.upload.onprogress = (e) => {
			a.geladen = e.loaded;
		};
		xhr.onload = () => {
			try {
				const j = JSON.parse(xhr.responseText);
				if (xhr.status >= 400) {
					a.status = 'fehler';
					a.meldung = j.fehler;
				} else {
					const e = j.ergebnisse?.[0];
					a.status = e?.status === 'neu' ? 'fertig' : e?.status === 'duplikat' ? 'doppelt' : 'uebersprungen';
					a.meldung = e?.grund;
				}
			} catch {
				a.status = 'fehler';
				a.meldung = t('Fehler {status}', { status: xhr.status });
			}
			a.geladen = a.datei.size;
			fertig();
		};
		xhr.onerror = () => {
			a.status = 'fehler';
			a.meldung = t('Verbindung unterbrochen.');
			fertig();
		};
		xhr.send(form);
	});
}

export function erledigteEntfernen() {
	warteschlange.auftraege = warteschlange.auftraege.filter((a) => a.status === 'wartet' || a.status === 'laeuft');
	if (!warteschlange.auftraege.length) warteschlange.offen = false;
}

export function zusammenfassung() {
	const a = warteschlange.auftraege;
	const gesamt = a.reduce((s, x) => s + x.datei.size, 0);
	const geladen = a.reduce((s, x) => s + Math.min(x.geladen, x.datei.size), 0);
	return {
		anzahl: a.length,
		fertig: a.filter((x) => x.status !== 'wartet' && x.status !== 'laeuft').length,
		fehler: a.filter((x) => x.status === 'fehler').length,
		doppelt: a.filter((x) => x.status === 'doppelt').length,
		laeuft: a.some((x) => x.status === 'wartet' || x.status === 'laeuft'),
		anteil: gesamt ? geladen / gesamt : 0
	};
}

// ── Dateien aus Drag & Drop holen, inklusive ganzer Ordner ──

type Eintrag = FileSystemEntry;

function alleLesen(leser: FileSystemDirectoryReader): Promise<Eintrag[]> {
	return new Promise((ok, nein) => {
		const alle: Eintrag[] = [];
		const runde = () =>
			leser.readEntries((teil) => {
				if (!teil.length) return ok(alle);
				alle.push(...teil);
				runde();
			}, nein);
		runde();
	});
}

async function sammeln(e: Eintrag, rel: string, ziel: { datei: File; relpfad: string }[]): Promise<void> {
	if (e.name.startsWith('.')) return;
	if (e.isFile) {
		const datei = await new Promise<File>((ok, nein) => (e as FileSystemFileEntry).file(ok, nein));
		ziel.push({ datei, relpfad: rel });
	} else if (e.isDirectory) {
		const kinder = await alleLesen((e as FileSystemDirectoryEntry).createReader());
		const unter = rel ? `${rel}/${e.name}` : e.name;
		for (const k of kinder) await sammeln(k, unter, ziel);
	}
}

export async function ausDrop(dt: DataTransfer): Promise<{ datei: File; relpfad: string }[]> {
	const eintraege = [...dt.items].map((i) => i.webkitGetAsEntry?.()).filter((x): x is Eintrag => !!x);
	if (!eintraege.length) return [...dt.files].map((datei) => ({ datei, relpfad: '' }));
	const ziel: { datei: File; relpfad: string }[] = [];
	for (const e of eintraege) await sammeln(e, '', ziel);
	return ziel;
}

/** Aus einem <input webkitdirectory>: webkitRelativePath = "Ordner/Unter/foto.jpg" */
export function ausEingabe(liste: FileList): { datei: File; relpfad: string }[] {
	return [...liste]
		.filter((d) => !d.name.startsWith('.'))
		.map((datei) => {
			const rel = datei.webkitRelativePath || '';
			return { datei, relpfad: rel.includes('/') ? rel.slice(0, rel.lastIndexOf('/')) : '' };
		});
}
