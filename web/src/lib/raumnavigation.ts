/**
 * Bedienung mit Fernbedienung (Fernseher, Beamer, Android TV) und Pfeiltasten:
 * Pfeil = zum nächsten Knopf, Link oder Foto in diese Richtung, OK = anklicken.
 * Eingabefelder, Betrachter und Diashow behalten ihre eigenen Pfeiltasten.
 */

const FOKUSSIERBAR = 'a[href], button:not([disabled]), input:not([type=hidden]), select, textarea, [tabindex]:not([tabindex="-1"])';
type Richtung = 'ArrowUp' | 'ArrowDown' | 'ArrowLeft' | 'ArrowRight';

function sichtbar(el: HTMLElement): boolean {
	const r = el.getBoundingClientRect();
	if (r.width < 2 || r.height < 2) return false;
	const s = getComputedStyle(el);
	return s.visibility !== 'hidden' && s.display !== 'none' && Number(s.opacity) > 0.05;
}

function kandidaten(bereich: ParentNode): HTMLElement[] {
	return [...bereich.querySelectorAll<HTMLElement>(FOKUSSIERBAR)].filter(sichtbar);
}

/** Nächstes Element in Richtung r; bevorzugt Elemente auf gleicher Höhe bzw. in gleicher Spalte. */
function naechstes(von: DOMRect, r: Richtung, liste: HTMLElement[], aktuell: Element | null): HTMLElement | null {
	const vx = von.left + von.width / 2;
	const vy = von.top + von.height / 2;
	let bestes: HTMLElement | null = null;
	let bestWert = Infinity;
	for (const el of liste) {
		if (el === aktuell || el.contains(aktuell)) continue;
		const b = el.getBoundingClientRect();
		const x = b.left + b.width / 2;
		const y = b.top + b.height / 2;
		let haupt: number;
		let quer: number;
		if (r === 'ArrowRight') [haupt, quer] = [b.left - von.right + 1, y - vy];
		else if (r === 'ArrowLeft') [haupt, quer] = [von.left - b.right + 1, y - vy];
		else if (r === 'ArrowDown') [haupt, quer] = [b.top - von.bottom + 1, x - vx];
		else [haupt, quer] = [von.top - b.bottom + 1, x - vx];
		if (haupt <= 0) continue; // liegt nicht in dieser Richtung
		const wert = haupt + Math.abs(quer) * 2.5; // seitlicher Versatz zählt stärker
		if (wert < bestWert) {
			bestWert = wert;
			bestes = el;
		}
	}
	return bestes;
}

function eingabeAktiv(el: Element | null): boolean {
	if (!(el instanceof HTMLElement)) return false;
	if (el.isContentEditable) return true;
	if (el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement) return true;
	return el instanceof HTMLInputElement && !['checkbox', 'radio', 'button', 'submit'].includes(el.type);
}

export function raumnavigationStarten(): () => void {
	function taste(e: KeyboardEvent) {
		if (!['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(e.key) || e.defaultPrevented) return;
		if (e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return;
		// Vollbild-Ansichten haben ihre eigene Steuerung
		if (document.querySelector('.betrachter, .dia')) return;
		const aktiv = document.activeElement;
		if (eingabeAktiv(aktiv)) {
			// Im Textfeld: links/rechts bewegt den Cursor, hoch/runter verlässt das Feld
			if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') return;
		}
		const dialog = document.querySelector<HTMLDialogElement>('dialog[open]');
		const bereich: ParentNode = dialog ?? document;
		const liste = kandidaten(bereich);
		if (!liste.length) return;

		let ziel: HTMLElement | null;
		if (!aktiv || aktiv === document.body || !bereich.contains(aktiv)) {
			// Noch nichts gewählt: beim ersten Element im Inhalt anfangen
			ziel = liste.find((el) => el.closest('main')) ?? liste[0];
		} else {
			ziel = naechstes(aktiv.getBoundingClientRect(), e.key as Richtung, liste, aktiv);
		}
		if (!ziel) return;
		e.preventDefault();
		ziel.focus({ preventScroll: true });
		ziel.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'smooth' });
	}
	window.addEventListener('keydown', taste);
	return () => window.removeEventListener('keydown', taste);
}

// ── Fernseher-Ansicht: grössere Schrift und Kacheln, deutlicher Fokus, Abstand zum Bildrand ──
export type TvWahl = 'auto' | 'an' | 'aus';
const TV_GERAET = /SMART-TV|SmartTV|Tizen|Web0S|webOS|NetCast|BRAVIA|HbbTV|GoogleTV|Android TV|AFT[A-Z]|CrKey|Viera|Hisense|VIDAA|PhilipsTV/i;

export function tvWahl(): TvWahl {
	return (localStorage.getItem('pz-tv') as TvWahl | null) ?? 'auto';
}
export function istTv(wahl = tvWahl()): boolean {
	return wahl === 'an' || (wahl === 'auto' && TV_GERAET.test(navigator.userAgent));
}
export function tvAnsichtAnwenden(wahl?: TvWahl): void {
	if (wahl) localStorage.setItem('pz-tv', wahl);
	if (istTv(wahl)) document.documentElement.dataset.tv = '';
	else delete document.documentElement.dataset.tv;
}
