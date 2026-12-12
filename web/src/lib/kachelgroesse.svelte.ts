/**
 * Grösse der Vorschaubilder in den Fotorastern (Zeitleiste, Favoriten, Ordner). Gilt für dieses Gerät
 * und bleibt im Browser gespeichert. Solange niemand etwas einstellt, gilt die Grösse aus dem Stil
 * (grössere Kacheln auf Fernsehern und sehr grossen Bildschirmen).
 */
const SCHLUESSEL = 'pz-kachel';
export const KACHEL_MIN = 96;
export const KACHEL_MAX = 360;
export const KACHEL_SCHRITT = 8;
export const KACHEL_STANDARD = 168;

function klemmen(n: number): number {
	return Math.min(KACHEL_MAX, Math.max(KACHEL_MIN, Math.round(n / KACHEL_SCHRITT) * KACHEL_SCHRITT));
}

function gelesen(): number | null {
	try {
		const n = Number(localStorage.getItem(SCHLUESSEL));
		return Number.isFinite(n) && n > 0 ? klemmen(n) : null;
	} catch {
		return null;
	}
}

export const kachel = $state({ px: gelesen() });

export function kachelSetzen(n: number) {
	kachel.px = klemmen(n);
	try {
		localStorage.setItem(SCHLUESSEL, String(kachel.px));
	} catch {
		/* dann gilt sie nur bis zum Neuladen */
	}
}

/** Wert für style:--kachel; undefined = Standard aus dem Stil. */
export function kachelStil(): string | undefined {
	return kachel.px ? `${kachel.px}px` : undefined;
}

/**
 * Svelte-Aktion: Ctrl (oder Cmd) + Mausrad über dem Raster macht die Kacheln grösser oder kleiner,
 * statt die ganze Seite zu zoomen. Trackpads schicken viele kleine Schritte; die werden gesammelt.
 */
export function kachelRad(knoten: HTMLElement) {
	let gesammelt = 0;
	function rad(e: WheelEvent) {
		if (!e.ctrlKey && !e.metaKey) return;
		e.preventDefault();
		gesammelt += e.deltaY;
		if (Math.abs(gesammelt) < 40) return;
		const richtung = gesammelt < 0 ? 1 : -1;
		gesammelt = 0;
		kachelSetzen((kachel.px ?? KACHEL_STANDARD) + richtung * KACHEL_SCHRITT * 2);
	}
	knoten.addEventListener('wheel', rad, { passive: false });
	return { destroy: () => knoten.removeEventListener('wheel', rad) };
}
