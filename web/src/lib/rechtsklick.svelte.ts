import type { SymbolName } from './Symbol.svelte';

/** Ein Eintrag im Rechtsklick-Menü. `'trenner'` zeichnet eine Linie. */
export type MenueEintrag =
	| 'trenner'
	| {
			text: string;
			symbol?: SymbolName;
			/** Wird beim Anklicken ausgeführt (das Menü schliesst sich vorher). */
			aktion?: () => void;
			/** Stattdessen ein Link, z. B. zum Herunterladen. */
			href?: string;
			download?: boolean;
			gefahr?: boolean;
	  };

/** Es gibt immer nur ein Rechtsklick-Menü; gezeichnet wird es einmal im Layout. */
export const kontext = $state({ offen: false, x: 0, y: 0, eintraege: [] as MenueEintrag[] });

/**
 * Öffnet das Menü an der Mausposition statt des Browser-Menüs.
 * Leere Listen (oder nur Trenner) öffnen nichts, dann bleibt das Browser-Menü.
 */
export function menueZeigen(e: MouseEvent, eintraege: (MenueEintrag | false | null | undefined)[]): void {
	const liste = eintraege.filter((x): x is MenueEintrag => !!x);
	// doppelte oder randständige Trenner weg
	const sauber = liste.filter((x, i) => x !== 'trenner' || (i > 0 && i < liste.length - 1 && liste[i - 1] !== 'trenner'));
	if (!sauber.some((x) => x !== 'trenner')) return;
	e.preventDefault();
	e.stopPropagation();
	kontext.eintraege = sauber;
	kontext.x = e.clientX;
	kontext.y = e.clientY;
	kontext.offen = true;
}

export function menueSchliessen(): void {
	kontext.offen = false;
}
