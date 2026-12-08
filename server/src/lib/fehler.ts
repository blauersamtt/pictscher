/** Ein Fehler, den die API mit Statuscode und verständlicher Meldung an die Oberfläche gibt. */
export class HttpFehler extends Error {
  constructor(
    public status: number,
    message: string,
    public code?: string,
  ) {
    super(message);
  }
}

export const nichtGefunden = (was = 'Nicht gefunden.') => new HttpFehler(404, was, 'nicht_gefunden');
export const verboten = (was = 'Dafür fehlen dir die Rechte.') => new HttpFehler(403, was, 'verboten');
export const ungueltig = (was: string) => new HttpFehler(400, was, 'ungueltig');
export const konflikt = (was: string) => new HttpFehler(409, was, 'konflikt');
