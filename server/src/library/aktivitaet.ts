/**
 * Wer lädt gerade hoch? Nur im Speicher, geht bei einem Neustart verloren (das ist gewollt: es geht nur um «jetzt»).
 *
 * Ein Upload gilt als laufend, solange eine Anfrage offen ist oder die letzte vor weniger als NACHLAUF endete.
 * Das Handy lädt Datei für Datei hoch; der Nachlauf überbrückt die kurzen Pausen dazwischen.
 */

export const NACHLAUF_MS = 90_000;

interface Eintrag {
  benutzerId: string;
  name: string;
  backup: boolean;
  seit: number;
  zuletzt: number;
  offen: number;
  dateien: number;
}

const laufend = new Map<string, Eintrag>();

function schluessel(benutzerId: string, backup: boolean): string {
  return `${benutzerId}:${backup ? 'b' : 'h'}`;
}

/** Zu Beginn einer Upload-Anfrage aufrufen; die zurückgegebene Funktion am Ende (auch bei Fehlern) mit der Zahl der Dateien. */
export function uploadBeginnt(benutzerId: string, name: string, backup: boolean, jetzt = Date.now()): (dateien: number) => void {
  const k = schluessel(benutzerId, backup);
  let e = laufend.get(k);
  if (!e || (e.offen === 0 && jetzt - e.zuletzt > NACHLAUF_MS)) {
    e = { benutzerId, name, backup, seit: jetzt, zuletzt: jetzt, offen: 0, dateien: 0 };
    laufend.set(k, e);
  }
  e.offen++;
  e.zuletzt = jetzt;
  const eintrag = e;
  let fertig = false;
  return (dateien: number) => {
    if (fertig) return;
    fertig = true;
    eintrag.offen = Math.max(0, eintrag.offen - 1);
    eintrag.dateien += dateien;
    eintrag.zuletzt = Date.now();
  };
}

export interface LaufenderUpload {
  name: string;
  eigen: boolean;
  backup: boolean;
  dateien: number;
  seit: string;
}

/** Laufende Uploads. Admins sehen alle, sonst nur die eigenen. */
export function laufendeUploads(benutzerId: string, istAdmin: boolean, jetzt = Date.now()): LaufenderUpload[] {
  const liste: LaufenderUpload[] = [];
  for (const [k, e] of laufend) {
    if (e.offen === 0 && jetzt - e.zuletzt > NACHLAUF_MS) {
      laufend.delete(k);
      continue;
    }
    const eigen = e.benutzerId === benutzerId;
    if (!eigen && !istAdmin) continue;
    liste.push({ name: e.name, eigen, backup: e.backup, dateien: e.dateien, seit: new Date(e.seit).toISOString() });
  }
  return liste.sort((a, b) => a.seit.localeCompare(b.seit));
}

/** Nur für Tests. */
export function aktivitaetLeeren(): void {
  laufend.clear();
}
