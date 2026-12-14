import { originalUrl, patch, post } from './api';
import { anzahl } from './format';
import { menueZeigen, type MenueEintrag } from './rechtsklick.svelte';
import { t } from './sprache.svelte';
import type { MediumKurz } from './typen';
import { fehlerMelden, geaendert, melden } from './zustand.svelte';

/**
 * Auswahl, Rechtsklick-Menü, Favorit, Verschieben und Löschen für Fotos – gleich auf jeder Seite,
 * die Fotos aus verschiedenen Ordnern zeigt (Zeitleiste, Favoriten, Suche, Personen).
 * Ob man ein Foto verschieben oder löschen darf, entscheidet der Server; er zählt, was geklappt hat.
 */
export class FotoAktionen {
	auswahl: string[] = $state([]);
	/** Auswahlmodus: ein Klick wählt aus statt zu öffnen. */
	auswaehlen = $state(false);
	/** Der «Wohin?»-Dialog zum Verschieben ist offen. */
	wahlOffen = $state(false);
	/** Was verschoben wird, sobald ein Ziel gewählt ist. */
	zuVerschieben: string[] = $state([]);

	constructor(
		private o: {
			medien: () => MediumKurz[];
			oeffnen: (index: number) => void;
			/** Diese Fotos sind im Papierkorb: aus der Liste nehmen. Ohne: alles neu laden. */
			weg?: (ids: string[]) => void;
		}
	) {}

	fertig(): void {
		this.auswahl = [];
		this.auswaehlen = false;
	}

	alleWaehlen(): void {
		this.auswahl = this.o.medien().map((m) => m.id);
	}

	/** Rechtsklick auf ein Foto. Ist es ausgewählt (und mehr als eines), gilt das Menü für die ganze Auswahl. */
	menue(e: MouseEvent, m: MediumKurz, index: number): void {
		const mehrere = this.auswahl.includes(m.id) && this.auswahl.length > 1;
		const ids = mehrere ? [...this.auswahl] : [m.id];
		const was = anzahl(ids.length, 'Foto', 'Fotos');
		const einzeln: (MenueEintrag | false)[] = mehrere
			? [{ text: t('Auswahl aufheben'), symbol: 'auswahl', aktion: () => this.fertig() }]
			: [
					{ text: t('Öffnen'), symbol: 'oeffnen', aktion: () => this.o.oeffnen(index) },
					{ text: m.favorit ? t('Kein Favorit mehr') : t('Als Favorit'), symbol: 'stern', aktion: () => void this.favorit(m) },
					{ text: t('Original herunterladen'), symbol: 'herunterladen', href: originalUrl(m.id, true) },
					{
						text: this.auswahl.includes(m.id) ? t('Nicht mehr auswählen') : t('Auswählen'),
						symbol: 'auswahl',
						aktion: () => (this.auswahl = this.auswahl.includes(m.id) ? this.auswahl.filter((x) => x !== m.id) : [...this.auswahl, m.id])
					}
				];
		menueZeigen(e, [
			...einzeln,
			'trenner',
			{
				text: mehrere ? t('{anzahl} verschieben …', { anzahl: was }) : t('Verschieben …'),
				symbol: 'verschieben',
				aktion: () => this.verschiebenOeffnen(ids)
			},
			{
				text: mehrere ? t('{anzahl} in den Papierkorb', { anzahl: was }) : t('In den Papierkorb'),
				symbol: 'papierkorb',
				gefahr: true,
				aktion: () => void this.loeschen(ids)
			}
		]);
	}

	async favorit(m: MediumKurz): Promise<void> {
		try {
			await patch(`/medien/${m.id}`, { favorit: !m.favorit });
			m.favorit = !m.favorit;
		} catch (f) {
			fehlerMelden(f);
		}
	}

	verschiebenOeffnen(ids: string[] = this.auswahl): void {
		if (!ids.length) return;
		this.zuVerschieben = [...ids];
		this.wahlOffen = true;
	}

	async verschieben(zielId: string, zielName: string): Promise<void> {
		const ids = this.zuVerschieben;
		if (!ids.length) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/verschieben', { ids, zielId });
			if (r.anzahl === 0) {
				melden(t('Hier darfst du nichts verschieben: die Fotos liegen in Ordnern, die du nur ansehen darfst.'));
				return;
			}
			const rest = ids.length - r.anzahl;
			melden(
				t('{anzahl} nach „{ziel}“ verschoben.', { anzahl: anzahl(r.anzahl, 'Foto', 'Fotos'), ziel: zielName }) +
					(rest > 0 ? ' ' + t('{anzahl} durftest du nicht verschieben.', { anzahl: anzahl(rest, 'Foto', 'Fotos') }) : '')
			);
			this.fertig();
			geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}

	async loeschen(ids: string[] = this.auswahl): Promise<void> {
		if (!ids.length) return;
		const frage =
			ids.length === 1
				? t('„{name}“ in den Papierkorb legen?', { name: this.o.medien().find((m) => m.id === ids[0])?.dateiname ?? '' })
				: t('{anzahl} in den Papierkorb legen?', { anzahl: anzahl(ids.length, 'Foto', 'Fotos') });
		if (!confirm(frage)) return;
		try {
			const r = await post<{ anzahl: number }>('/medien/loeschen', { ids });
			if (r.anzahl === 0) {
				melden(t('Hier darfst du nichts löschen: die Fotos liegen in Ordnern, die du nur ansehen darfst.'));
				return;
			}
			const rest = ids.length - r.anzahl;
			melden(
				t('{anzahl} im Papierkorb.', { anzahl: anzahl(r.anzahl, 'Foto', 'Fotos') }) +
					(rest > 0 ? ' ' + t('{anzahl} durftest du nicht löschen.', { anzahl: anzahl(rest, 'Foto', 'Fotos') }) : '')
			);
			this.auswahl = this.auswahl.filter((x) => !ids.includes(x));
			if (!this.auswahl.length) this.auswaehlen = false;
			// Welche genau weg sind, weiss nur der Server: bei einem Rest alles neu laden
			if (rest === 0 && this.o.weg) this.o.weg(ids);
			else geaendert();
		} catch (f) {
			fehlerMelden(f);
		}
	}
}
