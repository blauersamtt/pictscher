/** Die Formen der Antworten vom Server (siehe server/src/routes). */

export interface Benutzer {
	id: string;
	benutzername: string;
	anzeigename: string;
	istAdmin: boolean;
}

export type Stufe = 0 | 1 | 2 | 3;

export interface Bereich {
	ordnerId: string;
	name: string;
	art: 'eigen' | 'familie' | 'gemeinsam' | 'backup' | 'extern' | 'geteilt';
	von: string | null;
	stufe: Stufe;
	/** In der Seitenleiste ausgeblendet */
	ausgeblendet: boolean;
}

export interface MediumKurz {
	id: string;
	dateiname: string;
	art: 'bild' | 'video' | 'raw';
	breite: number | null;
	hoehe: number | null;
	aufgenommen_am: string | null;
	dauer_ms: number | null;
	favorit: boolean;
	vorschau_status: 'offen' | 'fertig' | 'fehler';
	aktualisiert_am: string;
	ordner_id?: string;
}

/** Von der KI erkannte Person (API: /leute). */
export interface Person {
	id: string;
	name: string | null;
	versteckt: boolean;
	anzahl: number;
	gesichtId: number;
}

export interface KiStand {
	eingerichtet: boolean;
	an: boolean;
	nurNachts: boolean;
	erreichbar: boolean;
	geraet: string | null;
	laedtModell: string | null;
	offen: number;
	fertig: number;
	fehler: number;
	leute: number;
	proMinute: number;
	orte: boolean;
	/** Gesichter erkennt der Server auch ohne KI-Dienst. */
	gesichterOhneKi?: boolean;
	gesichterOffen: number;
	rechnetSelbst?: boolean;
	dienste?: string[];
	aktiverDienst?: string | null;
	version?: string | null;
	letzterFehler?: string | null;
}

export interface Unterordner {
	id: string;
	name: string;
	anzahl: number;
	vorschau: string[];
}

export interface Krume {
	id: string;
	name: string;
}

export interface OrdnerAntwort {
	ordner: { id: string; name: string; stufe: Stufe; istWurzel: boolean; nurLesen: boolean };
	brotkrumen: Krume[];
	unterordner: Unterordner[];
	medien: MediumKurz[];
}

export interface MediumDetails extends MediumKurz {
	groesse: number;
	mime: string | null;
	breitengrad: number | null;
	laengengrad: number | null;
	kamera_marke: string | null;
	kamera_modell: string | null;
	objektiv: string | null;
	blende: number | null;
	belichtung: string | null;
	iso: number | null;
	brennweite: number | null;
	video_codec: string | null;
	video_status: string;
	bereich: string;
}
